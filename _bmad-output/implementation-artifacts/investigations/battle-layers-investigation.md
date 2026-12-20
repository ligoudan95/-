# 战棋图层复盘与修复决策清单

2026-12-19 · Windows · Godot 4.8 stable · 当前工作区 · 检查已完成，未修改游戏

## 结论

记录了七组可复现现象。优先建议处理关卡交互误点、缩小后点敌人选错格、倒地信息被遮三项。行动箭头盖住后排面部已获接受，不列入问题，以下各项均可单独决定。

## 检查方式与证据范围

通过 `scenes/forest_opening.tscn` 渲染并截取局部。先检查部署、普通回合和场景绘制顺序，再对照两档缩放，向同一游戏输入处理函数传入鼠标事件，读取实际预览结果。开局视野用单场原始部署。其余场景在隔离运行中设置指定站位、濒死状态、装备或关卡条件，动画取中间帧。测试未写入玩家存档。大部分截图为 1920 × 1080，另在 1440 × 900 核对预警和设置菜单。对照图经过裁剪与排版，黄圈及指示线为截图注解。

[运行记录摘录](battle-layers/observations.txt) · 当前逻辑坐标为 1280 × 720，按窗口等比缩放。以下格坐标从零开始。

## 影响点击的两项

![关卡按钮与点击选格](battle-layers/01-clicks.png)

### 01　第四技能抢走「撤离」和「装置」点击　优先级高

- 在正面突围中让沈弦携匣站到 (1,4)，在封印深处让他满足启动条件并站到 (4,4)。装备四个技能，两个操作的规则预览均返回可用。点击各自按钮中心，都进入第四技能「压制射击」。撤离场景还会报没有合法目标。
- 第四技能的横向范围为 [762,891)，交互按钮为 [798,892)，纵向完全相同。94 个逻辑单位中有 93 个重叠。交互按钮后画，鼠标却先检查第四技能。见 `scripts/presentation/battle_screen.gd:112`、`scripts/presentation/battle_screen.gd:542`、`scripts/presentation/battle_screen.gd:546` 和 `scripts/presentation/rescue_screen.gd:147`。
- 决策点是是否给关卡交互预留独立位置，保留四个技能同时可用。

### 02　点敌人脸部却预览移动　优先级高

- 乔芽在 (2,5)，短刃甲在 (3,5)，后格 (4,6) 为空。点击敌人脚点正上方 38 个逻辑单位。1.0 倍进入移动预览，1.5 倍进入普攻预览。都停在预览，未执行。
- `scripts/presentation/battle_screen.gd:123` 为后格中心保留了半径 9 的点选区域。1.0 倍时测试点距后格中心仅 2，1.5 倍时为 22。固定大小的角色与可缩放地格产生了命中冲突。是否让可见敌人优先，需要兼顾点选背后空格。

## 影响战场判断的两项

![急救及开局视野](battle-layers/02-board.png)

### 03　石墙或前排角色盖住濒死倒计时　优先级高

- 闻星倒在 (6,5)，乔芽在 (6,4)。选急救并悬停闻星的行动条，侧栏显示「濒死2」，棋盘上的文字被墙遮住。急救规则仍允许该目标。将闻星移到 (4,6)，前排短刃甲在 (3,5)，乔芽在 (4,5)。1.5 倍被前排血条压住，1.0 倍被前排角色遮挡。
- `scripts/presentation/forest_board.gd:147` 把倒计时画在角色所在的地面。`scripts/presentation/forest_board.gd:318` 按脚点排前后，后画的墙和前排会覆盖文字。`scripts/presentation/forest_board.gd:313` 只给存活角色补画头顶信息。可单独决定是否保护倒计时，保持角色和墙的正常前后关系。

### 04　默认视野裁掉部分可移动格　优先级中

- 林道单场第一回合，乔芽可移动 43 格。1.5 倍时有 6 个格心在左边界以外，其中 (0,9)、(0,8)、(1,9) 连最右顶点都在画外。另三个还能看到一部分。1.0 倍能看到最左格，键盘移动光标到 (0,9) 也能带动画面。
- `scripts/presentation/forest_board.gd:41` 和 `scripts/presentation/forest_board.gd:215` 根据角色、悬停或键盘光标取景，随后 `scripts/presentation/forest_board.gd:222` 才计算可达格。是否为鼠标增加边缘取景可以单独决定，不要求改变默认倍率。

## 文字遮挡与回合反馈

![首领预警、演练与换人](battle-layers/03-hud.png)

### 05　首领预警压住角色和药剂按钮　优先级中

- 在最终战第三阶段让首领处于 (3,3)，预警中心为 (1,4)。棋盘左下金字横穿角色。底栏重复的预警末尾伸进「生命」按钮。两种分辨率均能看到遮挡。
- `scripts/presentation/campaign_view.gd:14` 在棋盘上固定位置补画金字。`scripts/presentation/battle_screen.gd:544` 和 `scripts/presentation/battle_screen.gd:557` 至 `scripts/presentation/battle_screen.gd:562` 先画按钮再按字符数截提示，没有按实际可用宽度裁切。可决定是否为预警保留独立位置。

### 06　演练时名字、血条与命中标记相互遮挡　优先级低

- 演练中让闻星在 (2,4) 预览「烈焰爆发」，中心 (3,6)，敌人位于 (3,5)、(3,6)、(4,6)。1.5 倍下名字与「敌」徽记相碰，在 1.0 倍更加明显。只记录文字和标记的辨识问题，不包含行动箭头挡脸。
- `scripts/presentation/forest_board.gd:169`、`scripts/presentation/forest_board.gd:180`、`scripts/presentation/forest_board.gd:309` 至 `scripts/presentation/forest_board.gd:313` 用固定偏移显示徽记、姓名和血条，姓名最后绘制时没有检查相邻信息。

### 07　攻击动画期间底栏提前换人　优先级低

- 乔芽移动后用背刺耗尽 AP，在普通动画约 36% 处，右侧仍高亮乔芽，底栏已显示短刃甲的 2 AP 和敌方意图。它属于不同区域刷新时间不一致，未发现这会让敌方提前执行。
- `scripts/presentation/campaign_screen.gd:384` 先结算，再于 `scripts/presentation/campaign_screen.gd:399` 记录动画。`scripts/presentation/forest_board.gd:134` 和 `scripts/presentation/battle_screen.gd:386` 按动画角色高亮，`scripts/presentation/battle_screen.gd:476` 按结算后的角色写底栏。可决定是否保留提前预告。

## 已排除和未覆盖项

- 在本次检查的普通移动、背刺、技能范围、路线、攻击和演练预览中，未复现地格盖住角色身体。`scripts/presentation/forest_board.gd:303` 至 `scripts/presentation/forest_board.gd:313` 的顺序为地面提示、角色与墙、徽记、冲击效果、存活角色信息。预警文字属于额外绘制的界面。
- 设置菜单、普通悬停和囚笼预览的抽查未见额外图层异常。密集站位的头顶箭头保持现有样式。
- 上述现象有截图或输入记录支持。优先级是建议。未穷举每张地图、所有中间倍率和窗口比例，未统计自然战局中的发生频率，未做真人可读性测试。
