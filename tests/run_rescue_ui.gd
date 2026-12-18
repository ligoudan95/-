extends SceneTree

const Route = preload("res://tests/rescue_route.gd")
var screen
var elapsed := 0


func _initialize() -> void:
	call_deferred("_play")


func _process(_delta: float) -> bool:
	elapsed += 1
	if elapsed > 700: quit(1)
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
	await process_frame
	if DisplayServer.get_name() == "headless":
		screen.queue_redraw()
		await process_frame
		return
	await RenderingServer.frame_post_draw
	if OS.get_cmdline_user_args().has("--capture"):
		root.get_texture().get_image().save_png("user://p4_" + label + ".png")


func _combat() -> bool:
	_key(KEY_ENTER)
	_key(KEY_ENTER)
	var node: String = screen.rescue.q.node
	await _frame(node + "_battle")
	if node == "opening":
		_key(KEY_L,true)
		await _frame("load_prompt")
		_click(screen.center(Vector2i(5,5)))
		if screen.prompt != "load": return false
		_key(KEY_ESCAPE)
		_key(KEY_C)
		_key(KEY_S,true)
		_key(KEY_L,true)
		_key(KEY_ENTER)
		if not screen.message.contains("读取"): return false
		await process_frame
	for i in 350:
		var b = screen.rescue.battle
		if not b: return true
		if b.phase != "active": return false
		var plan := Route.action(b)
		if plan.action == "lesson": _key(KEY_ENTER)
		elif b.actor().enemy: screen._process(2.0)
		else:
			if plan.action == "skill": _key(KEY_1)
			if plan.action == "aid": _key(KEY_H)
			if plan.action == "end": _key(KEY_SPACE)
			else: _click(screen.center(plan.cell))
			if screen.pending.get("action") != plan.action:
				print("Unexpected preview ",plan,screen.message,screen.pending)
				return false
			_key(KEY_ENTER)
		await process_frame
	return false


func _play() -> void:
	screen = load("res://scenes/forest_opening.tscn").instantiate()
	screen.save_root = "user://p4_screen_tests/" + str(Time.get_ticks_usec())
	root.add_child(screen)
	screen.set_process(false)
	await _frame("home")
	_click(screen.buttons.quest.get_center())
	screen.rescue.state.campaign_id = "test.p4.0"
	await _frame("overview")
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
			_click(screen.buttons.member1.get_center())
			_click(screen.buttons.slot_2.get_center())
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
	_key(KEY_ENTER)
	_key(KEY_O)
	var ok: bool = screen.rescue.q.node == "guild" and screen.rescue.state.gold == 155
	print("UI reload ",ok)
	if ok:
		_key(KEY_ESCAPE)
		_key(KEY_N)
		_key(KEY_ENTER)
		_key(KEY_A)
		_key(KEY_ENTER)
		ok = screen.rescue.q.status == "withdrawn" and screen.rescue.state.member_states.size() == 3
		_key(KEY_ENTER)
		ok = ok and screen.rescue.state.member_states.size() == 5 and screen.rescue.state.gold == 120
		print("UI withdraw and recruit ",ok)
	quit(0 if ok else 1)
