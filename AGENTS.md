# gonghui · Godot 4.8

使用简体中文交流和编写设计文档。项目处于早期玩法探索阶段，根据当前任务选用 `.agents/skills/` 中的 BMAD Game Dev Studio 技能。

- 探索玩法时用 `$gds-brainstorm-game`，围绕玩家目标、关键选择和即时反馈比较方案。需要整理方向时用 `$gds-create-game-brief`。
- 设计交互时用 `$gds-ux`，从玩家的一次完整操作出发，说明输入、界面状态、反馈和取消或失败后的恢复方式。
- 实现原型时用 `$gds-quick-dev`，优先做能验证本轮假设的最小可玩循环。可用时通过 Godot MCP 检查场景、运行原型并查看报错。
- 设计试玩时用 `$gds-playtest-plan`，明确要观察的玩家行为，区分实际运行结果和仍需真人试玩的体验问题。

按需使用各项技能。策划产物放在 `_bmad-output/planning-artifacts/`，实现记录放在 `_bmad-output/implementation-artifacts/`。

## 美术与生图

美术任务使用 `$gonghui-art`（`.agents/skills/gonghui-art/SKILL.md`）。用户已授权当前主模型根据任务自主决定是否调用指定的 KenAPI 生图接口，无需询问是否生图。用户明确要求生图或禁止生图时，按其指令执行。

这是模型调度规则中仅限图片生成的例外。默认使用 `gpt-image-2.6-sunburst`，通过技能脚本调用，密钥从 Windows 凭据管理器读取。提示词设计、图片检查、代码和其他工作仍由当前主模型直接完成，不自动改用其他模型或服务。
