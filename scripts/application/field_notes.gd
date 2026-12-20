extends RefCounted

const TOPICS := {
	"save":["存档  /  旅途中的记录", "按 P 暂停，Ctrl+S 保存，Ctrl+L 读取。", "战斗时可在右上角「设置」中切换存档槽位，也可按 C 切换。"],
	"opening":["战斗  /  第一次行动", "右侧按敏捷排序，金色箭头指向当前队员。每回合有 3 AP。", "方向键选圆点格，Enter 预览，再按一次移动。移动消耗 1 AP。", "选敌人按两次 Enter 普攻，消耗 1 AP。Space 再确认结束行动。"],
	"explore":["探索  /  检定", "上下选人，左右选方法。掷 1d20 加修正，与难度 DC 比较。", "查看伤病和专长后按 Enter 提交。结果写入记录。"],
	"char.rogue.1":["战斗  /  乔芽的背刺", "敌人背后的蓝色闪烁格有额外伤害。先移动就位，再按 1 选背刺。", "确认前看右侧是否已计入背向加伤。"],
	"char.guard.1":["战斗  /  陆砚的重斩", "陆砚行动时按 1，选择相邻敌人，查看 AP 消耗再确认。", "重斩会让自己在下个回合疲劳。"],
	"char.mage.1":["战斗  /  闻星的奥术弹", "闻星行动时按 1，查看魔力消耗与目标。", "击杀会引发爆炸。确认前检查四邻格的误伤名单。"],
	"aid":["战斗  /  急救", "生命归零后，濒死数字表示剩余救援时限。", "走到相邻格按 H，选倒地队友，花 2 AP 救起。复起后暂时虚弱。"],
	"settle":["公会  /  委托结束", "全体入会成员的生命和魔力已恢复至当前上限，伤病仍在。", "查看成员状态。轻伤上限为 80%，重伤为 50% 且不能出勤。"],
	"clinic":["公会  /  轻伤治疗", "轻伤降低生命上限与探索检定。在医疗室选择轻伤成员。", "支付 20 金币，先解除轻伤，再恢复部分生命。也可先休息。"],
	"growth":["队伍成长  /  升级", "在养成室查看升级预览。基础成长 80%，职业修正按百分点相加。", "100% 保证提升 1 点。确认后升级，最高 5 级。"],
	"potion":["战斗  /  共享药剂", "按 J 选生命、K 选魔力。选择自己或相邻队员，再确认。", "每瓶消耗 1 AP。只要行动点、库存和目标允许，就能连续使用。"]}
var seen := []
var done := []
var lines := []
var played := []


func snapshot() -> Dictionary:
	return {"seen":seen.duplicate(),"done":done.duplicate(),"lines":lines.duplicate(),"played":played.duplicate()}


func restore(data: Dictionary) -> bool:
	for key in ["seen","done","lines","played"]:
		var entries: Variant = data.get(key,[])
		if not entries is Array or entries.any(func(v): return not v is String): return false
		if key in ["seen","done"] and entries.any(func(v): return v not in TOPICS and v not in ["move","attack","end"]): return false
	if data.get("lines",[]).size() > 200: return false
	for id in data.get("seen",[]):
		if id not in TOPICS: return false
	seen = data.get("seen",[]).duplicate()
	done = data.get("done",[]).duplicate()
	played = data.get("played",[]).duplicate()
	lines = data.get("lines",[]).duplicate()
	return true


func discover(id: String) -> bool:
	if id not in TOPICS or id in seen: return false
	seen.append(id)
	return true


func complete(id: String) -> void:
	discover(id)
	if id not in done: done.append(id)


func record(speaker: String, line: String) -> void:
	if line.is_empty(): return
	lines.append(speaker + "  ·  " + line)
	if lines.size() > 200: lines.pop_front()


func dialogue(id: String, speaker: String, line: String) -> void:
	if id in played: return
	played.append(id)
	record(speaker,line)


func sync(session) -> String:
	var fight = session.battle
	var campaign = fight.campaign if fight else session.state
	for key in campaign.completed_tutorial_ids:
		var id: String = key.trim_prefix("tutorial.")
		if id in TOPICS: complete(id)
	if fight:
		if fight.phase != "active": return ""
		if session.current_node() == "opening" and discover("opening"): return "opening"
		if discover(fight.lesson()) and not fight.needs_explanation(): return fight.lesson()
		for unit in fight.units.values():
			if not unit.enemy and unit.dying and discover("aid"): return "aid"
		if not fight.trip.is_empty() and not fight.trip.supplies.is_empty() and discover("potion"): return "potion"
	else:
		discover("save")
		if session.q.node in session.Definition.events: discover("explore")
		for node in session.q.reports:
			if node in session.Definition.events:
				complete("explore")
				dialogue(node+".choice","检定",session.q.reports[node][0])
			elif node == "reinforce": dialogue(node,"选择",session.q.reports[node][0])
		if session.Guild.phase(campaign) == "night" and discover("settle"): return "settle"
		if session.Guild.phase(campaign) == "day":
			discover("growth")
			if campaign.member_states.values().any(func(m): return m.injury == 1) and discover("clinic"): return "clinic"
	return ""


func action(kind: String, opening: bool) -> void:
	if kind in ["aid","potion"]: complete(kind)
	if opening and kind in ["move","attack","end"]:
		complete(kind)
		if "move" in done and "attack" in done and "end" in done: complete("opening")
