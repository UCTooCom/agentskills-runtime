/*
 * Copyright (c) UCToo Co., Ltd. 2026. All rights reserved.
 */
package magic.app.services.bridge

import std.fs.{exists, File, OpenMode}
// StringReader.close()/readToEnd() 走 InputStream 接口扩展，只 import StringReader 不够，
// 必须同时让 InputStream 可见（同款先例见 sdd_orchestration_service.cj:19-22）。
import std.io.{StringReader, InputStream}
import std.env.getVariable
import stdx.encoding.json.{JsonValue, JsonObject, JsonBool}
import magic.log.LogUtils

/**
 * SDD **直执行阶段**（spec / design / task）的资产读取器。
 *
 * ## 为什么需要它
 * spec/design/task 由"派生子 agent"改为"主 agent 直执行"后，原先写在
 * `agents/` 下的声明文件里的角色与输出契约就没有载体了。本类把两样东西从**技能资产目录**读出来：
 *   - `prompts/<stage>.md`：本阶段的 SOP 与硬约束（唯一说明书，禁止在代码里硬编码）；
 *   - `contracts/stage_contracts.json`：直执行步的输出契约（章节 / 占位符 / 最小字数），
 *     与 `SubAgentContractVerifier.verifyWithContract` 同构，宿主直接复用该校验器。
 *
 * ## 根目录解析（宿主进程环境变量；`plugin.yaml.env` 只注入插件子进程，不等价）
 * 1. 环境变量 `SDD_SKILL_ROOT`（可选，非标准部署时设绝对路径）；
 * 2. 宿主工作目录下的 `skills/sdd`（存在才用）；
 * 3. 都拿不到 → 返回空串，调用方**必须**显式失败或走内置兜底并告警，禁止静默放行。
 *
 * ## 为什么落在 magic.app.services.bridge
 * 只被宿主侧编排服务使用；与 `sdd_orchestration_service.cj` 同包同层，
 * 不向插件进程暴露，也不污染 `magic.tool`。
 */
public class SddStageAssets {
    /// 技能根目录环境变量名（宿主进程读取；可选覆盖）
    public static let SKILL_ROOT_ENV = "SDD_SKILL_ROOT"

    /// 直执行文档步 → 模板相对路径（只用于提示词里给出模板位置，不参与校验）
    public static func templateRelFor(stage: String): String {
        if (stage == "spec") { return "templates/spec_template.md" }
        if (stage == "design") { return "templates/design_template.md" }
        if (stage == "task") { return "templates/tasks-template.md" }
        ""
    }

    /**
     * 文档步直执行开关：读取**技能级**配置 `config.json` 的 `directDocStages`。
     *
     * 为什么不放 `.env`：这是技能自己的行为开关，runtime 的 `.env` 只承载 runtime 级配置。
     * 缺文件 / 缺键 / 类型不符一律按默认 `true`（目标态 5 → 2）并告警，避免静默改变行为。
     */
    public static func directDocStagesEnabled(): Bool {
        let raw = SddStageAssets.readText("config.json")
        if (raw.isEmpty()) {
            return true
        }
        try {
            let root = JsonValue.fromStr(raw).asObject()
            if (let Some(v) <- root.get("directDocStages")) {
                if (v is JsonBool) {
                    return (v as JsonBool).getOrThrow().getValue()
                }
            }
        } catch (e: Exception) {
            LogUtils.warn("[SddStageAssets] config.json 解析失败（按默认直执行处理）: ${e.message}")
        }
        true
    }

    /**
     * 解析技能根目录。
     *
     * 读不到时返回空串——这是**可观测的降级信号**，调用方据此决定显式失败（契约）
     * 或内置兜底（提示词），不得把空串当成"资产已就绪"。
     */
    public static func skillRoot(): String {
        if (let Some(v) <- getVariable(SddStageAssets.SKILL_ROOT_ENV)) {
            let t = v.trimAscii()
            if (!t.isEmpty()) {
                return t
            }
        }
        // 宿主工作目录下的默认部署形态：<cwd>/skills/sdd
        let fallback = "skills/sdd"
        try {
            if (exists(fallback)) {
                return fallback
            }
        } catch (_: Exception) {
            // 探测失败按"未找到"处理，由调用方显式失败
        }
        ""
    }

    /**
     * 读取 `prompts/<stage>.md` 正文。
     *
     * 读不到返回空串：提示词缺失不致命（可用内置最小 SOP 兜底），
     * 但会告警，便于发现打包漏文件。
     */
    public static func promptFor(stage: String): String {
        let p = SddStageAssets.readText("prompts/${stage}.md")
        if (p.isEmpty()) {
            LogUtils.warn("[SddStageAssets] 未读到阶段提示词（将用内置最小 SOP 兜底）: prompts/${stage}.md")
        }
        p
    }

    /**
     * 读取某直执行阶段的输出契约：`contracts/stage_contracts.json` 的 `stages.<stage>`。
     *
     * 文件缺失 / 非法 / 该阶段无条目一律返回 None。调用方**必须显式失败**，
     * 不得降级为"仅非空校验"——否则残次品会被当作本阶段产物推进流程。
     */
    public static func contractFor(stage: String): Option<JsonObject> {
        let raw = SddStageAssets.readText("contracts/stage_contracts.json")
        if (raw.isEmpty()) {
            return None<JsonObject>
        }
        try {
            let root = JsonValue.fromStr(raw).asObject()
            if (let Some(sv) <- root.get("stages")) {
                let stages = sv.asObject()
                if (let Some(c) <- stages.get(stage)) {
                    return Some<JsonObject>(c.asObject())
                }
            }
        } catch (e: Exception) {
            LogUtils.warn("[SddStageAssets] 输出契约解析失败: contracts/stage_contracts.json, ${e.message}")
        }
        return None<JsonObject>
    }

    /// 按技能根目录拼接相对路径后读取文本；根目录为空或无文件返回空串。
    private static func readText(relPath: String): String {
        let root = SddStageAssets.skillRoot()
        if (root.isEmpty()) {
            return ""
        }
        let absPath = "${root}/${relPath}"
        try {
            if (!exists(absPath)) {
                return ""
            }
            let file = File(absPath, OpenMode.Read)
            let reader = StringReader(file)
            let body = reader.readToEnd()
            reader.close()
            file.close()
            return body
        } catch (e: Exception) {
            LogUtils.warn("[SddStageAssets] 读取失败: ${absPath}, ${e.message}")
            return ""
        }
    }
}
