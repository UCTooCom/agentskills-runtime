# Slide Outline

## Meta
- Topic: LRT 长程任务触发 + 审计四元组（T-21）实测人工测试用例与场景
- Scenario: 内部工程验证——用户人工执行，验证 P2 闸口最后一项（审计四元组落值）
- Content Source: provided（本地源码 + 数据库 + spec 逐行核实）
- Research: skip — 触发链路、表名、验核 SQL 全部来自本地源码与数据库实证，无需联网
- Style: 工程测试手册 / 深色技术蓝 — 高对比、等宽字体展示 SQL 与指令、步骤卡片化
- Slide Count: 9
- Generated At: 2026-11-27T14:15:00+08:00

## Source Materials
- WebMCPProtocol.cj:54 LRT_TRIGGER_PREFIXES = [长程任务:, 长程任务：, /lrt]；:2181 extractLrtGoal（必须消息开头）
- DelegationService.cj:147 登录签发 [DelegationService] issued；:196/:240 登出 revoke + removeToken("u:"+userId)
- OperateLogService.cj:933 resolveDelegationTuple 从 TokenManager["u:"+userId] 取委托 token 验签；:1084 recordPluginLog（operation=execute 写审计）；:1126 recordMcpCallLog
- cordis_host_services.cj:487 execute 写才打审计，query/count 不打
- long-running-task/plugin.yaml tableWhitelist 12 张表（agent_tasks / long_running_task_artifact / crontab_log / agent_loop_metrics …）
- 历史查库：plugin 审计 301 行（update 175/insert 126）、tool 174 行，creator 全人类 id 但三列全 NULL（当时委托槽空）
- test-report.md §32.5 复验 SQL

## Slide-by-Slide Outline
1. **Slide 1 — Cover** — 测试目标：让 LRT 写操作把审计四元组从全 NULL 变成真实落值 | Layout: L01 | Image: no | Chart: no
2. **Slide 2 — 为什么上次失败** — 三个前提缺口：未重新登录 / 只 query 无 write / 登出清空槽 | Layout: L19 | Image: no | Chart: no
3. **Slide 3 — 通过判据** — 四元组落值 + creator=人类 + delegation 可圈选 | Layout: L11 | Image: no | Chart: no
4. **Slide 4 — 场景 A 准备** — 重启后重新登录 demo，确认 issued 日志，全程不登出 | Layout: L13 | Image: no | Chart: no
5. **Slide 5 — 场景 A 触发** — /lrt 开头指令 + 明确要求写库的 goal | Layout: L19 | Image: no | Chart: no
6. **Slide 6 — 场景 B 兜底** — 若 agent 不写库：MCP file_write / 直接 host.db execute 指令 | Layout: L08 | Image: no | Chart: no
7. **Slide 7 — 日志取证** — 三条关键日志 + 四元组落点判读 | Layout: L19 | Image: no | Chart: no
8. **Slide 8 — 查库验核** — §32.5 四条 SQL（A 计数 / B 明细 / C 圈选 / D 物化表） | Layout: L17 | Image: no | Chart: no
9. **Slide 9 — 判定与回退** — 通过则开 P2 闸口；失败按三分支定位 | Layout: L20 | Image: no | Chart: no

## Visual Rhythm Notes
- Chart-bearing slides at positions: none（数值判据用 KPI 卡片而非图表）
- Dark accent slides at positions: 1, 9
- 本次因画布工具不可用，改用 HTML 手册交付，保留 9 节结构与视觉节奏
