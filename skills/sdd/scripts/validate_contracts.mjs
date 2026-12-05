#!/usr/bin/env node
/**
 * 校验 SDD 的输出契约与模板标题是否一致。
 *
 * 背景：宿主按 required_sections 做「子串包含」判断（见 OPS.md §4.2）。
 * 契约与模板标题只要有一处不同步，该阶段就会每轮判失败、重派、最终卡在闸口。
 * 本脚本在打包/提交前把这类问题挡下来。
 *
 * 覆盖两条路径（5 → 2 迁移后的目标态）：
 *   1. 真派生步（research / test）的 `agents/*.md` output_contract；
 *   2. 文档直执行步（spec / design / task）的 `contracts/stage_contracts.json`。
 *
 * 三份文档子 agent 声明（sdd-spec-writer / sdd-design-writer / sdd-task-planner）
 * 已于 Phase 3 删除；若它们重新出现（仅回滚场景），本脚本给出提示但不判失败。
 *
 * 用法：
 *   node scripts/validate_contracts.mjs [--root <skill-dir>]
 *
 * 退出码：0 = 全部通过；1 = 存在不一致。
 */

import fs from "node:fs";
import path from "node:path";
import { fileURLToPath } from "node:url";

const HERE = path.dirname(fileURLToPath(import.meta.url));

// 真派生步的子 agent 声明 -> 模板（新增/重命名时同步维护）
const PRIMARY_AGENT_TEMPLATE_MAP = {
  "sdd-researcher": "templates/research-template.md",
  "sdd-tester": "templates/test-report-template.md",
};

// 已于 Phase 3 删除的文档子 agent：仅回滚场景会恢复，出现时提示
const RETIRED_AGENTS = ["sdd-spec-writer", "sdd-design-writer", "sdd-task-planner"];

// 文档直执行步：契约单一来源
const STAGE_CONTRACT_FILE = "contracts/stage_contracts.json";

function readFrontmatter(text) {
  const lines = text.split(/\r?\n/);
  if (!lines.length || lines[0].trim() !== "---") return [];
  for (let i = 1; i < lines.length; i++) {
    if (lines[i].trim() === "---") return lines.slice(1, i);
  }
  return [];
}

function extractRequiredSections(frontmatter) {
  const sections = [];
  let inContract = false;
  let inSections = false;
  let baseIndent = 0;

  for (const raw of frontmatter) {
    if (!raw.trim()) continue;
    const indent = raw.length - raw.trimStart().length;
    const stripped = raw.trim();

    if (stripped.startsWith("output_contract:")) {
      inContract = true;
      continue;
    }
    if (!inContract) continue;

    if (stripped.startsWith("required_sections:")) {
      inSections = true;
      baseIndent = indent;
      continue;
    }

    if (inSections) {
      if (stripped.startsWith("- ") && indent > baseIndent) {
        const value = stripped.slice(2).trim().replace(/^['"]|['"]$/g, "");
        if (value) sections.push(value);
        continue;
      }
      if (indent <= baseIndent) {
        inSections = false;
        inContract = false;
      }
    }
  }
  return sections;
}

function parseRoot(argv) {
  const idx = argv.indexOf("--root");
  if (idx >= 0 && argv[idx + 1]) return path.resolve(argv[idx + 1]);
  return path.resolve(HERE, "..");
}

function readText(file) {
  return fs.readFileSync(file, "utf8").replace(/\\/g, "");
}

function checkAgent(root, agentName, templateRel) {
  const agentsDir = path.join(root, "agents");
  const agentFile = path.join(agentsDir, `${agentName}.md`);
  const templateFile = path.join(root, templateRel);

  if (!fs.existsSync(agentFile)) {
    console.log(`[FAIL] 缺少子 agent 声明: ${agentFile}`);
    return 1;
  }
  if (!fs.existsSync(templateFile)) {
    console.log(`[FAIL] 缺少模板: ${templateFile}`);
    return 1;
  }

  const sections = extractRequiredSections(readFrontmatter(fs.readFileSync(agentFile, "utf8")));
  if (!sections.length) {
    console.log(`[WARN] ${agentName}: 未声明 output_contract.required_sections（跳过）`);
    return 0;
  }

  const templateText = readText(templateFile);
  const missing = sections.filter((s) => !templateText.includes(s));
  if (missing.length) {
    console.log(`[FAIL] ${agentName} vs ${templateRel}`);
    for (const s of missing) console.log(`       缺失章节（子串未命中）: ${s}`);
    return 1;
  }
  console.log(`[OK]   ${agentName} vs ${templateRel}（${sections.length} 节全部命中）`);
  return 0;
}

function checkStageContracts(root) {
  const contractFile = path.join(root, STAGE_CONTRACT_FILE);
  if (!fs.existsSync(contractFile)) {
    console.log(`[FAIL] 缺少文档直执行契约: ${contractFile}`);
    return 1;
  }

  let parsed;
  try {
    parsed = JSON.parse(fs.readFileSync(contractFile, "utf8"));
  } catch (e) {
    console.log(`[FAIL] 契约 JSON 解析失败: ${contractFile}: ${e.message}`);
    return 1;
  }

  const stages = parsed && parsed.stages ? parsed.stages : {};
  const names = Object.keys(stages);
  if (!names.length) {
    console.log(`[FAIL] ${STAGE_CONTRACT_FILE} 未声明任何 stages`);
    return 1;
  }

  let failures = 0;
  for (const stage of names) {
    const c = stages[stage] || {};
    const sections = Array.isArray(c.required_sections) ? c.required_sections : [];
    const templateRel = c.template || "";
    let stageFailed = false;

    if (!sections.length) {
      console.log(`[FAIL] stage '${stage}': required_sections 为空`);
      failures++;
      continue;
    }
    if (!templateRel) {
      console.log(`[FAIL] stage '${stage}': 未声明 template`);
      failures++;
      continue;
    }

    const templateFile = path.join(root, templateRel);
    if (!fs.existsSync(templateFile)) {
      console.log(`[FAIL] stage '${stage}': 缺少模板 ${templateRel}`);
      failures++;
      continue;
    }
    const templateText = readText(templateFile);
    const missingInTemplate = sections.filter((s) => !templateText.includes(s));
    if (missingInTemplate.length) {
      stageFailed = true;
      console.log(`[FAIL] stage '${stage}' vs ${templateRel}`);
      for (const s of missingInTemplate) console.log(`       缺失章节（子串未命中）: ${s}`);
    }

    // 提示词是直执行的唯一说明书：章节名也必须出现，否则模型看不到要求
    const promptFile = path.join(root, "prompts", `${stage}.md`);
    if (!fs.existsSync(promptFile)) {
      stageFailed = true;
      console.log(`[FAIL] stage '${stage}': 缺少提示词 prompts/${stage}.md`);
    } else {
      const promptText = readText(promptFile);
      const missingInPrompt = sections.filter((s) => !promptText.includes(s));
      if (missingInPrompt.length) {
        stageFailed = true;
        console.log(`[FAIL] stage '${stage}' vs prompts/${stage}.md`);
        for (const s of missingInPrompt) console.log(`       提示词未列出章节: ${s}`);
      }
    }

    if (stageFailed) {
      failures++;
    } else {
      console.log(`[OK]   stage '${stage}' vs ${templateRel} + prompts/${stage}.md（${sections.length} 节全部命中）`);
    }
  }
  return failures;
}

function checkSkillConfig(root) {
  const file = path.join(root, "config.json");
  if (!fs.existsSync(file)) {
    console.log("[FAIL] 缺少技能级配置: config.json");
    return 1;
  }
  try {
    const cfg = JSON.parse(fs.readFileSync(file, "utf8"));
    if (typeof cfg.directDocStages !== "boolean") {
      console.log("[FAIL] config.json: directDocStages 必须为布尔值");
      return 1;
    }
    console.log(`[OK]   config.json（directDocStages=${cfg.directDocStages}，false 仅用于回滚）`);
    return 0;
  } catch (e) {
    console.log(`[FAIL] config.json 解析失败: ${e.message}`);
    return 1;
  }
}

function checkRetiredAgents(root) {
  const agentsDir = path.join(root, "agents");
  for (const name of RETIRED_AGENTS) {
    if (fs.existsSync(path.join(agentsDir, `${name}.md`))) {
      console.log(`[WARN] 检测到已下线的文档子 agent 声明: agents/${name}.md（仅回滚时应存在，注意 config.json 应为 false）`);
    }
  }
}

function main() {
  const root = parseRoot(process.argv.slice(2));
  const agentsDir = path.join(root, "agents");
  if (!fs.existsSync(agentsDir)) {
    console.error(`[FAIL] 找不到 agents 目录: ${agentsDir}`);
    return 1;
  }

  let failures = 0;
  let checked = 0;

  console.log("== 真派生步（research / test）==");
  for (const [agentName, templateRel] of Object.entries(PRIMARY_AGENT_TEMPLATE_MAP)) {
    const f = checkAgent(root, agentName, templateRel);
    failures += f;
    if (!f) checked++;
  }

  console.log("\n== 已下线文档子 agent 检查 ==");
  checkRetiredAgents(root);

  console.log("\n== 文档直执行步（spec / design / task）==");
  failures += checkStageContracts(root);

  console.log("\n== 技能级配置 ==");
  failures += checkSkillConfig(root);

  console.log("");
  if (failures) {
    console.log(`结果：${failures} 处不一致（已检查 ${checked} 个真派生 agent + 直执行契约）。`);
    console.log("修法：改契约或改模板/提示词标题，二者必须逐字一致（子串包含即可）。");
    return 1;
  }
  console.log(`结果：全部通过（已检查 ${checked} 个真派生 agent + 直执行契约）。`);
  return 0;
}

process.exit(main());
