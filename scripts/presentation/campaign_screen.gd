extends "res://scripts/presentation/guild_screen.gd"

const Settings = preload("res://scripts/infrastructure/player_settings.gd")
const Notes = preload("res://scripts/application/field_notes.gd")
const HOME := {"quest":"新游戏    N", "resume":"继续游戏    O", "settings":"设置", "train":"技能演练    T", "single":"林道单场", "quit":"退出游戏"}
const BATTLE_MENU := {"slot":"存档槽位 %d", "save":"保存", "load":"读取", "log":"战报", "settings":"游戏设置"}
const PAUSE := {"back":"继续游戏    P", "save":"保存", "load":"读取", "settings":"设置", "home":"返回标题", "quit":"退出游戏"}
const PAGES := {"new":"选择新战役的手动槽", "load":"读取战役", "save":"保存战役", "settings":"设置", "pause":"暂停", "journal":"旅途记录", "guide":"冒险手册"}
var settings: Settings
var sound := preload("res://scripts/presentation/soundscape.gd").new()
var page := "home"
var focus := 0
var stack := []
var notice := ""
var operation := ""
var summaries := {}
var chapter := ""
var log_tab := 0
var scene_time := 0.0
var display_preview := false
var settings_path := "user://settings.json"
var standalone := false
var occupied_autos := {}
var pending_slot := 0


func _ready() -> void:
	super()
	add_child(sound)
	var args := OS.get_cmdline_user_args()
	var benchmark := args.has("--p8-benchmark") or args.has("--p8-smoke")
	if benchmark:
		save_root = "user://p8_benchmark"
		settings_path = save_root + "/settings.json"
		set_process(false)
		set_process_input(false)
	settings = Settings.new(settings_path)
	get_window().min_size = Vector2i(960,540)
	sound.preview(settings.saved,true)
	if settings.damaged: notice = "设置文件损坏，已恢复默认值并保留原文件。"
	get_tree().auto_accept_quit = false
	_music()
	if benchmark:
		preload("res://scripts/diagnostics/benchmark.gd").run(self,600 if args.has("--p8-benchmark") else 3)


func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_CLOSE_REQUEST and is_node_ready():
		if page == "settings": _back()
		if page == "confirm" and operation == "quit": return
		if rescue or standalone: _confirm_menu("quit")
		else: _quit_game()


func _music() -> void:
	if (rescue and rescue.battle) or standalone:
		sound.score("ritual" if b.encounter.boss_id != "" or b.encounter.device.x >= 0 else "battle")
	elif rescue and stage in ["rescue","away"]: sound.score("trail")
	else: sound.score("guild")


func _open(id: String, index := 0) -> void:
	_reset_skill_hover()
	panning = false
	stack.append([page,focus,operation])
	page = id
	focus = index
	notice = ""
	buttons.clear()
	queue_redraw()


func _back() -> void:
	if page == "settings":
		settings.revert()
		sound.preview(settings.saved,display_preview)
		display_preview = false
	var previous: Array = stack.pop_back() if stack else ["",0,""]
	page = previous[0]
	focus = previous[1]
	operation = previous[2]
	notice = ""
	buttons.clear()
	queue_redraw()


func _resume() -> void:
	page = ""
	stack.clear()
	operation = ""
	buttons.clear()
	notice = ""
	focus = 0
	queue_redraw()


func _home() -> void:
	_resume()
	_reset_guild()
	standalone = false
	rescue = null
	game = BattleSession.new()
	prompt = ""
	overlay = ""
	review = -1
	motion.clear()
	_reset_cursor()
	page = "home"
	_music()


func _confirm_menu(id: String) -> void:
	_open("confirm")
	operation = id


func _unsafe_reason() -> String:
	if not rescue: return "演练与单场请在战斗右上角的「设置」中存读档。"
	if rescue.battle and rescue.battle.needs_explanation(): return "请先阅读当前技能说明。"
	if motion: return "请先继续游戏，等待动画结束或按 Z 跳过。"
	if pending or manual or mode != "" or quote or prompt != "": return "请先完成确认或按 Esc 取消预览。"
	if rescue.battle and b.phase == "active" and b.actor().enemy: return "请先等待敌方行动完成。"
	return ""


func _slots(id: String) -> void:
	if page == "pause":
		notice = _unsafe_reason()
		if notice: return
	summaries.clear()
	occupied_autos.clear()
	var any := false
	# 正数为手动档，负数为同号自动档。旧版共用的自动档仍在 1 号位置。
	for i in ([-1,1,-2,2,-3,3] if id == "load" else [1,2,3]):
		var copy := Rescue.new(save_root)
		if id == "new": occupied_autos[i] = copy.automatic.has_slot_files(i)
		var result := copy.load_auto(-i) if i < 0 else copy.load_slot(i)
		if result.ok:
			any = true
			var place := copy.current_node()
			var label: String = NAMES.get(place,{"border":"边境入口","route":"携匣返程"}.get(place,"公会"))
			if place in Trip.MAPS: label = Trip.MAPS[place].title
			if place == "guild": label = {"day":"公会大厅","witch":"绛叶的小店","recruit":"来访者","ending":"战役终章"}.get(Guild.phase(copy.state),label)
			summaries[i] = "第 %d 日   /   %s%s%s" % [copy.state.calendar_day,label," · 战斗" if copy.battle else ""," · 备份" if result.recovered else ""]
		else: summaries[i] = "空槽" if result.get("error_code") == "save_not_found" else "损坏或版本不兼容"
	_open(id,0 if id == "load" else slot-1)
	if id == "load" and not any: notice = "暂无可读取的进度。按 N 新建战役。"


func _commit_menu(id: String) -> void:
	match id:
		"home": _home()
		"quit": _quit_game()
		"new":
			var candidate := Rescue.new(save_root)
			candidate.active_slot = pending_slot
			candidate.notes.sync(candidate)
			if not candidate.save_slot(pending_slot).ok:
				notice = "无法建立战役，请检查存储空间后重试。"
				return
			slot = pending_slot
			rescue = candidate
			_resume()
			_reset_guild()
			_changed()
		"load":
			var previous := rescue
			_load_rescue(pending_slot)
			if previous == rescue:
				notice = message
				return
			slot = absi(pending_slot)
			_resume()
			_sync()
		"save":
			if not rescue.save_slot(pending_slot).ok:
				notice = "写入失败，原档已保留。"
				return
			slot = pending_slot
			_resume()
			message = "已保存到槽位 %d" % slot
			sound.cue("save")


func _battle_menu_action(key: String) -> void:
	var items := BATTLE_MENU.keys()
	if key in ["up","down"]:
		focus = posmod(focus + (1 if key == "down" else -1),items.size())
		return
	if key in ["battle_menu","pause"]:
		_back()
		return
	if key == "accept": key = items[focus]
	if key not in items: return
	focus = items.find(key)
	if key == "settings":
		_open("settings")
		return
	if key in ["slot","save","load"]:
		if motion or pending or manual or mode != "" or (b.phase == "active" and b.actor().enemy):
			notice = "请先结束预览或等待行动完成"
			return
		if key == "slot":
			super._action(key)
			return
	# 关闭菜单后走原有快捷键路径，保留战役和单场各自的存档与确认逻辑。
	_back()
	_action(key)


func _menu_action(key: String) -> void:
	if key == "cancel" and page == "tutorial" and chapter == "settle": rescue.notes.complete(chapter)
	if key == "cancel" or (page == "pause" and key == "pause"):
		if page != "home": _back()
		return
	if page == "battle_menu":
		_battle_menu_action(key)
		return
	if page == "confirm":
		if key == "accept": _commit_menu(operation)
		return
	if page == "settings":
		_settings_action(key)
		return
	if page in ["guide","tutorial","journal"]:
		_read_action(key)
		return
	if page == "pause" and rescue and key in ["guide","log"]:
		_open_reader(key)
		return
	if page == "load" and key == "quest" and not rescue:
		_back()
		_slots("new")
		return
	var items := HOME.keys() if page == "home" else PAUSE.keys() if page == "pause" else summaries.keys()
	if key in ["up","down"]:
		focus = posmod(focus + (1 if key == "down" else -1),items.size())
		return
	if key.begins_with("file_"):
		focus = int(key.right(1))
		key = "accept"
	if key in items: focus = items.find(key)
	elif key != "accept": return
	if page in ["save","load","new"]:
		var index: int = items[focus]
		pending_slot = index
		if page == "load" and summaries[index] in ["空槽","损坏或版本不兼容"]:
			notice = "该槽无法读取，请选择其他进度。" if rescue else "该槽无法读取，请选择其他进度或按 N 新建。"
		elif (page == "new" and occupied_autos[index]) or (page == "load" and rescue) or (page != "load" and summaries[index] != "空槽"):
			_confirm_menu(page)
		else: _commit_menu(page)
		return
	match items[focus]:
		"quest": _slots("new")
		"resume","load": _slots("load")
		"save": _slots("save")
		"back": _back()
		"settings": _open("settings")
		"home","quit": _confirm_menu(items[focus])
		"single","train":
			var training: bool = items[focus] == "train"
			_resume()
			standalone = true
			if training: _open_training()
			_music()


func _settings_action(key: String) -> void:
	if key == "accept":
		if settings.apply():
			display_preview = false
			_back()
			notice = "设置已保存"
		else:
			sound.preview(settings.saved,display_preview)
			notice = "设置未保存，已恢复上次配置。请检查存储空间。"
		return
	if key in ["up","down"]: focus = posmod(focus+(1 if key=="down" else -1),8)
	if key.begins_with("adjust_"):
		focus = int(key.right(1))
		key = "left" if key.begins_with("adjust_l") else "right"
	if key in ["left","right"]:
		var field: String = Settings.OPTIONS.keys()[focus]
		settings.adjust(field,1 if key == "right" else -1)
		var display := field in ["size","mode"]
		display_preview = display_preview or display
		sound.preview(settings.edit,display)
		sound.cue("nav")
		notice = "全屏使用桌面分辨率。" if settings.edit.mode else ""


func _log_lines() -> Array:
	if log_tab == 0 and rescue.battle: return b.history
	if log_tab == 1: return rescue.notes.lines
	if log_tab == 3: return _clues()
	var reports := []
	for node in rescue.q.route:
		for line in rescue.q.reports.get(node,[]): reports.append(NAMES[node]+"  ·  "+line)
	for entry in g.get("history",[]):
		if entry.get("result",""): reports.append("第 %d 日  ·  %s" % [entry.day,entry.result])
	return reports


func _read_action(key: String) -> void:
	if key in ["accept","guide","log"]:
		if page == "tutorial" and chapter == "settle": rescue.notes.complete(chapter)
		_back()
	elif page == "guide" and key in MOVES:
		focus = posmod(focus+(1 if key in ["down","right"] else -1),rescue.notes.seen.size())
		chapter = rescue.notes.seen[focus]
	elif page == "journal":
		if key in ["left","right"]:
			log_tab = posmod(log_tab+(1 if key=="right" else -1),4)
			if log_tab == 0 and not rescue.battle: log_tab = 1 if key == "right" else 3
			log_offset = 0
		elif key in ["up","down"]:
			log_offset = clampi(log_offset+(1 if key=="up" else -1),0,maxi(0,_log_lines().size()-8))


func story_line(x: int, y: int, line: String, speaker: String, index: int) -> void:
	var id := "%s.%s.%d.%s" % [stage,rescue.current_node(),index,line.sha256_text().left(8)]
	var speed: int = [18,45,0][settings.saved.text]
	var length := line.length()
	if id not in rescue.notes.played and speed:
		length = maxi(0,int(scene_time*speed)-index*20)
	text(x,y,line.left(length),18,PAPER)
	if length >= line.length() and not page and not prompt and not quote and review < 0:
		rescue.notes.dialogue(id,speaker,line.trim_prefix(speaker+" · "))


func _sync() -> void:
	_music()
	if motion and b.phase != "active": return
	if not rescue or page != "" or not quote.is_empty() or prompt: return
	var topic := rescue.notes.sync(rescue)
	if topic:
		chapter = topic
		_open("tutorial")


func _auto_save() -> void:
	scene_time = 0
	motion.clear()
	_sync()
	super()


func _load_rescue(index: int) -> void:
	var previous := rescue
	super(index)
	if previous == rescue: return
	scene_time = 0
	motion.clear()
	_sync()


func _submit() -> void:
	var action: String = quote.action
	var previous := state
	super()
	if state != previous:
		sound.cue(action if action in ["buy","rest","upgrade","depart"] else "potion" if action == "drink" else "accept")
	else: sound.cue("error")


func _idle_enabled() -> bool:
	return super() and settings.saved.animation != 2


func _finish_motion() -> void:
	motion.clear()
	if rescue and rescue.battle and b.phase in ["victory","defeat"]:
		_reset_cursor()
	queue_redraw()


func _process(delta: float) -> void:
	if page or overlay: return
	_tick_feedback(delta)
	if motion:
		motion.t += delta/motion.duration
		if motion.t >= 1 or settings.saved.animation == 2: _finish_motion()
		queue_redraw()
		return
	if rescue and not rescue.battle and scene_time < 8 and not quote and not prompt:
		scene_time += delta
		queue_redraw()
	if not _board_blocked() and b.phase == "active" and b.actor().enemy:
		super(delta)
		_sync()


func _perform(plan: Dictionary, enemy := false) -> Dictionary:
	var u := b.actor()
	var origin: Vector2i = u.pos
	var hp_before: int = u.hp
	var result := super(plan,enemy)
	if not result.ok: return result
	if rescue and not enemy: rescue.notes.action(result.action,rescue.current_node()=="opening")
	var id: String = result.action
	if id in ["special","pin"]: id = "alert"
	sound.cue(b.phase if b.phase != "active" else sound.battle_cue(result))
	if settings.saved.animation == 2: return result
	if b.phase != "active" and not result.get("hits",[]): return result
	if id in ["move","attack","skill","alert","aid","potion","device"]:
		var duration := 0.5 if id == "move" else 0.75
		var struck := []
		for hit in result.get("hits",[]):
			if hit.hit: struck.append(hit.id)
		if struck: struck.append_array(result.get("splash",{}).keys())
		# 反击扣血由敌人专长结算，未列在主动攻击的命中列表中。
		if u.hp < hp_before and u.id not in struck: struck.append(u.id)
		motion = {"actor":u.id,"origin":origin,"cell":plan.cell,"route":plan.get("route",[]),
			"struck":struck,"missed":result.has("hits") and not result.hits.is_empty() and struck.is_empty(),
			"t":0.0,"duration":duration/(settings.saved.animation+1),"kind":id,"reduce":settings.saved.reduce}
	return result


func _battle_modal_open() -> bool:
	return page != "" or super()


func _input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.pressed and event.button_index in [MOUSE_BUTTON_WHEEL_UP,MOUSE_BUTTON_WHEEL_DOWN]:
		if panning: return
		var up: bool = event.button_index == MOUSE_BUTTON_WHEEL_UP
		if page == "journal": _action("up" if up else "down")
		elif not _board_blocked() and not SIDEBAR.has_point(get_global_transform_with_canvas().affine_inverse() * event.position):
			zoom = clampf(zoom+(0.05 if up else -0.05),1.0,1.5)
			queue_redraw()
		return
	super(event)


func _action(key: String) -> void:
	var before := sound.cue_count
	var old_page := page
	var old_tab := tab
	var old_notice := notice
	var old_message := message
	var skipping := not motion.is_empty() and not page
	_dispatch_action(key)
	# 交易、战斗和音量预览已按实际结果发声，同一输入不再补播按键音。
	if before != sound.cue_count or not is_processing_input() and not is_inside_tree(): return
	if skipping and key in ["skip_fx","accept","end"]: return
	if message and message != old_message and not message.begins_with("已"):
		sound.cue("error")
	elif notice and notice != old_notice and not notice.begins_with("设置已保存"):
		sound.cue("error")
	elif key in ["cancel","back"]: sound.cue("cancel")
	elif message.begins_with("已保存") and message != old_message: sound.cue("save")
	elif tab != old_tab or page != old_page or key in ["log","guide","load"]: sound.cue("page")
	elif key in MOVES or key in ["slot","party","next"] or key.begins_with("row_") or key.begins_with("member"):
		sound.cue("nav")
	elif key != "skip_fx": sound.cue("accept")


func _dispatch_action(key: String) -> void:
	queue_redraw()
	if page:
		_menu_action(key)
		return
	if key == "battle_menu":
		if not _battle_modal_open(): _open("battle_menu")
		return
	if key == "retry_auto" and rescue and auto_error:
		var reason := _unsafe_reason()
		if reason: message = reason
		else:
			_write_auto()
			if not auto_error: message = "自动保存已恢复"
		return
	var modal := prompt != "" or not quote.is_empty() or review >= 0 or show_records or overlay != ""
	var nested := modal or manual or mode != "" or not pending.is_empty() or tab != 0 or (rescue and rescue.battle and b.phase == "deployment")
	if key == "pause" or (key == "cancel" and not nested):
		_open("pause")
		return
	if rescue and (key == "guide" or (not modal and key == "log")):
		_open_reader(key)
		return
	if motion and not overlay and not (key == "log" and standalone):
		if key in ["skip_fx","accept","end"]: _finish_motion()
		elif key in ["save","load"]: message = _unsafe_reason()
		return
	if not modal and rescue and key == "next" and not rescue.battle and stage=="day" and tab==8:
		key = "down"
	if not modal and rescue and key in ["party","next"]:
		if rescue.battle and pending.is_empty() and b.phase == "active" and not b.actor().enemy:
			var allies := b.living(false).map(func(u): return u.pos)
			if allies:
				keyboard_cursor = true
				cursor = allies[posmod(allies.find(cursor)+(1 if key=="next" else -1),allies.size())]
			return
		if not rescue.battle and (stage in ["rescue","away"] or (stage=="day" and tab in [1,2,7])):
			key = "down" if key == "next" else "up"
	if rescue and not rescue.battle and not modal and key in ["skip_fx","end"] and stage != "day":
		scene_time = 8
		return
	if not modal and rescue and not rescue.battle and stage == "ending" and key == "accept":
		_home()
		return
	if standalone and key in ["quest","resume"] and not modal and b.phase == "deployment":
		_home()
		_menu_action(key)
		return
	var training := overlay == "training"
	super._action(key)
	if training and key == "cancel" and overlay == "" and b.phase == "deployment": _home()
	_sync()


func _open_reader(key: String) -> void:
	if key == "guide":
		if rescue.notes.seen.is_empty(): rescue.notes.discover("save")
		chapter = rescue.notes.seen.back()
		_open("guide",rescue.notes.seen.size()-1)
	else:
		log_tab = 0 if rescue.battle else 3 if stage in ["away","ending"] else 2
		log_offset = 0
		_open("journal")


func _quit_game() -> void:
	set_process(false)
	set_process_input(false)
	sound.stop_all()
	await get_tree().create_timer(0.15).timeout
	get_tree().quit()
