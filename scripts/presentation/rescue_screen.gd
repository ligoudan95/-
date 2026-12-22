extends "res://scripts/presentation/battle_screen.gd"

const NAMES := {"opening":"林道入口", "camp":"旧营地", "valley":"河谷岔路", "shelter":"石棚",
	"testimony":"第二组证词", "reinforce":"增援入会", "ritual":"仪式遗址", "site":"仪式现场", "guild":"公会夜晚"}
const STORY := {
	"opening":["讨伐小队失联。天黑前，沿他们留下的路标找到幸存者。", "陆砚、闻星和乔芽已集结。清理林道上的三名哥布林。"],
	"camp":["篝火已经熄灭。帐篷后传来两名伤员的呼救。", "选择队员救援。即使检定失败，仍能救人并取得证词。"],
	"valley":["溪水暴涨，对岸的石棚下有人挥动火把。", "失败时操作成员损失 4 生命，最低保留 1。自然 1 改为轻伤。"],
	"shelter":["石棚里的幸存者正被围攻。击败敌人，救出第二组。", "按提示使用技能，队友倒地时靠近按 H 急救。"],
	"testimony":["“图上说是捷径。我们刚过河，两侧的退路就被封死了。”", "两组证词都指向陷阱。再核对细节，查明伏击经过。"],
	"reinforce":["讨伐委托是个骗局。还有一人失踪，足迹通往仪式遗址。", "沈弦和白芷均已入会，各获 50 经验。选一人同行。"],
	"ritual":["失踪者被锁在祭坛旁。击败仪式首领即可救人。", "也可在囚笼四邻格花 2 AP 提前救人，令首领下回合少 1 AP。"],
	"site":["首领已经倒下。你可以再查看一次现场，或直接返会。", "现场只能调查一次。离开后无法返回。"],
}
var choice := 0
var method := 0
var prompt := ""
var review := -1
var auto_error := ""
var save_root := "user://p4"


func _battle_modal_open() -> bool:
	return super() or prompt != "" or (rescue != null and (not rescue.battle or rescue.battle.needs_explanation()))


func _process(delta: float) -> void:
	if _board_blocked(): return
	super(delta)


func _reset_cursor() -> void:
	# 最后一击仍需当前棋盘。播放或跳过后再结算委托并自动保存。
	if motion and b.phase in ["victory","defeat"]:
		super()
		return
	if rescue and rescue.finish_victory():
		_changed()
		return
	super()
	if rescue and b.phase == "defeat": _auto_save()


func _auto_save() -> void:
	_write_auto()


func _write_auto() -> void:
	var result := rescue.save_slot(0)
	auto_error = "" if result.ok else result.get("error_code","invalid_state")
	if auto_error: message = "自动保存失败，进度仍在内存。F5 重试，P 打开存档列表。"


func _changed() -> void:
	choice = 0
	method = 0
	pending.clear()
	points.clear()
	manual = false
	mode = ""
	intent = {}
	message = ""
	if rescue.battle: _reset_cursor()
	_auto_save()
	queue_redraw()


func _load_rescue(index: int) -> void:
	var candidate := Rescue.new(save_root)
	var result := candidate.load_auto(-index) if index < 0 else candidate.load_slot(index)
	if not result.ok:
		message = "没有有效的委托存档，当前进度已保留。"
		return
	rescue = candidate
	auto_error = ""
	review = -1
	choice = 0
	method = 0
	if rescue.battle: super._reset_cursor()
	message = "已从备份恢复" if result.recovered else "已读取委托进度"


func _write_manual() -> void:
	message = "已保存委托至槽位 %d" % slot if rescue.save_slot(slot).ok else "无法保存，原档保留。"


func _confirm(key: String) -> void:
	if key == "cancel":
		prompt = ""
		return
	if key != "accept": return
	var command := prompt
	prompt = ""
	match command:
		"new":
			rescue = Rescue.new(save_root)
			_changed()
		"leave":
			if rescue.abandon(): _changed()
		"skip":
			if rescue.return_home(): _changed()
		"load": _load_rescue(slot)
		"save": _write_manual()
		"lesson":
			b.execute(b.preview("lesson"),b.actor().enemy)
			_reset_cursor()


func _action(key: String) -> void:
	queue_redraw()
	if prompt != "":
		_confirm(key)
		return
	if not rescue:
		if b.phase == "deployment" and overlay.is_empty() and key == "quest":
			prompt = "new"
			if not FileAccess.file_exists(Rescue.new(save_root).automatic.get_slot_path(1)): _confirm("accept")
		elif b.phase == "deployment" and overlay.is_empty() and key == "resume": _load_rescue(0)
		else: super(key)
		return
	message = ""
	if not overlay.is_empty():
		super(key)
		return
	if rescue.battle and rescue.battle.needs_explanation():
		if key == "accept":
			prompt = "lesson"
			_confirm(key)
		return
	if review >= 0:
		if key in ["cancel","log","accept"]: review = -1
		elif key in ["left","right"]: review = posmod(review + (1 if key == "right" else -1),rescue.q.reports.size())
		return
	if key in ["save","load","slot"]:
		if rescue.battle and (not pending.is_empty() or manual or mode != "" or (b.phase == "active" and b.actor().enemy)):
			message = "请先结束预览或等待敌方行动完成"
		elif key == "slot": slot = slot % 3 + 1
		elif key == "load" or rescue.saves.has_slot_files(slot): prompt = key
		else: _write_manual()
		return
	if not rescue.battle:
		_map_action(key)
		return
	if key == "train": return
	if b.phase == "defeat" and key == "abandon": prompt = "leave"
	elif b.phase == "defeat" and key == "accept":
		if rescue.retry(): _changed()
	elif b.phase == "deployment" and key == "cancel":
		rescue.cancel_deployment()
		_changed()
	elif key in ["cage0","cage1","finish"] and not b.encounter.starts.is_empty() and b.phase == "active" and pending.is_empty() and not b.actor().enemy and not manual and mode.is_empty():
		if key == "finish":
			var exit := not b.encounter.exits.is_empty()
			var interaction := b.preview("exit" if exit else "device",b.actor().pos if exit else b.encounter.device)
			if interaction.ok: pending = interaction
			else: message = interaction.message
		else:
			mode = "potion"
			skill_key = "item.health" if key == "cage0" else "item.mana"
			cursor = b.actor().pos
	elif key.begins_with("cage") and b.phase == "active" and pending.is_empty() and not b.actor().enemy:
		var plan := b.preview("cage",b.encounter.cage,[],key.right(1))
		if plan.ok:
			pending = plan
			cursor = plan.cell
		else: message = plan.message
	else: super(key)


func _choices() -> Array:
	if rescue.q.node == "reinforce": return Rescue.RECRUITS
	return rescue.eligible()


func _map_action(key: String) -> void:
	var node: String = rescue.q.node
	var ids := _choices()
	if key == "log" and not rescue.q.reports.is_empty(): review = rescue.q.reports.size()-1
	elif key.begins_with("review") and int(key.right(1)) < rescue.q.reports.size(): review = int(key.right(1))
	elif key == "abandon" and rescue.q.status == "active": prompt = "leave"
	elif key == "finish" and node == "site": prompt = "skip"
	elif key == "cancel":
		rescue = null
		_reset_cursor()
	elif key in ["up","down"] and not ids.is_empty(): choice = posmod(choice + (1 if key == "down" else -1),ids.size())
	elif key.begins_with("member"): choice = int(key.right(1))
	elif key in ["left","right"]: method = 1-method
	elif key in ["slot_1","slot_2"]: method = int(key.right(1))-1
	elif key == "accept":
		if node in Rescue.MAPS:
			if rescue.deploy(node): _changed()
		elif node == "reinforce":
			if rescue.reinforce(ids[choice]): _changed()
		elif rescue.investigate(node,ids[choice],method): _changed()


func _draw() -> void:
	if rescue and not rescue.battle: _map()
	else: super()
	if review >= 0:
		_draw_review()
	elif rescue and rescue.battle and rescue.battle.needs_explanation():
		var skill := rescue.battle.lesson()
		_dialog(Catalog.skills[skill].label + " · 目标或角色不可用",Skills.TIPS[skill],false)
	elif prompt != "":
		var labels := {"new":["开始新的搜救委托？","下一次自动保存会替换原进度，手动槽会保留。"],
			"skip":["离开现场？","返会后无法再调查此处。"], "leave":["确认放弃搜救并返会？","原委托关闭，失去临时战利品，保留此前经验。"],
			"save":["覆盖委托存档 %d？" % slot,"该槽的当前记录将被替换。"],
			"load":["读取委托存档 %d？" % slot,"尚未保存的进度将丢失。"]}
		if prompt == "leave" and rescue.state.guild.get("phase") == "away":
			labels.leave = ["确认放弃委托？","进入坏结局并结束 Demo。" if rescue.state.guild.next == Rescue.Trip.RUINS else "失去临时战利品和任务物品，返会后开放委托三。"]
		_dialog(labels[prompt][0],labels[prompt][1],true)


func _draw_review() -> void:
	buttons.clear()
	var node: String = rescue.q.route[review]
	var lines: Array = rescue.q.reports[node]
	draw_rect(Rect2(0,0,1280,720),Color("071520cd"))
	draw_rect(Rect2(280,205,720,310),PANEL)
	draw_rect(Rect2(280,205,720,310),GOLD,false,1)
	text(314,258,"搜救记录   /   " + NAMES[node],24,GOLD)
	for i in lines.size(): text(314,306+i*31,lines[i],17,PAPER)
	_button("left",314,442,175,"←  上一处")
	_button("right",500,442,175,"下一处  →")
	_button("cancel",762,442,205,"关闭   Esc",true)


func _dialog(title: String, detail: String, cancelable: bool) -> void:
	buttons.clear()
	draw_rect(Rect2(0,0,1280,720),Color("071520cd"))
	draw_rect(Rect2(360,250,560,220),PANEL)
	draw_rect(Rect2(360,250,560,220),GOLD,false,1)
	text(394,310,title,24,GOLD)
	text(394,354,detail,17,PAPER)
	if cancelable: _button("cancel",396,395,190,"取消  Esc")
	_button("accept",684,395,200,"确认  Enter",true)


func story_line(x: int, y: int, line: String, _speaker: String, _index: int) -> void:
	text(x,y,line,18,PAPER)


func _map() -> void:
	buttons.clear()
	var q := rescue.q
	var node: String = q.node
	Art.backdrop(self,node,Color("485464"))
	draw_rect(Rect2(0,76,1280,78),Color("102336c9"))
	draw_rect(Rect2(0,625,1280,95),Color("102336d9"))
	draw_rect(Rect2(0,0,1280,76),INK)
	draw_texture_rect(Art.BADGE,Rect2(19,10,54,54),false)
	text(87,48,"失联小队搜救",26,PAPER)
	text(273,46,"委托一  /  第 1 日   ·   %d 金币" % rescue.state.gold,17,GOLD)
	_button("slot",720,18,108,"槽位 %d  C" % slot)
	_button("save",837,18,128,"保存  Ctrl+S")
	_button("load",974,18,128,"读取  Ctrl+L")
	_button("cancel",1111,18,145,"暂停  Esc")
	var last := Vector2.ZERO
	for i in q.route.size():
		var pos := Vector2(99+i*134,99)
		if i: draw_dashed_line(last,pos,EDGE.lightened(0.3),3,8)
		last = pos
	for i in q.route.size():
		var pos := Vector2(99+i*134,99)
		var current: bool = q.route[i] == node
		if q.reports.has(q.route[i]): buttons["review"+str(i)] = Rect2(pos-Vector2(60,23),Vector2(120,75))
		diamond(pos,INK,0.65)
		diamond(pos,GOLD if current else MINT,0.62,2)
		diamond(pos,GOLD if current else MINT,0.3)
		text(pos.x-65,pos.y+42,NAMES[q.route[i]],17,GOLD if current else DIM,130)
	Art.panel(self,Rect2(796,166,452,445))
	var caption: String = NAMES[node]
	if node == "guild": caption += {"success":"   /   搜救成功","failure":"   /   放弃搜救","withdrawn":"   /   主动撤离"}[q.status]
	var lines: Array = STORY.get(node,[])
	if node == "guild":
		lines = ["全体按伤病上限恢复。休息后处理必要剧情，再开放经营。", "带回根茎 ×%d    损失根茎 ×%d" % [rescue.state.inventory.get("item.root",0),q.lost]]
		if not rescue.state.permanent_clue_ids.is_empty(): lines.append("档案已收录仪式残符，尚待核对。")
	var event := node in Rescue.Definition.events
	var report_y: int = 592 - 24 * (q.report.size()-1)
	var top := report_y - 81 - 27*lines.size() - (80 if event else 0)
	Art.vista(self,node,Rect2(32,166,746,top-166))
	Art.panel(self,Rect2(32,top,746,611-top))
	text(58,top+35,caption,24,GOLD)
	for i in lines.size(): story_line(58,top+65+i*27,lines[i],NAMES[node],i)
	var action := "查看部署"
	if event:
		var plan := rescue.preview_event(node,_choices()[choice],method)
		for i in 2:
			var option: Array = Rescue.Definition.events[node].methods[i]
			_button("slot_"+str(i+1),58+i*197,report_y-100,185,"%d   %s" % [i+1,option[0]],method == i)
		text(58,report_y-35,"%s  1d20 %+d  /  DC %d    属性 %+d    专长 %+d    轻伤 %+d" % [plan.attribute,plan.bonus,plan.dc,plan.modifier,plan.specialty,plan.injury],16,MINT)
		action = "确认检定"
	elif node == "reinforce": action = "确认同行"
	elif node == "guild": action = "免费休息"
	if q.report: draw_line(Vector2(58,report_y-22),Vector2(748,report_y-22),EDGE,1)
	for i in q.report.size(): text(58,report_y+i*24,q.report[i],16,MINT if i == 0 else DIM)
	_draw_roster(node)
	if q.status == "active": _button("abandon",32,642,156,"撤离  A")
	if node == "site": _button("finish",32,642,156,"直接返会  F")
	var hint := "节点进度自动保存"
	if node in Rescue.Definition.events: hint += "    ·    ↑ ↓ 选人    ·    ← → 选方法"
	elif node == "reinforce": hint += "    ·    ↑ ↓ 选择同行成员"
	if not q.reports.is_empty(): _button("log",813,642,174,"搜救记录  Tab")
	text(214,670,message if message != "" else hint,16,DIM)
	_button("accept",1010,642,238,action + "    Enter",true)


func _draw_roster(node: String) -> void:
	var ids := _choices()
	var choosing := node in Rescue.Definition.events or node == "reinforce"
	var roster: Array = rescue.state.member_states.keys() if node == "guild" else rescue.q.party
	if node == "reinforce": roster = ids
	text(821,205,"选择同行者" if node == "reinforce" else ("公会成员" if node == "guild" else "搜救小队"),21,GOLD)
	for i in roster.size():
		var id: String = roster[i]
		var m: Dictionary = rescue.state.member_states[id]
		var y := 223 + i*74
		var color := PAPER
		draw_rect(Rect2(810,y,424,58),INK)
		if choosing and id in ids:
			var rect := Rect2(810,y,424,58)
			buttons["member"+str(ids.find(id))] = rect
			if ids[choice] == id or rect.has_point(mouse): draw_rect(rect,EDGE)
			if ids[choice] == id:
				color = GOLD
				draw_rect(Rect2(810,y,4,58),GOLD)
		Art.face(self,id,Rect2(823,y+5,48,48))
		text(882,y+24,"%s   %s    %s" % [Catalog.heroes[id].label,Catalog.heroes[id].role,["","轻伤","重伤 · 转移"][int(m.injury)]],17,color)
		text(1132,y+24,"经验  %d" % m.experience,15,DIM)
		text(882,y+47,"生命 %d/%d     魔力 %d/%d" % [m.hp,CharacterProgression.max_hp(id,m),m.mp,CharacterProgression.max_mp(id,m.level)],15,MINT)
	if node != "guild":
		Art.item(self,"item.root",823,562,28)
		text(857,585,"临时战利品   ·   根茎 ×%d" % rescue.q.loot,16,DIM)
