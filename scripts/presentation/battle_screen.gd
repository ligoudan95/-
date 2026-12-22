extends ForestBoard

const CombatPanel = preload("res://scripts/presentation/combat_panel.gd")
const Glyph = preload("res://scripts/presentation/symbols.gd")
const PAPER := Color("f7f1db")
const DIM := Color("b4c6c5")
const PANEL := Color("172b34")
const EDGE := Color("385159")
const KEYS := {"accept": KEY_ENTER, "cancel": KEY_ESCAPE, "end": KEY_SPACE,
	"right": KEY_RIGHT, "left": KEY_LEFT, "up": KEY_UP, "down": KEY_DOWN,
	"path": KEY_R, "clear": KEY_BACKSPACE, "log": KEY_TAB, "pause": KEY_P,
	"save": KEY_S, "load": KEY_L, "slot": KEY_C, "abandon": KEY_A, "finish": KEY_F,
	"slot_1":KEY_1,"slot_2":KEY_2,"slot_3":KEY_3,"slot_4":KEY_4,"slot_5":KEY_5,
	"aid":KEY_H,"train":KEY_T,"party":KEY_Q,"next":KEY_E,"retry_auto":KEY_F5,"guide":KEY_F1,"skip_fx":KEY_Z,"master":KEY_M,"level":KEY_U,
	"quest":KEY_N,"resume":KEY_O,"cage0":KEY_J,"cage1":KEY_K,"cage2":KEY_I}
const MOVES := {"right": Vector2i.RIGHT, "left": Vector2i.LEFT, "up": Vector2i.UP, "down": Vector2i.DOWN}
const SIDE_LEFT := SIDEBAR.position.x + 16
const SIDE_WIDTH := SIDEBAR.size.x - 32
const ORDER_LIMIT := 7
const SKILL_HOVER_DELAY := 2.0
const WARNING_RECT := Rect2(795,18,313,40)
const WARNING_TEXT := "震荡预警  ·  首领下次行动将攻击叹号格"
var keyboard_cursor := false
var buttons := {}
var slot := 1
var message := ""
var overlay := ""
var delay := 0.0
var log_offset := 0
var skill_hover := ""
var skill_hover_time := 0.0
var mouse := Vector2(-1,-1)
var panning := false
var pan_anchor := Vector2.ZERO
var button_hint_regex := RegEx.new()


func _ready() -> void:
	font.font_names = PackedStringArray(["Microsoft YaHei", "Noto Sans CJK SC", "SimHei"])
	button_hint_regex.compile("(?<![A-Za-z0-9])(?:Ctrl\\+[A-Za-z]|Enter|Esc|Space|Tab|Backspace|F[1-9]|[A-Z])(?=$|\\s|×)")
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
	get_window().mouse_exited.connect(_clear_hover)
	get_window().focus_exited.connect(_clear_hover)
	_layout()
	_reset_cursor()


func _layout() -> void:
	_clear_hover()
	_layout_for_viewport(get_viewport_rect().size)


func _layout_for_viewport(viewport_size: Vector2) -> void:
	var factor := minf(viewport_size.x / LOGICAL_SIZE.x, viewport_size.y / LOGICAL_SIZE.y)
	scale = Vector2.ONE * factor
	position = (viewport_size - LOGICAL_SIZE * factor) * 0.5


func _reset_cursor() -> void:
	_reset_skill_hover()
	keyboard_cursor = false
	cursor = b.actor().pos
	pending.clear()
	points.clear()
	manual = false
	mode = ""
	skill_key = ""
	secondary.clear()
	intent = b.enemy_intent() if b.phase == "active" and b.actor().enemy else {}
	delay = 1.05
	queue_redraw()


func _process(delta: float) -> void:
	_tick_feedback(delta)
	if not overlay.is_empty() or b.phase != "active" or not b.actor().enemy:
		return
	delay -= delta
	if delay <= 0:
		var result := _perform(intent, true)
		message = "" if result.ok else result.message
		_reset_cursor()


func _battle_modal_open() -> bool:
	return not overlay.is_empty()


func _board_blocked() -> bool:
	return _battle_modal_open() or not motion.is_empty()


func _reset_skill_hover() -> void:
	skill_hover = ""
	skill_hover_time = 0.0


func _hovered_command() -> String:
	if panning or _board_blocked() or b.phase != "active" or b.actor().enemy or mode or manual or pending:
		return ""
	for key in ["attack","slot_1","slot_2","slot_3","slot_4"]:
		if buttons.has(key) and buttons[key].has_point(mouse): return key
	return ""


func _tooltip_button() -> String:
	if skill_hover_time < SKILL_HOVER_DELAY: return ""
	return skill_hover if skill_hover == _hovered_command() else ""


func _tick_feedback(delta: float) -> void:
	super(delta)
	var key := _hovered_command()
	if key != skill_hover:
		skill_hover = key
		skill_hover_time = 0.0
	if key: skill_hover_time += delta


func _clear_hover() -> void:
	_reset_skill_hover()
	panning = false
	mouse = Vector2(-1,-1)
	queue_redraw()


func _pan_input(event: InputEventMouse, at: Vector2) -> bool:
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_MIDDLE:
		panning = false
		if event.pressed and BOARD_AREA.has_point(at) and not _battle_modal_open():
			mouse = at
			keyboard_cursor = false
			if event.double_click:
				pan_battle_id = 0
			else:
				panning = true
				pan_anchor = at - board_offset
			queue_redraw()
		return true
	if not panning: return false
	if _battle_modal_open():
		panning = false
	elif event is InputEventMouseMotion:
		pan_battle_id = b.get_instance_id()
		pan_offset = at - pan_anchor
		board_offset = pan_offset
		queue_redraw()
	return true


func _input(event: InputEvent) -> void:
	if (event is InputEventMouseButton or event is InputEventKey) and event.pressed:
		_reset_skill_hover()
	if event is InputEventKey and event.pressed:
		for key in KEYS:
			if event.is_action_pressed("battle_" + key, key in MOVES, true):
				panning = false
				_action(key)
				return
	if event is InputEventMouseMotion or event is InputEventMouseButton:
		var at: Vector2 = get_global_transform_with_canvas().affine_inverse() * event.position
		if _pan_input(event,at): return
		mouse = at
		if skill_hover and _hovered_command() != skill_hover: _reset_skill_hover()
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
		if SIDEBAR.has_point(mouse) or FOOTER.has_point(mouse) or mouse.y < 76:
			return
		if _board_blocked() or b.phase != "active" or b.actor().enemy:
			return
		var cell := _mouse_cell(mouse)
		if not b.grid.bounds.has_point(cell):
			return
		if pending.is_empty():
			keyboard_cursor = false
			cursor = cell
		if clicked and cursor == cell and pending.get("action") != "end":
			_action("accept")


func _mouse_cell(at: Vector2) -> Vector2i:
	var cell := cell_at(at)
	# 路线、援助和技能第二次选格需要直接点地面或队友。
	if mode == "aid" or skill_key == "char.priest.1":
		for u in b.units.values():
			if u.dying > 0 and _dying_rect().has_point(at-center(u.pos)): return u.pos
	if manual or secondary or (mode not in ["","attack"] and not Skills.is_attack_skill(skill_key)):
		return cell
	var front_y := -INF
	for target in b.units.values():
		if target.hp <= 0: continue
		var feet := center(target.pos)
		if feet.y > front_y and _on_piece(target,at-feet):
			front_y = feet.y
			cell = target.pos if target.enemy else cell_at(at)
	return cell


func _action(key: String) -> void:
	queue_redraw()
	message = ""
	if overlay == "training":
		_setup_action("reset" if key == "path" else key)
		return
	if key == "train" and overlay.is_empty() and (b.phase != "active" or b.training):
		_open_training()
		return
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
			log_offset = clampi(log_offset + (1 if key == "up" else -1), 0, maxi(0,b.history.size()-8))
		return
	if key == "cancel" and (not pending.is_empty() or manual or not mode.is_empty()):
		pending.clear()
		secondary.clear()
		skill_key = ""
		points.clear()
		manual = false
		mode = ""
		return
	if key in ["log", "pause", "cancel"]:
		overlay = "log" if key == "log" else "pause"
		log_offset = 0
		return
	if key in ["save", "load", "slot"]:
		if not pending.is_empty() or manual or not mode.is_empty() or (b.phase == "active" and b.actor().enemy):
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
			var result := _perform(pending)
			if not result.ok:
				message = result.message
			_reset_cursor()
		return
	if key in MOVES:
		var next: Vector2i = cursor + MOVES[key]
		if b.grid.bounds.has_point(next):
			keyboard_cursor = true
			cursor = next
	elif key.begins_with("slot_") or key in ["aid","attack"]:
		var u := b.actor()
		if key == "attack":
			if u.attacked:
				message = "本回合已攻击"
				return
			mode = "attack"
			skill_key = ""
		elif key == "aid":
			if b.ap < 2:
				message = "急救需要 2 AP"
				return
			skill_key = ""
			mode = "aid"
		else:
			var index := int(key.right(1))-1
			if index >= u.equipped.size(): return
			var chosen: String = u.equipped[index]
			message = Skills.skill_error(b,u,chosen)
			if not message.is_empty(): return
			skill_key = chosen
			mode = "skill"
		secondary.clear()
		manual = false
		points.clear()
		cursor = u.pos
		var suggestions := []
		for target in b.units.values(): suggestions.append(target.pos)
		if mode == "skill" and skill_key in ["char.rogue.2","char.ranger.4","char.mage.5","char.priest.4"]:
			for pos in b.grid.paths(u.pos,{},6): suggestions.append(pos)
		message = "没有合法目标，请先移动或按 Esc 取消"
		for pos in suggestions:
			if b.preview(mode,pos,[],skill_key).ok:
				cursor = pos
				message = ""
				break
	elif key == "path":
		if b.actor().moved:
			message = "本回合已移动"
			return
		secondary.clear()
		skill_key = ""
		mode = ""
		manual = not manual
		points.clear()
	elif key == "clear":
		points.clear()
	elif key == "end":
		pending = b.preview("end")
	elif key in ["accept", "finish"]:
		var occupied := b.occupied()
		var action := "attack" if occupied.has(cursor) and not manual else "move"
		if not mode.is_empty():
			action = mode
		var waypoints := points.duplicate()
		if manual and not waypoints.is_empty() and (cursor == waypoints.back() or key == "finish"):
			cursor = waypoints.pop_back()
			key = "finish"
		var plan := b.preview(action,cursor,waypoints,skill_key) if secondary.is_empty() else b.preview("skill",secondary.cell,[cursor],skill_key)
		if not plan.ok:
			message = plan.message
		elif secondary.is_empty() and (plan.has("exit_path") or plan.has("recipient")):
			secondary = plan
			cursor = b.actor().pos
		elif manual and key != "finish" and plan.route.size() < BattleService.budget(b.actor()):
			points.append(cursor)
		else:
			secondary = {}
			pending = plan


func _perform(plan: Dictionary, enemy := false) -> Dictionary:
	return b.execute(plan,enemy)


func _save() -> void:
	var result := game.save_slot(slot)
	message = "已保存到槽位 %d" % slot if result.ok else "写入失败，原存档已保留"


func _clean_button_label(key: String, label: String) -> String:
	if key.begins_with("slot_"):
		var slot_number := key.trim_prefix("slot_")
		if label.begins_with(slot_number + "  "):
			label = label.trim_prefix(slot_number).strip_edges()
	return button_hint_regex.sub(label, "", true).replace("  ", " ").strip_edges()


func _button(key: String, x: int, y: int, w: int, label: String, primary := false) -> void:
	label = _clean_button_label(key,label)
	var rect := Rect2(x,y,w,40)
	buttons[key] = rect
	var color := GOLD if primary else Color("254455")
	var hover := rect.has_point(mouse)
	CombatPanel._gradient(self,rect,(color.lightened(0.24) if hover else color.lightened(0.08)),color.darkened(0.09))
	draw_rect(rect,GOLD if primary or hover else Color("637c84"),false,1.2)
	if primary: draw_rect(rect.grow(-3),Color("91532465"),false,1)
	text(x,y+27,label,18 if w>=140 else 16,INK if primary else PAPER,w)


# 行动顺序会随回合滚动，命中检测与绘制共用同一组行。
func _order_index() -> int:
	return b.order.find(motion.actor) if motion and motion.actor in b.order else b.turn


func _order_rows() -> Dictionary:
	var rows := {}
	var first := clampi(_order_index()-2,0,maxi(0,b.order.size()-ORDER_LIMIT))
	for i in range(first,mini(first+ORDER_LIMIT,b.order.size())):
		rows[b.order[i]] = Rect2(SIDEBAR.position.x+8,150+(i-first)*43,SIDEBAR.size.x-16,41)
	return rows


func _hovered_unit(rows: Dictionary) -> String:
	if not SIDEBAR.has_point(mouse) or _battle_modal_open(): return ""
	for id in rows:
		var u: Dictionary = b.units[id]
		if rows[id].has_point(mouse) and (u.hp > 0 or u.dying > 0): return id
	return ""


func _settings_button(opened := false) -> void:
	_button("battle_menu",1124,18,131,"设置",opened)
	Glyph.draw(self,"settings",Vector2(1137,26),INK if opened else GOLD)


func _draw() -> void:
	buttons.clear()
	var rows := _order_rows()
	var hovered := _hovered_unit(rows)
	draw_board(hovered,keyboard_cursor)
	draw_rect(Rect2(0,0,1280,76),INK)
	draw_line(Vector2(24,75),Vector2(1256,75),EDGE,1)
	draw_texture_rect(Art.BADGE,Rect2(19,11,53,53),false)
	var heading := "技能演练" if b.training else "林道初遇"
	if rescue: heading = {"opening":"林道初遇","shelter":"石棚救援","ritual":"仪式遗址"}.get(rescue.q.node,b.encounter.title)
	text(81,48,heading,27,PAPER)
	if b.training:
		_button("train",222,18,212,"重新整备   T")
	else:
		text(230,46,"委托一   /   林间救援" if b.encounter.starts.is_empty() else ("委托二" if rescue.state.guild.next == Rescue.Trip.RELIC else "委托三"),17,DIM)
	if not b.encounter.starts.is_empty():
		var goal := "击败全部敌人   ·   剩余 %d" % b.living(true).size()
		if not b.encounter.exits.is_empty(): goal = "抵达金色区域按 F 离场    ·    已撤离 %d" % rescue.battle.escaped.size()
		elif b.encounter.device.x >= 0:
			goal = "阶段 %d / 3   ·   击败吞噬者" % rescue.battle.wave
			if rescue.battle.wave < 3 and b.living(true).is_empty(): goal = "清场完成  ·  下一轮进入下一阶段"
			if b.units.has(b.Enemies.BOSS):
				var boss: Dictionary = b.units[b.Enemies.BOSS]
				if b.campaign.guild.survey == "complete":
					goal += "   召唤剩 %d 轮" % maxi(1,(2 if b.summons and boss.hp < 65 else 3)-b.summon_clock)
				if boss.get("bound",false): goal += "   束缚至 %d 轮末" % rescue.battle.bound_until
		elif b.encounter.target_id != "": goal = "优先击败弩猎精英"
		text(328,47,goal,16,GOLD)
	elif rescue and rescue.q.node == "ritual":
		text(460,47,"击败首领  ·  " + ("人质安全" if rescue.battle.freed else "可提前救人"),17,GOLD)
	elif rescue and rescue.q.node == "shelter":
		var lesson := rescue.battle.lesson()
		text(460,47,"清除剩余敌人" if lesson == "" else "教学  ·  使用" + Catalog.skills[lesson].label + "  [1]",17,GOLD)
	else:
		text(474,47,"击败吞噬者  ·  召唤 %d/%d" % [b.summon_clock,2 if b.summons and b.units["enemy.ruin_devourer"].hp < 65 else 3] if b.units.has("enemy.ruin_devourer") else "击败全部敌人    %d / 3" % (3-b.living(true).size()),18,GOLD)
	if b.warning.x >= 0:
		draw_rect(WARNING_RECT,Color("612f32"))
		text(WARNING_RECT.position.x,44,WARNING_TEXT,16,GOLD,WARNING_RECT.size.x)
	_settings_button()
	_sidebar(rows,hovered)
	_footer()
	if overlay == "training":
		_training_room()
	elif not overlay.is_empty():
		_modal()


func _sidebar(rows: Dictionary, hovered: String) -> void:
	Art.panel(self,SIDEBAR)
	var titles := {"deployment":"战前部署", "active":"第 %02d 轮" % b.round_number,
		"victory":"战斗胜利", "defeat":"全员倒地", "abandoned":"已放弃战斗"}
	text(SIDE_LEFT,134,titles[b.phase],22,GOLD)
	var heading := "行动顺序" if b.order.size()<=ORDER_LIMIT else "顺序 %d/%d" % [_order_index()+1,b.order.size()]
	draw_string(font,Vector2(SIDE_LEFT,133),heading,HORIZONTAL_ALIGNMENT_RIGHT,SIDE_WIDTH,16,DIM)
	for id in rows:
		var u: Dictionary = b.units[id]
		var row_rect: Rect2 = rows[id]
		var y := row_rect.position.y
		var current: bool = _acting(u) or (b.phase == "deployment" and id == b.actor().id)
		var accent := RED if u.enemy else MINT
		if hovered == id:
			draw_rect(row_rect,Color("405455"))
			draw_rect(row_rect,GOLD,false,1.5)
		elif current:
			draw_rect(row_rect,Color("30494c"))
		if current: draw_rect(Rect2(row_rect.position,Vector2(4,row_rect.size.y)),GOLD)
		Art.face(self,u.template,Rect2(SIDE_LEFT,y+3,35,35))
		text(SIDE_LEFT+41,y+27,u.label,17,accent if u.hp else DIM)
		var status := "敏 %d" % u.agility
		if rescue and u.id in rescue.battle.escaped: status = "已撤离"
		elif u.retired: status = "已转移"
		elif u.dying > 0: status = "濒死%d" % u.dying
		elif u.weak > 0: status = "虚弱%d" % u.weak
		elif u.slow: status = "牵制"
		elif u.fatigue > 0: status = "疲劳" if u.fatigue == 1 else "将疲劳"
		elif Skills.shield(u): status = "盾 %d" % Skills.shield(u)
		elif not u.effects.is_empty():
			var tag: String = u.effects.keys()[0]
			status = Catalog.skills[tag].label if Catalog.skills.has(tag) else {"weaken":"削弱","screech":"尖啸","pierced":"穿甲"}.get(tag,"状态")
		var color := DIM if status.begins_with("敏") else GOLD
		draw_string(font,Vector2(SIDE_LEFT-4,y+26),status,HORIZONTAL_ALIGNMENT_RIGHT,SIDE_WIDTH,15,color)
	draw_line(Vector2(SIDE_LEFT,463),Vector2(SIDE_LEFT+SIDE_WIDTH,463),EDGE,1)
	if pending.get("action")=="skill":
		_preview_targets()
		return
	text(SIDE_LEFT,498,"战况记录",18,GOLD)
	if not b.encounter.exits.is_empty():
		var line_y := 528
		for ally in b.units.values():
			if ally.enemy: continue
			var condition := "行动中"
			if ally.id in rescue.battle.escaped: condition = "已自行撤离"
			elif ally.retired: condition = "已转移，保留重伤"
			elif ally.dying: condition = "倒地 · 请先急救"
			text(SIDE_LEFT,line_y,ally.label+"  "+condition,15,DIM)
			line_y += 28
		if not b.history.is_empty(): _history_line(672,b.history.back(),PAPER)
		return
	if b.history.is_empty() and not b.encounter.starts.is_empty():
		text(SIDE_LEFT,535,"战中药剂 · J 生命 / K 魔力",16,PAPER)
		text(SIDE_LEFT,569,"自己或相邻队友，耗 1 AP。",16,DIM)
	elif b.history.is_empty() and rescue and rescue.q.node == "ritual":
		text(SIDE_LEFT,535,"在囚笼四邻格花 2 AP 救人。",16,PAPER)
		text(SIDE_LEFT,569,"成功后首领下回合少 1 AP。",16,DIM)
		text(SIDE_LEFT,603,"击败首领也能救出人质。",16,DIM)
	elif b.history.is_empty() and rescue and rescue.q.node == "shelter":
		text(SIDE_LEFT,535,"依次用背刺、重斩、奥术弹。",16,PAPER)
		text(SIDE_LEFT,569,"按 H 急救相邻倒地队友。",16,DIM)
	elif b.history.is_empty() and not b.training:
		text(SIDE_LEFT,535,"陆砚、闻星、乔芽已就位。",16,PAPER)
		text(SIDE_LEFT,569,"绕过石墙，从上下两路接敌。",16,DIM)
		text(SIDE_LEFT,603,"小心投石手，射程 5 格。",16,DIM)
	for i in mini(5,b.history.size()):
		_history_line(672-33*i,b.history[-1-i],PAPER if i == 0 else DIM)


func _history_line(y: float, line: String, color: Color) -> void:
	if font.get_string_size(line,HORIZONTAL_ALIGNMENT_LEFT,-1,15).x > SIDE_WIDTH:
		var low := 0
		var high := line.length()
		while low+1 < high:
			var mid := (low+high) >> 1
			if font.get_string_size(line.left(mid)+"…",HORIZONTAL_ALIGNMENT_LEFT,-1,15).x <= SIDE_WIDTH:
				low = mid
			else: high = mid
		line = line.left(low)+"…"
	text(SIDE_LEFT,y,line,15,color)


func _footer() -> void:
	Art.panel(self,FOOTER)
	draw_rect(Rect2(FOOTER.position,Vector2(4,FOOTER.size.y)),GOLD)
	var title := "固定部署   ·   3 人出战"
	var hint := ""
	match b.phase:
		"deployment":
			if rescue:
				title = "战前部署   ·   %d 人出战" % b.living(false).size()
				hint = "生命与魔力跨战斗保留。战败可重试本场。"
				_button("cancel",520,633,180,"返回地图   Esc")
				_button("accept",714,633,178,"开始战斗   Enter",true)
			else:
				hint = "按 N 开始搜救，O 继续自动档。"
				_button("quest",336,633,145,"新委托  N",true)
				_button("resume",488,633,128,"继续  O")
				_button("train",623,633,122,"演练  T")
				_button("accept",752,633,147,"单场  Enter")
		"victory", "abandoned":
			title = "林道已清理" if b.phase == "victory" else "已撤出林道"
			hint = "参战队员各获得 %d 经验。" % BattleService.OPENING.experience if b.phase == "victory" else "未获得战斗经验。"
			if b.training:
				title = "演练完成" if b.phase == "victory" else "演练结束"
				hint = "可重新整备队伍，演练不发放战役经验。"
			_button("accept",714,633,178,"回到部署   Enter",true)
		"defeat":
			title = "队伍失去行动能力"
			hint = "重试将恢复到战前部署，保留已完成的教学。"
			_button("abandon",574,633,126,"放弃   A")
			_button("accept",714,633,178,"重试   Enter",true)
		"active":
			var u := b.actor()
			if u.enemy:
				title = "%s  ·  %s     %d AP" % [u.label,u.role,b.ap]
				if u.max_mp > 0: title += "    魔力 %d/%d" % [u.mp,u.max_mp]
				if u.weak > 0: title += "   虚弱"
				if u.slow: title += "   牵制"
				if u.fatigue == 1: title += "   疲劳"
				match intent.action:
					"move": hint = "敌方意图   ·   移至 (%d, %d)" % [intent.cell.x, intent.cell.y]
					"end": hint = "敌方意图   ·   等待"
					"special":
						var targets := PackedStringArray()
						for hit in intent.get("hits",[]): targets.append(b.units[hit.id].label)
						hint = "危险  ·  %s  ·  叹号格  ·  %s  ·  2 AP" % [intent.label,"、".join(targets)]
					_: hint = "敌方意图   ·   %s %s   ·   命中率 %d%%   ·   伤害 %d" % [intent.get("label", "普攻"), b.units[intent.target].label, intent.chance, intent.damage]
			elif not pending.is_empty():
				match pending.action:
					"potion": hint = "%s 恢复 %d · 消耗 1 瓶和 1 AP · 余 %d 瓶 / %d AP" % [b.units[pending.target].label,pending.gain,pending.remaining,b.ap-1]
					"device": hint = "仅限一次 · 消耗密封匣和 1 AP，束缚并削弱至下轮末"
					"exit": hint = "确认自行撤离？离场后无法回到本场战斗。"
					"cage":
						var check: Dictionary = pending.check
						hint = "%s · %s %+d / DC %d  ·  2 AP，自然 1 受 4 伤害" % [check.label,check.attribute,check.bonus,check.dc]
					"aid":
						hint = "急救 %s   ·   2 AP   ·   恢复 %d 生命，虚弱 2 回合" % [b.units[pending.target].label,pending.heal]
						if pending.get("instinct",false): hint += "   急救本能 · 自身 +%d" % pending.heals[u.id]
					"skill":
						title = "%s    %d AP" % [pending.label,pending.cost]
						if pending.mp > 0: title += "    魔力 −%d" % pending.mp
						hint = Skills.TIPS[pending.skill]
						if pending.get("kill_required",false): hint = "退出路径经过敌人，需击败目标"
						if pending.has("recipient"): hint = "消耗印记后治疗 " + b.units[pending.recipient].label
					"attack": hint = "普攻 %s   ·   1 AP   ·   命中 %d%%   ·   伤害 %d" % [b.units[pending.target].label,pending.chance,pending.damage]
					"move": hint = "移至 (%d, %d)    ·    1 AP" % [cursor.x,cursor.y]
					"end": hint = "结束当前回合？剩余的 %d AP 将清零。" % b.ap
				if pending.action != "skill":
					title = {"move":"移动","attack":"普攻","end":"结束行动","aid":"急救","exit":"撤离","potion":"使用药剂","cage":"救人","device":"启动装置"}.get(pending.action,"确认行动")
			elif not mode.is_empty():
				if mode == "attack":
					title = "普攻    1 AP    射程 %d" % u.reach
					hint = "选择射程内的敌人"
				elif mode == "aid":
					title = "急救    2 AP"
					hint = "请选择相邻的倒地队友"
				elif mode == "potion":
					title = BattleService.Supplies.DATA.products[skill_key].label
					hint = "选择自己或相邻队员"
				elif mode == "skill":
					var skill: Dictionary = Catalog.skills[skill_key]
					title = "%s    %d AP    魔力 %d    射程 %d" % [skill.label,Skills.ap_cost(skill_key,int(u.effects.has("screech"))),skill.mp,skill.reach]
					hint = Skills.TIPS[skill_key] + "   ·   选高亮格"
					if not secondary.is_empty(): hint = "选择治疗对象，默认自己" if secondary.has("recipient") else "选择退出格，选自己可原地结束"
			elif manual:
				title = "规划路线"
				hint = "逐格选择路线点，再次选中末点预览。"
			else:
				var id: String = b.occupied().get(cursor, "")
				if not id.is_empty() and id != u.id:
					var other: Dictionary = b.units[id]
					hint = "%s   HP %d/%d   射程 %d" % [other.label,other.hp,other.max_hp,other.reach]
					if other.dying: hint += "   濒死 %d" % other.dying
					if other.enemy: hint += "\n" + Catalog.enemies[other.template].special.left(18)
			if not u.enemy:
				CombatPanel.draw(self,u,title,hint)
				return
	var tip := hint if message.is_empty() else message
	text(44,660 if tip.is_empty() else 643,title,16 if title.length() > 17 else 19,PAPER)
	if tip.is_empty(): return
	var tip_size := 17 if tip.length()<31 else 15
	var right := FOOTER.end.x
	for rect in buttons.values():
		if rect.position.y <= 679 and rect.end.y >= 662:
			right = minf(right,rect.position.x)
	var color := DIM if message.is_empty() else GOLD
	draw_string(font,Vector2(48,679),tip,HORIZONTAL_ALIGNMENT_LEFT,right-48-12,tip_size,color)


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
		for i in mini(8,b.history.size()):
			text(420,y+410-i*35,b.history[-1-i-log_offset],14,PAPER)
		if b.history.is_empty() and not b.training:
			text(420,y+114,"尚无行动记录",17,DIM)
	if overlay in ["abandon","load","save"]:
		text(420,y+97,"确认后将无法撤销此操作。",16,DIM)
		_button("cancel",420,648-y,190,"取消   Esc")
	_button("accept",668,648-y,190,"继续   Enter" if overlay in ["pause","log"] else "确认   Enter",true)


func _preview_targets() -> void:
	text(SIDE_LEFT,495,"效果预览",17,GOLD)
	var y := 528
	if pending.hits:
		_hit_row(y,"目标","命中","伤害","扣血",DIM)
		y += 26
	for hit in pending.hits:
		var t: Dictionary = b.units[hit.id]
		var name: String = t.label if t.enemy else "误伤 " + t.label
		_hit_row(y,name,"%d%%" % hit.chance,str(hit.damage),str(hit.loss),PAPER if t.enemy else RED)
		y += 26
	for id in pending.get("splash",{}):
		text(SIDE_LEFT,y,"击杀爆炸  %s%s −%d" % ["" if b.units[id].enemy else "误伤 ",b.units[id].label,pending.splash[id]],15,RED)
		y += 26
	for id in pending.heals:
		text(SIDE_LEFT,y,"%s   +%d HP" % [b.units[id].label,pending.heals[id]],16,MINT)
		y += 26
	if pending.get("backstab",false): text(SIDE_LEFT,y,"背向加伤 +4 已计入",15,GOLD)
	if pending.has("shield"): text(SIDE_LEFT,y,"%s   护盾 +%d" % [b.units[pending.target].label,pending.shield_gain],16,MINT)
	elif pending.skill in Skills.MARKS: text(SIDE_LEFT,y,"标记  " + b.units[pending.target].label,16,MINT)
	elif pending.has("route"): text(SIDE_LEFT,y,"位移 %d 格，近战增伤 +4" % pending.route.size(),16,MINT)


func _hit_row(y: int, target: String, chance: String, damage: String, loss: String, color: Color) -> void:
	text(SIDE_LEFT,y,target,15,color)
	text(SIDE_LEFT+80,y,chance,15,color,44)
	text(SIDE_LEFT+124,y,damage,15,color,42)
	text(SIDE_LEFT+166,y,loss,15,color,42)


# Training setup is a modal draft. Editing it never modifies a live battle.
var draft: BattleSession.Party
var selected := 0
var promotion := {}
const HEROES := CombatPanel.HEROES
const Catalog := CharacterProgression.CATALOG
const Skills := BattleService.Skills


func _open_training() -> void:
	draft = BattleSession.Party.new(game.party.state.campaign_id if game.party else "")
	if game.party: draft.restore(game.party.config())
	selected = 0
	promotion = {}
	overlay = "training"


func _setup_action(key: String) -> void:
	var id: String = HEROES[selected]
	var m: Dictionary = draft.state.member_states[id]
	if not promotion.is_empty():
		if key == "accept": draft.level_up(promotion)
		if key in ["accept","cancel"]: promotion = {}
		return
	if key.begins_with("hero"):
		selected = int(key.right(1))
	elif key in ["up","down"]:
		selected = posmod(selected + (1 if key == "down" else -1),5)
	elif key == "cancel":
		overlay = ""
	elif key == "party":
		if id in draft.team: draft.team.erase(id)
		elif draft.team.size() == 4: message = "队伍已满，请先让一名已出战队员离队"
		else: draft.team.append(id)
	elif key in ["right","left"]:
		draft.group = posmod(draft.group + (1 if key == "right" else -1),draft.GROUPS.size())
	elif key in ["master","reset"]:
		draft.reset(id,key == "master")
	elif key == "level":
		promotion = CharacterProgression.preview(draft.state,id)
		if promotion.is_empty(): message = "已达 Demo 等级上限"
	elif key.begins_with("slot_"):
		var node := int(key.right(1))
		var skill := id + "." + str(node)
		if not skill in m.learned:
			if not CharacterProgression.learn(m,id,node): message = "请检查等级、技能点和前置技能"
			else: message = "已学习，再点一次可装配"
		else:
			var slots: Array = m.equipped.duplicate()
			if skill in slots: slots.erase(skill)
			else: slots.append(skill)
			if not CharacterProgression.equip(m,slots): message = "已有四个技能，请先卸下一个"
	elif key == "accept":
		if draft.team.is_empty():
			message = "至少选择一名队员"
			return
		game.train(draft)
		overlay = ""
		_reset_cursor()


func _training_room() -> void:
	buttons.clear()
	draw_rect(Rect2(-1000,-1000,3500,2800),Color("08151bea"))
	draw_rect(Rect2(50,32,1180,656),PANEL)
	draw_rect(Rect2(50,32,1180,656),EDGE,false,2)
	text(86,87,"技能演练",30,GOLD)
	text(245,84,"独立练习  /  五级试用或从一级培养  /  不发战役奖励",17,DIM)
	_button("cancel",1054,55,140,"返回   Esc")
	draw_line(Vector2(86,115),Vector2(1194,115),EDGE,2)
	text(86,150,"出战队伍   %d / 4" % draft.team.size(),19,MINT)
	text(296,150,"↑ ↓",17,DIM)
	for i in HEROES.size():
		var id: String = HEROES[i]
		var hero: Dictionary = Catalog.heroes[id]
		var y := 168 + i * 54
		_button("hero"+str(i),86,y,255,"%s  %s     Lv.%d    %s" % [hero.label,hero.role,draft.state.member_states[id].level,"出战" if id in draft.team else "候补"],i == selected)
	var id: String = HEROES[selected]
	var hero: Dictionary = Catalog.heroes[id]
	var m: Dictionary = draft.state.member_states[id]
	_button("party",86,448,255,"移出队伍   Q" if id in draft.team else "加入队伍   Q")
	text(86,533,"对手   ·   " + draft.NAMES[draft.group],19,GOLD)
	var names := PackedStringArray()
	for foe in draft.GROUPS[draft.group]: names.append(Catalog.enemies["enemy."+foe].label.replace("哥布林",""))
	text(86,565," / ".join(names),15,DIM)
	_button("left",86,592,120,"← 上一组")
	_button("right",221,592,120,"下一组 →")
	draw_line(Vector2(372,140),Vector2(372,650),EDGE,1)
	text(408,155,"%s   /   %s    Lv.%d" % [hero.label,hero.role,m.level],23,PAPER)
	text(705,154,"生命 %d    魔力 %d    技能点 %d    装配 %d / 4" % [m.hp,m.mp,m.points,m.equipped.size()],17,MINT)
	text(408,191,"力 %d     感 %d     敏 %d     智 %d     志 %d     体 %d" % m.attrs,16,DIM)
	text(844,191,"经验 %d    %s" % [m.experience, "已达 Demo 等级上限" if m.level==5 else "升级需 %d" % CharacterProgression.XP[m.level-1]],16,DIM)
	for i in 5:
		var k := id + "." + str(i+1)
		var skill: Dictionary = Catalog.skills[k]
		var y := 211 + i * 63
		var n: int = m.equipped.find(k)
		draw_rect(Rect2(405,y,789,57),INK)
		CombatPanel.icon(self,k,Vector2(429,y+28),32,MINT)
		text(454,y+24,"%d  %s" % [i+1,skill.label],17,PAPER)
		var req := "初始" if i == 0 else "Lv.%d  前置 %d" % [skill.level,skill.requires]
		text(454,y+46,req,13,DIM)
		text(582,y+23,"%d AP    魔力 %d    射程 %d    %s%s" % [Skills.ap_cost(k),skill.mp,skill.reach,"基础 %d" % skill.base if skill.base else "辅助","   每场一次" if skill.once else ""],15,MINT)
		text(582,y+46,Skills.TIPS[k],15,DIM)
		var label := "卸下 · 槽 %d" % (n+1) if n>=0 else ("装配" if k in m.learned else "学习 · 1 点")
		_button("slot_"+str(i+1),1050,y+8,132,label,n>=0)
	_button("reset",406,542,175,"重置到一级   R")
	_button("level",593,542,175,"升级预览   U")
	_button("master",780,542,175,"满级试用   M")
	_button("accept",984,594,210,"开始演练   Enter",true)
	text(406,621,message if message else "1–5 学习或装卸技能。每回合每项技能可施放一次。",16,GOLD if message else DIM)
	if not promotion.is_empty():
		buttons.clear()
		draw_rect(Rect2(0,0,1280,720),Color("08151bdd"))
		draw_rect(Rect2(350,135,580,450),PANEL)
		text(390,191,"%s   Lv.%d → %d     生命 %d → %d" % [hero.label,m.level,promotion.after.level,m.hp,promotion.after.hp],22,GOLD)
		for i in 6:
			text(395,238+i*36,"%s      成长概率 %3d%%        %2d  →  %2d" % [["力量","感知","敏捷","智力","意志","体质"][i],promotion.rates[i],m.attrs[i],promotion.after.attrs[i]],18,PAPER)
		var available := PackedStringArray()
		for n in range(2,6):
			var k := id + "." + str(n)
			var node: Dictionary = Catalog.skills[k]
			if k not in m.learned and node.level <= promotion.after.level and id+"."+str(node.requires) in m.learned:
				available.append(node.label)
		text(395,462,"消耗 %d 经验，获得 1 技能点" % CharacterProgression.XP[m.level-1],16,MINT)
		text(395,487,"可学   " + "、".join(available),15,PAPER)
		_button("cancel",395,503,190,"取消  Esc")
		_button("accept",679,503,190,"升级   Enter",true)
