extends SceneTree

const Route = preload("res://tests/rescue_route.gd")
var screen
var elapsed := 0
var keyboard := OS.get_cmdline_user_args().has("--keyboard")


func _initialize() -> void:
	call_deferred("_play")


func _process(_delta: float) -> bool:
	elapsed += 1
	if elapsed > 1500: quit(1)
	return false


func _key(code: int, ctrl := false) -> void:
	var event := InputEventKey.new()
	event.keycode = code
	event.pressed = true
	event.ctrl_pressed = ctrl
	screen._input(event)


func _click(pos: Vector2) -> void:
	var event := InputEventMouseButton.new()
	event.position = screen.get_global_transform_with_canvas() * pos
	event.button_index = MOUSE_BUTTON_LEFT
	event.pressed = true
	screen._input(event)


func _frame(label: String) -> void:
	if screen.rescue and not screen.rescue.battle and not screen.page: screen._process(8)
	await process_frame
	if DisplayServer.get_name() == "headless":
		screen.queue_redraw()
		await process_frame
		return
	await RenderingServer.frame_post_draw
	if OS.get_cmdline_user_args().has("--capture"):
		root.get_texture().get_image().save_png("user://p4_" + label + ".png")


func _click_button(id: String) -> bool:
	# 关闭弹窗后，上一帧的按钮区域已失效。等目标布局提交再发鼠标事件。
	for i in 8:
		if screen.buttons.has(id):
			_click(screen.buttons[id].get_center())
			return true
		await _frame("wait_"+id)
	push_error("未找到按钮 %s，当前页面 %s" % [id,screen.page])
	return false


func _dismiss() -> void:
	if screen.page == "tutorial": _key(KEY_ENTER)
	if screen.motion: _key(KEY_ENTER)


func _target(cell: Vector2i) -> void:
	if not keyboard:
		# 放大时，先用滚轮拉远直到目标格在可操作区域内。
		while screen.zoom > 1.0 and not screen.SAFE_FEET.has_point(screen.center(cell)):
			var wheel := InputEventMouseButton.new()
			wheel.position = screen.get_global_transform_with_canvas() * screen.PIVOT
			wheel.button_index = MOUSE_BUTTON_WHEEL_DOWN
			wheel.pressed = true
			var previous: float = screen.zoom
			screen._input(wheel)
			if screen.zoom >= previous: break
		# 密集站位下脚点可能被另一名敌人的脸盖住，点击目标可见的上半身。
		var id: String = screen.b.occupied().get(cell,"")
		var at: Vector2 = screen.center(cell)
		if id and screen.b.units[id].enemy: at.y -= 32
		_click(at)
		return
	var d: Vector2i = cell-screen.cursor
	for i in absi(d.x): _key(KEY_RIGHT if d.x>0 else KEY_LEFT)
	for i in absi(d.y): _key(KEY_DOWN if d.y>0 else KEY_UP)
	_key(KEY_ENTER)


func _combat() -> bool:
	_key(KEY_ENTER)
	_key(KEY_ENTER)
	var node: String = screen.rescue.current_node()
	await _frame(node + "_battle")
	_dismiss()
	if node == "opening":
		_key(KEY_L,true)
		await _frame("load_prompt")
		if keyboard: _key(KEY_RIGHT)
		else: _click(screen.center(Vector2i(5,5)))
		if screen.prompt != "load": return false
		_key(KEY_ESCAPE)
		_key(KEY_C)
		_key(KEY_S,true)
		_key(KEY_L,true)
		_key(KEY_ENTER)
		if not screen.message.contains("读取"): return false
		await process_frame
	for i in 700:
		_dismiss()
		var b = screen.rescue.battle
		if not b: return true
		if b.phase != "active": return false
		var plan := Route.action(b)
		if not plan.get("ok",false):
			push_error("行动预览无效 %s" % [plan])
			return false
		if plan.action == "lesson": _key(KEY_ENTER)
		elif b.actor().enemy: screen._process(2.0)
		else:
			if plan.action == "skill": _key(KEY_1)
			if plan.action == "aid": _key(KEY_H)
			if plan.action == "end": _key(KEY_SPACE)
			else: _target(plan.cell)
			if screen.pending.get("action") != plan.action or (plan.action != "end" and screen.pending.get("cell") != plan.cell):
				print("Unexpected preview ",plan,screen.message,screen.pending)
				return false
			_key(KEY_ENTER)
		await process_frame
	return false


func _play() -> void:
	screen = load("res://scenes/forest_opening.tscn").instantiate()
	screen.save_root = "user://p4_screen_tests/" + str(Time.get_ticks_usec())
	screen.settings_path = screen.save_root + "/settings.json"
	root.add_child(screen)
	var cleaned_labels := [
		screen._clean_button_label("accept","确认   Enter"),
		screen._clean_button_label("save","保存  Ctrl+S"),
		screen._clean_button_label("slot_1","1  重斩"),
		screen._clean_button_label("cage0","生命 J ×3"),
	]
	if cleaned_labels != ["确认","保存","重斩","生命 ×3"]:
		push_error("按钮快捷键文字清理失败：%s" % [cleaned_labels])
		quit(1)
		return
	if not is_equal_approx(screen.zoom,1.5):
		push_error("战棋棋盘未应用 1.5 倍初始缩放")
		quit(1)
		return
	screen._layout_for_viewport(Vector2(1920,1080))
	if not is_equal_approx(screen.scale.x,1.5) or screen.position != Vector2.ZERO:
		push_error("1920×1080 画布缩放不正确")
		quit(1)
		return
	screen._layout_for_viewport(Vector2(1440,900))
	if not is_equal_approx(screen.scale.x,1.125) or not is_equal_approx(screen.position.y,45.0):
		push_error("1440×900 画布缩放不正确")
		quit(1)
		return
	screen._layout()
	screen.set_process(false)
	await _frame("home")
	if keyboard: _key(KEY_N)
	elif not await _click_button("quest"):
		quit(1)
		return
	_key(KEY_ENTER)
	screen.rescue.state.campaign_id = "test.p4.0"
	await _frame("overview")
	_key(KEY_C)
	_key(KEY_A)
	_key(KEY_ESCAPE)
	_key(KEY_S,true)
	_key(KEY_L,true)
	_key(KEY_ENTER)
	if not screen.message.contains("读取"):
		quit(1)
		return
	for node in ["opening","shelter","ritual"]:
		if not await _combat():
			print("Could not finish battle ",node)
			quit(1)
			return
		print("UI victory ",node)
		await _frame(screen.rescue.q.node)
		if node == "opening":
			_key(KEY_TAB)
			await _frame("review")
			_key(KEY_ESCAPE)
			await process_frame
			if keyboard:
				_key(KEY_DOWN)
				_key(KEY_2)
			else:
				if not await _click_button("member1") or not await _click_button("slot_2"):
					quit(1)
					return
			_key(KEY_ENTER)
			await _frame("valley")
			_key(KEY_ENTER)
		elif node == "shelter":
			_key(KEY_RIGHT)
			_key(KEY_ENTER)
			await _frame("reinforce")
			_key(KEY_ENTER)
		else:
			_key(KEY_F)
			_key(KEY_ESCAPE)
			_key(KEY_ENTER)
			await _frame("guild")
			_dismiss()
	var resume_slot: int = screen.rescue.active_slot
	_key(KEY_ESCAPE)
	_key(KEY_UP)
	_key(KEY_UP)
	_key(KEY_ENTER)
	_key(KEY_ENTER)
	_key(KEY_O)
	for i in (resume_slot-1)*2: _key(KEY_DOWN)
	_key(KEY_ENTER)
	var ok: bool = screen.rescue.q.node == "guild" and screen.rescue.state.gold == 155
	print("UI reload ",ok)
	if ok:
		_key(KEY_ENTER)
		_key(KEY_ENTER)
		ok = screen.stage=="witch"
		_key(KEY_ENTER)
		_dismiss()
		await _frame("success_day")
		_key(KEY_TAB)
		await _frame("day_review")
		_key(KEY_ESCAPE)
		_key(KEY_RIGHT)
		_key(KEY_DOWN)
		_key(KEY_ENTER)
		await _frame("treatment")
		_key(KEY_ENTER)
		ok = ok and screen.state.gold == 135 and screen.state.member_states["char.mage"].injury == 0
		_key(KEY_RIGHT)
		_key(KEY_ENTER)
		await _frame("promotion")
		_key(KEY_ENTER)
		ok = ok and screen.state.member_states["char.guard"].level == 2
		_key(KEY_ESCAPE)
		print("UI successful return, treatment and growth ",ok)
	if ok:
		ok = await _campaign()
		print("UI campaign endings ",ok)
	if ok:
		_key(KEY_ENTER)
		_key(KEY_N)
		_key(KEY_ENTER)
		_key(KEY_ENTER)
		_key(KEY_A)
		_key(KEY_ENTER)
		_dismiss()
		ok = screen.rescue.q.status == "withdrawn" and screen.rescue.state.member_states.size() == 3
		_key(KEY_ENTER)
		await _frame("rest")
		_key(KEY_ESCAPE)
		ok = ok and screen.state.calendar_day == 1
		_key(KEY_ENTER)
		_key(KEY_ENTER)
		await _frame("recruit")
		ok = ok and screen.stage == "recruit" and screen.state.calendar_day==2
		_key(KEY_ENTER)
		await _frame("witch")
		ok = ok and screen.state.member_states.size() == 5 and screen.state.gold == 120
		print("UI withdraw and recruit ",ok)
		_key(KEY_ENTER)
		await _frame("hall")
		ok = ok and await _guild()
	print("UI guild ",ok)
	screen.queue_free()
	await create_timer(0.18).timeout
	quit(0 if ok else 1)


func _guild() -> bool:
	if screen.stage != "day": return false
	for i in range(1,9):
		if keyboard: _key(KEY_RIGHT)
		else:
			# 提交交易后的第一个 process_frame 早于重绘，等待新的页签点击区域。
			await _frame("before_tab_"+str(i))
			var button := "tab_"+str(i)
			if not screen.buttons.has(button):
				print("Missing guild tab ",button," stage=",screen.stage," page=",screen.page)
				return false
			_click(screen.buttons[button].get_center())
		await _frame("tab_"+str(i))
		if screen.tab != i: return false
		match i:
			3:
				_key(KEY_DOWN)
				_key(KEY_DOWN)
				_key(KEY_DOWN)
				_key(KEY_ENTER)
				await _frame("buy")
				_key(KEY_ENTER)
				if screen.state.gold != 116: return false
			5:
				_key(KEY_DOWN)
				_key(KEY_ENTER)
				_key(KEY_ENTER)
				if screen.state.inventory.get("meal.cake") != 1: return false
			6,7:
				_key(KEY_ENTER)
				_key(KEY_ENTER)
			8:
				_key(KEY_Q)
				if screen.draft_party.team.size(): return false
				_key(KEY_R)
				await _frame("night")
				_key(KEY_ENTER)
				if screen.state.gold != 76 or screen.state.guild.survey != "complete": return false
				_key(KEY_Q)
				_key(KEY_M)
				_key(KEY_M)
				_key(KEY_S,true)
				if screen.prompt: _key(KEY_ENTER)
				_key(KEY_L,true)
				_key(KEY_ENTER)
				_key(KEY_ENTER)
				await _frame("ready")
				if screen.draft_party.team.size()!=1: return false
				_key(KEY_ENTER)
				_key(KEY_ENTER)
				await _frame("border")
				if screen.stage != "away": return false
				_key(KEY_ENTER)
				_key(KEY_ENTER)
				await _frame("post")
				if screen.state.quest_states["quest.relic_02"].observation.food != 2: return false
				_key(KEY_A)
				_key(KEY_ENTER)
				await _frame("second_return")
				if screen.stage != "night": return false
		await process_frame
	return true


func _prepare_trip() -> void:
	_key(KEY_RIGHT)
	for i in 5:
		if i != 2 and screen.state.member_states[screen.HEROES[i]].injury:
			_key(KEY_ENTER)
			_key(KEY_ENTER)
		_key(KEY_DOWN)
	_key(KEY_RIGHT)
	for i in 5:
		if i != 2:
			_key(KEY_ENTER)
			if screen.quote: _key(KEY_ENTER)
		_key(KEY_DOWN)
	_key(KEY_ESCAPE)
	_key(KEY_ENTER)
	for i in 5:
		if i != 2: _key(KEY_Q)
		if i == 3: _key(KEY_SPACE)
		_key(KEY_DOWN)
	_key(KEY_ENTER)
	_key(KEY_ENTER)


func _campaign() -> bool:
	_prepare_trip()
	if screen.stage != "away": return false
	_key(KEY_DOWN)
	_key(KEY_DOWN)
	_key(KEY_ENTER)
	_key(KEY_ENTER)
	_key(KEY_UP)
	_key(KEY_3)
	await _frame("wall_check")
	_key(KEY_ENTER)
	await _frame("wall")
	if not await _combat(): return false
	await _frame("route")
	_key(KEY_DOWN)
	_key(KEY_4)
	_key(KEY_ENTER)
	if screen.stage == "away" and not await _combat(): return false
	if screen.stage != "night": return false
	_key(KEY_ENTER)
	_key(KEY_ENTER)
	await _frame("archive")
	_key(KEY_3)
	if screen.quote: _key(KEY_ENTER)
	_prepare_trip()
	if screen.rescue.current_node() != "ruins": return false
	_key(KEY_C)
	_key(KEY_S,true)
	if screen.prompt: _key(KEY_ENTER)
	_key(KEY_A)
	_key(KEY_ESCAPE)
	if screen.stage != "away": return false
	_key(KEY_A)
	_key(KEY_ENTER)
	await _frame("bad_end")
	if screen.stage != "ending" or screen.state.quest_states[screen.Trip.RUINS].status != "withdrawn": return false
	_key(KEY_L,true)
	_key(KEY_ENTER)
	for node in ["ruins","elite","final"]:
		if screen.rescue.current_node() != node: return false
		await _frame(node)
		if node == "final":
			_key(KEY_TAB)
			await _frame("campaign_records")
			if screen.page != "journal": return false
			_key(KEY_ESCAPE)
		if not await _combat():
			print("UI failed at ",node)
			return false
	await _frame("ending")
	return screen.stage == "ending" and screen.state.quest_states[screen.Trip.RUINS].status == "success"
