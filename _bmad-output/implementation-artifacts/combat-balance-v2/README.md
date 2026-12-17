# 战斗数值模型

本目录为当前独立Python战斗模型，验证玩家主属性相对创建基准每点5%的伤害成长倍率，并记录代表性战场结果。实现版本为 `numeric-v2-primary-damage`，目录和数据文件名中的v2用于对应当前可复现结果。

## 文件

| 文件 | 用途 |
| --- | --- |
| `simulate.py` | 独立格子战斗与批量模拟 |
| `parameters-v2.json` | 25技能基础参数、固定角色敌人夹具、种子与成长剖面 |
| `test_simulate.py` | 20项模型回归 |
| `results-v2.json` | 每场景200样本的模拟结果 |
| `probe_skills.py`、`skill-probes-v2.json` | 技能组合固定目标算例 |

## 运行

在项目根目录执行。

```powershell
python _bmad-output/implementation-artifacts/combat-balance-v2/simulate.py --config parameters-v2.json --samples 200 --out results-v2.json
python _bmad-output/implementation-artifacts/combat-balance-v2/probe_skills.py
python -m unittest discover -s _bmad-output/implementation-artifacts/combat-balance-v2 -p "test_*.py" -v
```

## 适用范围

模型对比不成长、期望成长与高成长三种主属性剖面。期望成长采用每级0.5点累计后向下取整的确定性面板，基于每属性50%的基础成长概率，尚未加入职业、特质与专长修正，也未逐次模拟随机属性成长。

模型使用固定属性、地图和启发式策略，玩家固定85%、敌人固定80%命中，未实现正式属性命中与敏捷闪避。完整菱形背刺、奥术弹爆炸、复活虚弱、普通急救、濒死重伤、装置及正式Boss技能等仍未覆盖。参数文件中的这些简化只供模型研究，正式规则以规划责任案为准。

当前结果与限制见[战斗数值模型验证](../../planning-artifacts/demo档案/04-数值与验收/战斗数值模型验证.md)，现行25技能定义见[五职业技能设计案](../../planning-artifacts/demo档案/01-玩法系统/五职业技能设计案.md)。Python模型测试通过不代表Godot功能或真人试玩通过。
