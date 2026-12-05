# 代码版本管理 SOP（git）

> 由 SKILL.md 按需加载。何时读：本轮任一阶段闸口 `confirm` 后、或人工回传"编译通过"后。

SDD 是"每步落盘 + 每步闸口"的流水线，版本管理应与之同频：**闸口确认即提交，不让已确认产物游离在版本库之外**。

## 前置判定（git 是否可用）

只在用户开发环境 git 可用时执行本 SOP；判定失败则跳过并提示，不要自行 `git init` 或伪造提交。

```bash
git --version && git rev-parse --is-inside-work-tree 2>/dev/null
```

## 两条硬规则

1. **编译通过即提交（编译由人工执行）**：AI 不运行 `cjpm build`；人工在独立 cmd 回传"构建通过（无 error、return code 0）"后，立即把本轮改动提交；
2. **测试确认通过即纳入版本管理**：用户在某步闸口 `confirm`（尤其 `gate-code` 或测试步验收通过）后，及时把对应代码 `git add` + `commit`，不等、不攒。

## 推荐提交节奏（与闸口对齐）

| 时机 | 提交内容 | 提交信息示例 |
|---|---|---|
| research/spec/design/task 任一步 `confirm` | 该步阶段文档 | `docs(sdd): confirm {feature_name} {stage} (#round)` |
| `gate-code` 确认（编译已过） | 本轮 code 产出 | `feat({feature_name}): implement {stage} (#round)` |
| 测试步验收通过 | 含测试补强的最终代码 | `test({feature_name}): verify {stage} (#round)` |
| 修复编译/测试阻断后重新绿 | 修复 diff | `fix({feature_name}): resolve build/test blocker` |

## 禁区

- **失败的 `cjpm build` 不提交**（编译未过 = 产物不可信）；
- **用户尚未确认的中间态不强行入库**（revise 中的草稿、未过闸口的 code 不要 commit）；
- **不替用户做 `git push` / `git reset --hard` / 强制推送**等改变远端或历史的高风险操作；push 须用户显式授权；
- 不提交构建产物（`target/`、`*.exe`、日志 `*.log`）——这类应在 `.gitignore` 排除，提交时显式 `git add` 源码与文档，避免 `git add -A` 误吞。
