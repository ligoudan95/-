extends ForestBoard

const PAPER := Color("f7f1db")
const DIM := Color("b4c6c5")
const PANEL := Color("172b34")
const EDGE := Color("385159")
const KEYS := {"accept": KEY_ENTER, "cancel": KEY_ESCAPE, "end": KEY_SPACE,
	"right": KEY_RIGHT, "left": KEY_LEFT, "up": KEY_UP, "down": KEY_DOWN,
	"path": KEY_R, "clear": KEY_BACKSPACE, "log": KEY_TAB, "pause": KEY_P,
	"save": KEY_S, "load": KEY_L, "slot": KEY_C, "abandon": KEY_A, "finish": KEY_F}
const MOVES := {"right": Vector2i.RIGHT, "left": Vector2i.LEFT, "up": Vector2i.UP, "down": Vector2i.DOWN}
var buttons := {}
var slot := 1
var message := ""
var overlay := ""
var delay := 0.0
var log_offset := 0
var mouse := Vector2(-1,-1)


func _ready() -> void:
	font.font_names = PackedStringArray(["Microsoft YaHei", "Noto Sans CJK SC", "SimHei"])
	for key in KEYS:
		var action: String = "battle_" + key
		if InputMap.has_action(action):
			continue
		InputMap.add_action(action)
		var event := InputEventKey.new()
		event.keycode = KEYS[key]
		event.ctrl_pressed = key in ["save", "load"]
		InputMap.action_add_event(action, event)
	get_viewport().size_changed.connect(_layout)
	_layout()
	_reset_cursor()


func _layout() -> void:
	position = (get_viewport_rect().size - size) * 0.5


func _reset_cursor() -> void:
	cursor = b.actor().pos
	pending.clear()
	points.clear()
	manual = false
	delay = 0.75
	queue_redraw()


func _process(delta: float) -> void:
	if not overlay.is_empty() or b.phase != "active" or not b.actor().enemy:
		return
	delay -= delta
	if delay <= 0:
		var result := b.execute(b.approach(), true)
		message = "" if result.ok else result.message
		_reset_cursor()


func _input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed:
		for key in KEYS:
			if event.is_action_pressed("battle_" + key, key in MOVES, true):
				_action(key)
				return
	if event is InputEventMouseMotion or event is InputEventMouseButton:
		mouse = get_global_transform_with_canvas().affine_inverse() * event.position
		var clicked: bool = event is InputEventMouseButton and event.pressed
		if clicked and event.button_index == MOUSE_BUTTON_RIGHT:
			_action("cancel")
			return
		if clicked and event.button_index != MOUSE_BUTTON_LEFT:
			return
		queue_redraw()
		for key in buttons:
			if buttons[key].has_point(mouse):
				if clicked:
					_action(key)
				return
		if not overlay.is_empty() or b.phase != "active" or b.actor().enemy:
			return
		var cell := cell_at(mouse)
		for target in b.living(true):
			if Rect2(center(target.pos) - Vector2(15,45),Vector2(30,45)).has_point(mouse):
				cell = target.pos
		if not b.grid.bounds.has_point(cell):
			return
		if pending.is_empty():
			cursor = cell
		if clicked and cursor == cell and pending.get("action") != "end":
			_action("accept")


func _action(key: String) -> void:
	queue_redraw()
	message = ""
	if not overlay.is_empty():
		if key in ["cancel", "pause", "log"]:
			overlay = ""
		elif key == "accept":
			var choice := overlay
			overlay = ""
			if choice == "load":
				var result := game.load_slot(slot)
				if result.ok:
					_reset_cursor()
					message = "已从备份恢复" if result.recovered else "已读取存档 %d" % slot
				else:
					message = "该槽没有有效存档，当前战局已保留"
			elif choice == "save":
				_save()
			elif choice == "abandon":
				game.abandon()
		elif overlay == "log" and key in ["up","down"]:
			log_offset = clampi(log_offset + (1 if key == "up" else -1), 0, maxi(0,b.history.size()-10))
		return
	if key == "cancel" and (not pending.is_empty() or manual):
		pending.clear()
		points.clear()
		manual = false
		return
	if key in ["log", "pause", "cancel"]:
		overlay = "log" if key == "log" else "pause"
		log_offset = 0
		return
	if key in ["save", "load", "slot"]:
		if not pending.is_empty() or manual or (b.phase == "active" and b.actor().enemy):
			message = "请先结束预览或等待敌方行动完成"
		elif key == "slot":
			slot = slot % 3 + 1
		elif key == "load" or FileAccess.file_exists(game.saves.get_slot_path(slot)):
			overlay = key
		else:
			_save()
		return
	if b.phase != "active":
		if key == "accept":
			if b.phase == "deployment":
				b.start()
			elif b.phase == "defeat":
				game.retry()
			else:
				game.new_game()
			_reset_cursor()
		elif key == "abandon" and b.phase == "defeat":
			overlay = "abandon"
		return
	if b.actor().enemy:
		return
	if not pending.is_empty():
		if key == "accept":
			var result := b.execute(pending)
			if not result.ok:
				message = result.message
			_reset_cursor()
		return
	if key in MOVES:
		var next: Vector2i = cursor + MOVES[key]
		if b.grid.bounds.has_point(next):
			cursor = next
	elif key == "path":
		manual = not manual
		points.clear()
	elif key == "clear":
		points.clear()
	elif key == "end":
		pending = b.preview("end")
	elif key in ["accept", "finish"]:
		var occupied := b.occupied()
		var action := "attack" if occupied.has(cursor) and not manual else "move"
		var waypoints := points.duplicate()
		if manual and not waypoints.is_empty() and (cursor == waypoints.back() or key == "finish"):
			cursor = waypoints.pop_back()
			key = "finish"
		var plan := b.preview(action,cursor,waypoints)
		if not plan.ok:
			message = plan.message
		elif manual and key != "finish" and plan.route.size() < b.actor().stride:
			points.append(cursor)
		else:
			pending = plan


func _save() -> void:
	var result := game.save_slot(slot)
	message = "已保存到槽位 %d" % slot if result.ok else "写入失败，原存档已保留"


func _button(key: String, x: int, y: int, w: int, label: String, primary := false) -> void:
	var rect := Rect2(x,y,w,40)
	buttons[key] = rect
	var color := GOLD if primary else EDGE
	draw_rect(rect,color.lightened(0.15) if rect.has_point(mouse) else color)
	text(x,y+27,label,16,INK if primary else PAPER,w)


func _draw() -> void:
	buttons.clear()
	draw_board()
	draw_rect(Rect2(0,0,1280,76),INK)
	draw_line(Vector2(24,75),Vector2(1256,75),EDGE,1)
	diamond(Vector2(44,38),GOLD,0.52,2)
	diamond(Vector2(44,38),GOLD,0.24)
	text(81,48,"林道初遇",27,PAPER)
	text(230,46,"委托一   /   林间救援",17,DIM)
	text(474,47,"击败全部哥布林    %d / 3" % (3-b.living(true).size()),18,GOLD)
	_button("slot",749,18,100,"槽位 %d   C" % slot)
	_button("save",858,18,124,"保存  Ctrl+S")
	_button("load",991,18,124,"读取  Ctrl+L")
	_button("log",1124,18,131,"战报  Tab")
	_sidebar()
	_footer()
	if not overlay.is_empty():
		_modal()


func _sidebar() -> void:
	draw_rect(Rect2(928,92,328,606),PANEL)
	draw_rect(Rect2(928,92,328,606),EDGE,false,1)
	var titles := {"deployment":"战前部署", "active":"第 %02d 轮" % b.round_number,
		"victory":"战斗胜利", "defeat":"全员倒地", "abandoned":"已放弃战斗"}
	text(950,135,titles[b.phase],25,GOLD)
	text(1128,134,"行动顺序",17,DIM)
	for i in b.order.size():
		var u: Dictionary = b.units[b.order[i]]
		var y := 155 + i*49
		var current: bool = i == b.turn and b.phase in ["deployment","active"]
		var accent := RED if u.enemy else MINT
		if current:
			draw_rect(Rect2(940,y,304,46),Color("30494c"))
			draw_rect(Rect2(940,y,4,46),GOLD)
		text(954,y+29,"敌" if u.enemy else "我",15,accent)
		text(984,y+29,u.label,18,PAPER if u.hp else DIM)
		text(1062,y+28,"敏 %d" % u.agility,15,DIM)
		text(1140,y+23,"%d / %d" % [u.hp,u.max_hp],15,PAPER,88)
		draw_rect(Rect2(1140,y+31,88,5),INK)
		draw_rect(Rect2(1140,y+31,88.0*u.hp/u.max_hp,5),accent)
	draw_line(Vector2(950,463),Vector2(1234,463),EDGE,1)
	text(950,498,"战况记录",18,GOLD)
	if b.history.is_empty():
		text(950,535,"陆砚、闻星、乔芽已就位。",16,PAPER)
		text(950,569,"绕过石墙，从上下两路接敌。",16,DIM)
		text(950,603,"小心投石手，射程 5 格。",16,DIM)
	for i in mini(5,b.history.size()):
		text(950,672-33*i,b.history[-1-i],15,PAPER if i == 0 else DIM)


func _footer() -> void:
	draw_rect(Rect2(24,608,888,90),INK)
	draw_rect(Rect2(24,608,4,90),GOLD)
	var title := "固定部署   ·   3 人出战"
	var hint := "敏捷高者先行动。每回合 3 AP，移动和普攻各消耗 1 AP。"
	match b.phase:
		"deployment":
			_button("accept",714,633,178,"开始战斗   Enter",true)
		"victory", "abandoned":
			title = "林道已清理" if b.phase == "victory" else "已撤出林道"
			hint = "参战队员各获得 %d 经验。" % BattleService.OPENING.experience if b.phase == "victory" else "未获得战斗经验。"
			_button("accept",714,633,178,"新战斗   Enter",true)
		"defeat":
			title = "队伍失去行动能力"
			hint = "重试将恢复到战前部署，保留已完成的教学。"
			_button("abandon",574,633,126,"放弃   A")
			_button("accept",714,633,178,"重试   Enter",true)
		"active":
			var u := b.actor()
			title = "%s  ·  %s     %d AP" % [u.label,u.role,b.ap]
			hint = "方向键移动光标，点击或 Enter 选中空格移动、选中敌人普攻。"
			if u.enemy:
				hint = "敌方行动中…"
			elif not pending.is_empty():
				match pending.action:
					"attack":
						hint = "普攻 %s   ·   1 AP   ·   命中率 %d%%   ·   命中伤害 %d" % [b.units[pending.target].label,pending.chance,pending.damage]
					"move": hint = "移至 (%d, %d)    ·    1 AP" % [cursor.x,cursor.y]
					"end": hint = "结束当前回合？剩余的 %d AP 将清零。" % b.ap
				_button("cancel",574,633,126,"取消  Esc")
				_button("accept",714,633,178,"确认   Enter",true)
			elif manual:
				hint = "逐格选路线点，再次选中末点预览。Backspace 清空，Esc 取消。"
				_button("clear",594,633,106,"清空")
				_button("finish",714,633,178,"预览路线   F",true)
			else:
				var id: String = b.occupied().get(cursor, "")
				if not id.is_empty() and id != u.id:
					var other: Dictionary = b.units[id]
					title += "      /      %s   HP %d/%d   射程 %d" % [other.label,other.hp,other.max_hp,other.reach]
				_button("path",564,633,136,"手动路线   R")
				_button("end",714,633,178,"结束回合  Space")
	text(48,645,title,21,PAPER)
	text(48,679,hint if message.is_empty() else message,15,DIM if message.is_empty() else GOLD)


func _modal() -> void:
	buttons.clear()
	draw_rect(Rect2(0,0,1280,720),Color("081317bc"))
	var titles := {"pause":"战斗暂停", "log":"战报    ↑ ↓ 翻阅", "abandon":"放弃本次战斗？",
		"load":"读取槽位 %d 并替换当前进度？" % slot, "save":"覆盖槽位 %d 的存档？" % slot}
	var y := 104 if overlay == "log" else 251
	draw_rect(Rect2(390,y,500,720-y*2),PANEL)
	draw_rect(Rect2(390,y,500,720-y*2),GOLD,false,1)
	text(420,y+50,titles[overlay],23,GOLD)
	if overlay == "log":
		for i in mini(10,b.history.size()):
			text(420,y+410-i*35,b.history[-1-i-log_offset],17,PAPER)
		if b.history.is_empty():
			text(420,y+114,"尚无行动记录",17,DIM)
	if overlay in ["abandon","load","save"]:
		text(420,y+97,"确认后将无法撤销此操作。",16,DIM)
		_button("cancel",420,648-y,190,"取消   Esc")
	_button("accept",668,648-y,190,"继续   Enter" if overlay in ["pause","log"] else "确认   Enter",true)
