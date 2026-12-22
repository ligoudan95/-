---
title: 临时资源1系列
status: in-progress
baseline_commit: e958fa9a2d5f3bcab29f74e34eaa43ea9c86af34
type: feature
created: 2026-12-21
---
<frozen-after-approval>

## 目标
把已认可的日系西方奇幻方向接入当前 Demo，统一标记为「临时资源1系列」。图片通过项目指定的 gonghui-art 生成，只做本地裁切、去底、图集打包和显示适配。音乐和音效沿用试听方向，由本地制作。保留现有玩法、输入、存档与动画开关。不修改生图配置。

| 场景 | 操作 | 期望 | 边界 |
|---|---|---|---|
| 公会 | 购买、取消与整备 | 商品图、单价、现货、数量可辨，成功才播放成交 | 失败保留原因 |
| 远行 | 切换节点和队员 | 地点、头像、当前目标明确 | 不预画未获得的物品 |
| 棋盘 | 缩放、移动、使用技能 | 角色和命中测试同步，战斗声音分职业 | 取消不播命中，静音与跳过有效 |

</frozen-after-approval>

## 文件与验收
- [ ] `data/ui`、`scripts/presentation` 接入标题、大厅、探索、商店、道具、角色与地表，保留 1280×720 逻辑画布。检查 1920×1080、1440×900。
- [ ] `data/audio`、`soundscape.gd`、`campaign_screen.gd` 替换四首循环和短音，按技能和命中结果选择，保留设置。
- [ ] `tests` 验证媒体、棋盘操作和战役。用 Godot 4.8 检查导入，运行 run_all、run_p7_ui、run_rescue_ui。记录实际画面与限制。
