---
title: 'P1 战役状态与存档基础'
type: 'feature'
baseline_commit: '604efec7d18ac8e4835c0e027e15b34d4171724d'
created: '2026-12-18'
status: 'done'
context:
  - '{project-root}/_bmad-output/planning-artifacts/demo档案/03-技术与数据/Godot技术架构与代码规范案.md'
  - '{project-root}/_bmad-output/planning-artifacts/demo档案/03-技术与数据/存档与状态恢复案.md'
  - '{project-root}/_bmad-output/planning-artifacts/demo档案/03-技术与数据/内容数据与制作管线案.md'
---

# P1 战役状态与存档基础

## 意图

**问题：** 工程已确定 Godot 4.8、GDScript、稳定 ID、随机流和存档规则，但尚无相应运行基础。当前 Codex 也不能通过 Godot MCP 检查编辑器与场景。

**方案：** 安装并配置 Godot AI，建立最小战役状态、角色和任务 Resource、内容引用校验、版本化存档与随机流，形成 P1 的首个可运行基础切片。

## 范围与约束

**始终遵守：** 使用 Godot 4.8 和 GDScript。静态内容使用 Resource，业务引用使用稳定 ID。领域状态不依赖 UI。存档先解析和验证，再交付加载结果。重复结算 ID 不重复修改资源。存档采用三槽、每槽两份备份。MCP 只绑定本机回环地址和当前 Codex 用户。

**需另行决定：** 不迁移旧存档，不引入 C#，不改变已确认玩法规则或现有 Codex 模型配置。

**不做：** 不把测试用 JSON 当作静态游戏内容的运行时来源。不远程推送项目。不开启远程 MCP 监听。

## 输入输出与边界用例

| 情况 | 输入或状态 | 预期行为 | 错误处理 |
|---|---|---|---|
| 保存并读取 | 有效的新战役状态 | 保存后读回状态一致 | 写入或解析失败时返回错误，不报告成功 |
| 版本不支持 | 结构版本或内容版本未知 | 拒绝加载，不改动原存档和当前状态 | 返回可定位的版本错误 |
| 重复结算 | 相同稳定事件 ID 提交两次 | 资源只变化一次 | 第二次返回已处理结果 |
| 写入中断 | 临时文件不完整或损坏 | 原存档或有效备份仍可读取 | 忽略无效候选并报告恢复结果 |

## 代码地图

- `project.godot` 保存 Godot 4.8 工程设置和 Godot AI 插件启用项
- `addons/godot_ai/` 保存经过签名验证的 Godot AI 开发插件
- `scripts/domain/` 保存战役状态与领域数据
- `scripts/infrastructure/` 保存存档和内容校验
- `data/definitions/` 保存角色与任务 Resource 类型
- `tests/test_p1_foundation.gd` 和 `tests/fixtures/` 保存引擎测试与 Resource 样例

## 任务与验收

**执行任务**
- [x] 安装签名验证通过的 Godot AI v4.6.2 插件，追加 Codex MCP 配置，并在隔离的 Godot 4.8 工程副本验证握手、编辑器状态、场景树和 GDScript 诊断。
- [x] 建立版本化战役状态，包含战役 ID、日历、基础资源、稳定结算记录，以及带算法和引擎版本的独立随机流。
- [x] 建立角色与任务 Resource 类型、样例资源和重复 ID、节点与角色引用校验。
- [x] 实现三槽存档、临时文件验证、原子替换和每槽两份备份。
- [x] 加入保存读取、损坏档恢复、结构与内容版本拒绝、槽位隔离、幂等结算、随机流和 Resource 引用等 12 项引擎测试。

**验收标准**
- 给定 Godot AI 已在 Godot 4.8 编辑器启用，当 MCP 客户端调用 `editor_state`、`scene_get_hierarchy` 和 `script_create`，则能读取编辑器状态、场景树和 GDScript 诊断。
- 给定有效的新战役状态，当保存并重新加载，则状态、稳定 ID 和随机状态一致。
- 给定损坏存档或不支持版本，当加载，则错误可定位，原存档和当前状态不变。
- 给定相同结算事件重复提交，当应用资源变化，则只首次请求生效。
- 给定保存写入中断，当随后加载，则当前存档或最近有效备份可恢复。
- 给定文件在 Godot 4.8 无头编辑器中加载，当运行 `p1_foundation` 测试组，则 12 项测试全部通过。

## 验证记录

- Godot AI 插件安装包的 RSA 签名、版本、来源提交和文件清单均验证通过。
- Codex MCP 配置已写入当前 Windows 用户的 `config.toml`，端口为本机现存 Godot AI 配置使用的 8000 和 9500。
- MCP 握手、编辑器状态、场景树与 GDScript 诊断已在隔离的 Godot 4.8 工程副本验证。
- `p1_foundation` 测试组结果为 12 项通过、0 项失败。Godot AI 的测试工具仍返回通用缓存提示，编辑器已在测试前重启，且没有加载错误。
- 原 gonghui 编辑器在本轮开始前已打开，未能通过本会话可用的界面控制通道安全重载。主工程插件已启用并落盘，Codex 当前进程也尚未重新读取配置，需在 Godot 与 Codex 重载后才会连接到主工程。
- Codex MCP 桥接参数关闭了桥接遥测。Godot AI 编辑器插件自身的匿名遥测设置仍保持默认值。

## 建议审阅顺序

**状态和结算**

- 从 P1 状态建立处开始，先看数据所有权。
  [`campaign_state.gd:20`](../../scripts/domain/campaign_state.gd#L20)
- 核对稳定事件和资源变更的幂等边界。
  [`campaign_state.gd:77`](../../scripts/domain/campaign_state.gd#L77)
- 检查随机算法、引擎版本与字符串状态保存。
  [`campaign_state.gd:89`](../../scripts/domain/campaign_state.gd#L89)

**存档校验与恢复**

- 跟随临时文件验证到原子替换的保存流程。
  [`campaign_save_service.gd:24`](../../scripts/infrastructure/campaign_save_service.gd#L24)
- 检查版本校验发生在创建战役状态之前。
  [`campaign_save_service.gd:88`](../../scripts/infrastructure/campaign_save_service.gd#L88)
- 查看两份备份如何在新存档验证后轮换。
  [`campaign_save_service.gd:151`](../../scripts/infrastructure/campaign_save_service.gd#L151)
- 确认 Godot 对目标文件执行单次原子替换。
  [`campaign_save_service.gd:188`](../../scripts/infrastructure/campaign_save_service.gd#L188)

**内容定义与测试**

- 检查重复 ID 和跨 Resource 引用报告。
  [`content_validator.gd:6`](../../scripts/infrastructure/content_validator.gd#L6)
- 查看角色与任务 Resource 的字段约束。
  [`character_definition.gd:15`](../../data/definitions/character_definition.gd#L15)
  [`quest_definition.gd:16`](../../data/definitions/quest_definition.gd#L16)
- 检查恢复、版本拒绝、随机流和幂等结算用例。
  [`test_p1_foundation.gd:61`](../../tests/test_p1_foundation.gd#L61)

**Godot AI 工程设置**

- 核对主工程启用的插件路径与已验证版本。
  [`project.godot:41`](../../project.godot#L41)
  [`plugin.cfg:8`](../../addons/godot_ai/plugin.cfg#L8)