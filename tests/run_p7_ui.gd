extends SceneTree

const Settings = preload("res://scripts/infrastructure/player_settings.gd")
const Rescue = preload("res://scripts/application/rescue_session.gd")
var ui
var checks := 0
var failures := 0
var folder := "user://p7_tests/"+str(Time.get_ticks_usec())


func _initialize() -> void:
	call_deferred("_run")


func check(ok: bool, label: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		push_error(label)


func press(code: int, ctrl := false) -> void:
	var event := InputEventKey.new()
	event.keycode = code
	event.ctrl_pressed = ctrl
	event.pressed = true
	ui._input(event)


func frame(label: String) -> void:
	await process_frame
	await process_frame
	if DisplayServer.get_name()=="headless": return
	await RenderingServer.frame_post_draw
	var bounds := Rect2(Vector2.ZERO,ui.get_viewport_rect().size)
	var valid := true
	for rect in ui.buttons.values():
		if not bounds.encloses(ui.get_global_transform()*rect): valid = false
	check(valid,label+" 控件边界")
	if OS.get_cmdline_user_args().has("--capture"):
		root.get_texture().get_image().save_png("user://p7_"+label+".png")


func config() -> void:
	var file := folder+"/settings.json"
	var pref := Settings.new(file)
	check(pref.edit.size()==8 and not pref.damaged,"无配置使用默认")
	check(pref.label("size") == "1920 × 1080","默认分辨率保持 1920 × 1080")
	check(Settings.resolution(4,Vector2i(2560,1440)) == Vector2i(2560,1440),"自适应分辨率跟随屏幕")
	check(Settings.resolution(4) == Settings.SIZES.back(),"无法取得屏幕尺寸时回退")
	for key in Settings.OPTIONS: pref.adjust(key,1)
	check(pref.apply() and Settings.new(file).saved == pref.edit,"八项持久化")
	var f := FileAccess.open(file,FileAccess.WRITE)
	f.store_string("broken")
	f.close()
	pref = Settings.new(file)
	check(pref.damaged and pref.saved.volume==8 and FileAccess.get_file_as_string(file)=="broken","损坏保留")
	check(pref.apply(),"恢复配置可再次应用")
	var copies := Array(DirAccess.get_files_at(folder)).filter(func(n): return n.contains("damaged"))
	check(copies.size()==1 and FileAccess.get_file_as_string(folder+"/"+copies[0])=="broken","损坏件备份")
	pref.path = file+"/denied.json"
	pref.adjust("volume",-1)
	check(not pref.apply() and pref.edit == pref.saved,"写入失败撤销预览")
	for id in ["guild","trail","battle","ritual"]:
		var stream := load("res://data/audio/%s.ogg" % id) as AudioStreamOggVorbis
		check(stream and stream.get_length()>=60 and stream.get_length()<=120,"音乐长度 "+id)


func menu_boundaries() -> void:
	# 系统关闭事件可叠在战役存档确认上，取消后仍应回到原操作。
	press(KEY_P)
	press(KEY_DOWN)
	press(KEY_ENTER)
	press(KEY_ENTER)
	check(ui.page=="confirm" and ui.operation=="save","暂停覆盖确认")
	ui.notification(Node.NOTIFICATION_WM_CLOSE_REQUEST)
	check(ui.operation=="quit","系统退出确认")
	press(KEY_ESCAPE)
	check(ui.page=="confirm" and ui.operation=="save","取消关闭后保留原确认操作")
	press(KEY_ESCAPE)
	press(KEY_ESCAPE)
	press(KEY_ESCAPE)

	# 旧节点回看中暂停并读取另一个进度，目标档没有任何已完成的节点。
	ui.rescue.q.reports.opening = ["旧节点"]
	ui._action("review0")
	check(ui.review==0,"节点回看已打开")
	press(KEY_P)
	press(KEY_DOWN)
	press(KEY_DOWN)
	press(KEY_ENTER)
	press(KEY_DOWN)
	press(KEY_ENTER)
	press(KEY_ENTER)
	check(ui.page=="" and ui.review==-1 and ui.rescue.q.reports.is_empty(),"读档清除旧节点回看")
	if ui.review >= 0: press(KEY_ESCAPE)

	# 模拟仅有可恢复临时档的槽位，快捷保存也应确认。
	var tmp: String = ui.rescue.saves.get_slot_path(2)+".tmp"
	var src: String = ui.rescue.saves.get_slot_path(1)
	check(DirAccess.copy_absolute(src,tmp)==OK,"准备恢复档")
	press(KEY_C)
	press(KEY_S,true)
	check(ui.prompt=="save" and FileAccess.get_sha256(tmp)==FileAccess.get_sha256(src),"快捷保存保护恢复档")
	if ui.prompt: press(KEY_ESCAPE)
	press(KEY_C)
	press(KEY_C)


func point_at(pos: Vector2, click := false) -> void:
	var event: InputEventMouse = InputEventMouseButton.new() if click else InputEventMouseMotion.new()
	event.position = ui.get_global_transform_with_canvas() * pos
	if click:
		event.button_index = MOUSE_BUTTON_LEFT
		event.pressed = true
	ui._input(event)


func click_button(key: String) -> void:
	await frame("button_"+key)
	check(ui.buttons.has(key),"可点击按钮 "+key)
	if ui.buttons.has(key): point_at(ui.buttons[key].get_center(),true)


func battle_controls() -> void:
	var rev: int = ui.b.revision
	var cursor: Vector2i = ui.cursor
	await frame("battle_controls")
	for key in ["slot","save","load","log"]: check(not ui.buttons.has(key),"顶栏收起 "+key)
	var rows: Dictionary = ui._order_rows()
	for id in rows:
		point_at(rows[id].get_center())
		check(ui._hovered_unit(rows)==id,"行动顺序对应 "+id)
	var foe: Dictionary = ui.b.units["enemy.short_blade.1"]
	var original: Vector2i = foe.pos
	foe.pos = Vector2i(11,9)
	point_at(rows[foe.id].get_center())
	await frame("edge_hover")
	check(ui.center(foe.pos).y >= ui.SAFE_FEET.position.y and ui.cell_at(ui.center(foe.pos))==foe.pos,"边距与格子坐标同步")
	foe.pos = original
	foe.hp = 0
	check(ui._hovered_unit(rows)=="","离场单位不高亮")
	foe.hp = foe.max_hp
	point_at(Vector2(945,326),true)
	check(ui.cursor==cursor and ui.pending.is_empty(),"点击侧栏不穿透棋盘")
	ui._clear_hover()
	check(ui._hovered_unit(rows)=="","移出取消高亮")
	await click_button("battle_menu")
	point_at(rows.values()[0].get_center())
	check(ui.page=="battle_menu" and ui._hovered_unit(rows)=="","菜单遮挡行动顺序")
	await click_button("settings")
	check(ui.page=="settings","进入游戏设置")
	press(KEY_ESCAPE)
	check(ui.page=="battle_menu","取消设置返回战斗菜单")
	await click_button("slot")
	check(ui.page=="battle_menu" and ui.slot==2,"切换槽位后菜单保留")
	await click_button("save")
	check(ui.prompt=="save","菜单保护槽位中的已有进度")
	await click_button("accept")
	check(ui.page=="" and ui.message.contains("已保存") and ui.rescue.saves.has_slot_files(2),"战斗菜单写入手动槽")
	await click_button("battle_menu")
	await click_button("load")
	check(ui.prompt=="load","读取保留确认步骤")
	press(KEY_ESCAPE)
	await click_button("battle_menu")
	await click_button("log")
	check(ui.page=="journal" and ui.log_tab==0,"战斗菜单打开本场战报")
	press(KEY_ESCAPE)
	await click_button("battle_menu")
	await frame("battle_menu")
	point_at(ui.center(Vector2i(3,6)),true)
	check(ui.page=="" and ui.pending.is_empty() and ui.cursor==cursor and ui.b.revision==rev,"点空白只收起菜单")
	press(KEY_C)
	press(KEY_C)


func attack_feedback() -> void:
	var target: Dictionary = ui.b.units["enemy.short_blade.2"]
	target.pos = Vector2i(3,6)
	var before: int = target.hp
	var plan: Dictionary = ui.b.preview("attack",target.pos)
	var rng := RandomNumberGenerator.new()
	for hit in [false,true]:
		for i in 256:
			var id := "test.p7."+str(i)
			rng.seed = id.hash()
			if (rng.randi_range(1,100) <= plan.chance) == hit:
				ui.b.campaign.campaign_id = id
				break
		ui.b.campaign.random_streams.clear()
		var result: Dictionary = ui._perform(ui.b.preview("attack",target.pos))
		check(result.ok,"合法的攻击预览")
		if not result.ok: return
		check(result.hit==hit and ui.motion.missed!=hit and (target.id in ui.motion.struck)==hit,"受击反馈与命中结果一致")
		press(KEY_Z)
		check(target.hp==before-result.loss,"跳过表现保留扣血结果")
		if not hit:
			# 每回合只能攻击一次，让其余单位等待，下一轮再验证命中。
			var round_number: int = ui.b.round_number
			for i in ui.b.order.size():
				check(ui.b.execute(ui.b.preview("end"),ui.b.actor().enemy).ok,"切换行动角色")
			check(ui.b.round_number==round_number+1,"进入下一轮")
			ui._reset_cursor()


func auto_slots() -> void:
	var root_path: String = ui.save_root
	var first := FileAccess.get_sha256(ui.rescue.automatic.get_slot_path(1))
	ui._home()
	press(KEY_N)
	press(KEY_UP)
	press(KEY_ENTER)
	check(ui.page=="" and ui.rescue.active_slot==3,"新建空槽不覆盖其他槽的自动档")
	var campaign: String = ui.state.campaign_id
	var store: CampaignSaveService = ui.rescue.automatic
	var path := store.get_slot_path(3)
	var original := FileAccess.get_sha256(path)
	# 用目录占住测试槽的临时写入路径，模拟无法打开临时文件。
	check(DirAccess.make_dir_absolute(path+".writing")==OK,"注入写入故障")
	press(KEY_ENTER)
	check(ui.auto_error=="write_error" and ui.b.phase=="deployment","自动写入失败时仍可继续")
	check(FileAccess.get_sha256(path)==original,"自动写入失败保留原档")
	check(DirAccess.remove_absolute(path+".writing")==OK,"解除写入故障")
	press(KEY_F5)
	check(ui.auto_error=="" and FileAccess.get_sha256(path)!=original,"自动保存可重试")
	ui._home()
	press(KEY_O)
	check(ui.summaries.size()==6,"三个手动槽和三个自动槽")
	press(KEY_UP)
	press(KEY_UP)
	press(KEY_ENTER)
	check(ui.rescue.active_slot==3 and ui.state.campaign_id==campaign and ui.b.phase=="deployment","从自动档 3 恢复同一战役部署")
	press(KEY_ESCAPE)
	check(FileAccess.get_sha256(store.get_slot_path(1))==first,"自动档 1 未被新档或重试改写")
	check(ui.save_root==root_path,"使用隔离目录")


func layer_controls() -> void:
	ui._home()
	ui.zoom = 1.5
	ui._action("single")
	ui._action("accept")
	for size in [Vector2i(1920,1080),Vector2i(1440,900)]:
		if DisplayServer.get_name() != "headless": root.size = size
		await frame("opening_"+str(size.x))
		var cells: Dictionary = ui.b.reachable()
		var hidden := []
		for cell in cells:
			for vertex in ui.TILE:
				if not ui.BOARD_AREA.has_point(ui.center(cell)+vertex*ui.zoom):
					hidden.append(cell)
					break
		check(cells.size()==43 and hidden.is_empty(),"开局完整显示移动格，缺失 "+str(hidden))
		var framing: Vector2 = ui.board_offset
		var far_id := "enemy.short_blade.1"
		point_at(ui._order_rows()[far_id].get_center())
		await frame("far_enemy_"+str(size.x))
		var far_feet: Vector2 = ui.center(ui.b.units[far_id].pos)
		check(ui.SAFE_FEET.grow(1).has_point(far_feet),"行动条可以查看远端敌人")
		ui._clear_hover()
		await frame("restore_moves_"+str(size.x))
		check(ui.board_offset==framing,"结束悬停恢复原移动视野")
		point_at(ui.center(Vector2i(0,9)),true)
		check(ui.pending.get("cell")==Vector2i(0,9),"左侧边缘可点选")
		press(KEY_ESCAPE)
	var foe: Dictionary = ui.b.units["enemy.short_blade.1"]
	foe.pos = Vector2i(3,5)
	ui.b.actor().pos = Vector2i(2,5)
	ui._reset_cursor()
	var behind := Vector2i(4,6)
	for factor in [1.0,1.25,1.5]:
		ui.zoom = factor
		ui.queue_redraw()
		await frame("face_"+str(factor))
		var face: Vector2 = ui.center(foe.pos)-Vector2(0,38)
		point_at(face)
		check(ui.cursor==foe.pos,"指向敌人脸部 "+str(factor))
		point_at(face,true)
		check(ui.pending.get("target")==foe.id and ui.pending.get("action")=="attack","点脸普攻 "+str(factor))
		press(KEY_ESCAPE)
		point_at(ui.center(behind)+Vector2(29,0),true)
		check(ui.pending.get("action")=="move" and ui.pending.get("cell")==behind,"仍可点到后格 "+str(factor))
		press(KEY_ESCAPE)
	ui.zoom = 1.0
	ui.b.units["enemy.short_blade.2"].pos = behind
	press(KEY_1)
	await frame("two_enemies")
	point_at(ui.center(foe.pos)-Vector2(0,38),true)
	check(ui.pending.get("target")==foe.id,"相叠敌人选中前排技能目标")
	press(KEY_ESCAPE)
	point_at(ui.center(behind)-Vector2(0,32))
	check(ui.cursor==behind,"后排上半身仍可选中")
	var mage: Dictionary = ui.b.units["char.mage"]
	mage.hp = 0
	mage.dying = 2
	mage.pos = Vector2i(6,5)
	ui.b.actor().pos = Vector2i(6,4)
	ui._reset_cursor()
	for factor in [1.0,1.5]:
		ui.zoom = factor
		press(KEY_H)
		await frame("aid_wall_"+str(factor))
		point_at(ui.center(mage.pos)+ui._dying_rect().get_center(),true)
		check(ui.pending.get("action")=="aid" and ui.pending.target==mage.id,"墙后倒计时可点选急救")
		press(KEY_ESCAPE)


func field_controls() -> void:
	var party := BattleSession.Party.new("p7.layers")
	for action in ["exit","device"]:
		ui._home()
		var session := Rescue.new(folder+"/layers")
		var state := party.state
		var node := "breakout" if action=="exit" else "final"
		var battle := Rescue.Fight.new(state,Rescue.Trip.MAPS[node],party.team)
		session.q.node = node
		session.state.guild.next = Rescue.Trip.RELIC if action=="exit" else Rescue.Trip.RUINS
		state.guild.survey = "complete"
		session.battle = battle
		ui.rescue = session
		ui._resume()
		battle.start()
		battle.turn = battle.order.find("char.ranger")
		battle.ap = 3
		battle.trip = {"supplies":{},"box":true}
		if action=="device":
			battle._add_unit(battle.encounter.waves[1][0])
			for story in Rescue.Trip.ARCHIVES: state.applied_settlement_ids.append(story)
			battle.warning = Vector2i(1,4)
			battle.actor().pos = Vector2i(4,4)
		else: battle.actor().pos = Vector2i(1,4)
		ui._reset_cursor()
		await frame("four_skills_"+action)
		check(not ui.buttons.slot_4.intersects(ui.buttons.finish),"第四技能不遮挡 "+action)
		if action=="device":
			check(ui.WARNING_RECT.end.y < ui.BOARD_AREA.position.y and not ui.WARNING_RECT.intersects(ui.buttons.battle_menu),"震荡预警独占顶栏区域")
			check(ui.font.get_string_size(ui.WARNING_TEXT,HORIZONTAL_ALIGNMENT_LEFT,-1,16).x<=ui.WARNING_RECT.size.x,"震荡预警文字完整")
		point_at(ui.buttons.finish.get_center(),true)
		check(ui.pending.get("action")==action,"关卡按钮可进入确认 "+action)
		press(KEY_ESCAPE)
		await click_button("slot_4")
		check(ui.mode=="skill" and ui.skill_key==battle.actor().equipped[3],"仍可选择第四技能 "+action)


func _run() -> void:
	config()
	ui = load("res://scenes/forest_opening.tscn").instantiate()
	ui.save_root = folder+"/campaign"
	ui.settings_path = folder+"/client.json"
	root.add_child(ui)
	ui.set_process(false)
	await frame("home")
	press(KEY_O)
	check(ui.page=="load" and not ui.notice.is_empty(),"无档引导")
	press(KEY_ESCAPE)
	press(KEY_DOWN)
	press(KEY_ENTER)
	check(ui.page=="settings","标题设置")
	press(KEY_LEFT)
	press(KEY_ESCAPE)
	check(ui.focus==2 and ui.settings.edit.volume==8 and not FileAccess.file_exists(ui.settings_path),"取消恢复焦点与音量")
	press(KEY_ENTER)
	for i in 8: press(KEY_LEFT)
	for dimensions in [Vector2i(960,540),Vector2i(1280,720),Vector2i(1280,800),Vector2i(1680,720)]:
		if DisplayServer.get_name() != "headless": root.size = dimensions
		await frame("settings_"+str(dimensions.x)+"x"+str(dimensions.y))
		if DisplayServer.get_name() != "headless": check(root.size==dimensions,"实际尺寸 "+str(dimensions))
	press(KEY_ENTER)
	check(Settings.new(ui.settings_path).saved.volume==0,"静音生效")
	press(KEY_N)
	press(KEY_ENTER)
	check(ui.rescue and ui.sound.music.volume_linear==0,"新战役不改变音量")
	var path: String = ui.rescue.saves.get_slot_path(1)
	var checksum := FileAccess.get_sha256(path)
	menu_boundaries()
	press(KEY_P)
	press(KEY_DOWN)
	press(KEY_DOWN)
	press(KEY_DOWN)
	press(KEY_ENTER)
	press(KEY_RIGHT)
	press(KEY_ENTER)
	check(FileAccess.get_sha256(path)==checksum and ui.page=="pause" and ui.focus==3,"暂停设置不改战役")
	press(KEY_DOWN)
	press(KEY_ENTER)
	press(KEY_ENTER)
	press(KEY_N)
	press(KEY_ENTER)
	check(ui.page=="confirm","覆盖二次确认")
	press(KEY_ESCAPE)
	check(ui.page=="new" and FileAccess.get_sha256(path)==checksum,"取消覆盖")
	press(KEY_ESCAPE)
	press(KEY_O)
	press(KEY_ENTER)
	ui._process(6)
	await frame("map")
	press(KEY_ENTER)
	press(KEY_ENTER)
	check(ui.page=="tutorial" and ui.chapter=="opening","初遇教学")
	var rev: int = ui.b.revision
	press(KEY_SPACE)
	ui._process(5)
	check(ui.b.revision==rev and not ui.pending,"教学冻结")
	press(KEY_ESCAPE)
	press(KEY_F1)
	check(ui.page=="guide" and "opening" not in ui.rescue.notes.done,"关闭不代做")
	press(KEY_ESCAPE)
	await battle_controls()
	var step: Vector2i = ui.b.reachable([]).keys()[0]
	ui.cursor = step
	press(KEY_ENTER)
	await click_button("battle_menu")
	await click_button("save")
	check(ui.page=="battle_menu" and ui.notice and ui.pending.action=="move","菜单拒绝预览中存档")
	press(KEY_ESCAPE)
	press(KEY_P)
	press(KEY_DOWN)
	press(KEY_ENTER)
	check(ui.page=="pause" and not ui.notice.is_empty() and ui.b.revision==rev,"预览禁存")
	press(KEY_ESCAPE)
	press(KEY_ENTER)
	check(ui.b.revision>rev and "move" in ui.rescue.notes.done and not ui.motion.is_empty(),"移动确认触发")
	press(KEY_P)
	press(KEY_TAB)
	check(ui.page=="journal","暂停打开战报")
	press(KEY_ESCAPE)
	ui._process(5)
	check(ui.motion.t==0,"暂停冻结动画")
	press(KEY_P)
	press(KEY_Z)
	check(ui.motion.is_empty(),"跳过动画")
	press(KEY_C)
	press(KEY_S,true)
	if ui.prompt=="save": press(KEY_ENTER)
	press(KEY_L,true)
	press(KEY_ENTER)
	check("move" in ui.rescue.notes.done and ui.page=="","教学与读档")
	for i in 8:
		if ui.b.actor().enemy: break
		press(KEY_SPACE)
		press(KEY_ENTER)
	check(ui.b.actor().enemy,"到达敌方行动")
	rev = ui.b.revision
	await click_button("battle_menu")
	ui._process(3)
	check(ui.b.revision==rev,"战斗菜单冻结敌方行动")
	await click_button("save")
	check(ui.page=="battle_menu" and not ui.notice.is_empty(),"敌方回合禁止保存")
	press(KEY_ESCAPE)
	press(KEY_P)
	ui._process(3)
	check(ui.b.revision==rev,"暂停冻结敌人")
	press(KEY_ESCAPE)
	ui._process(2)
	check(ui.b.revision>rev,"继续后敌人行动")
	ui._process(1)
	if DisplayServer.get_name() != "headless": root.size = Vector2i(960,540)
	ui.b.warning = Vector2i(3,4)
	ui.settings.edit.volume = 0
	ui.sound.preview(ui.settings.edit,false)
	check(ui.sound.effects.volume_linear==0 and ui.sound.music.volume_linear==0,"静音预警")
	ui.zoom = .8
	ui.queue_redraw()
	await frame("battle")
	for pos in [Vector2i(0,0),Vector2i(11,9),Vector2i(2,7)]: check(ui.cell_at(ui.center(pos))==pos,"缩放落点")
	for i in 210: ui.rescue.notes.record("测试",str(i))
	check(ui.rescue.notes.lines.size()==200 and ui.rescue.notes.lines[0].ends_with("  10"),"最近 200 行")
	press(KEY_TAB)
	press(KEY_RIGHT)
	press(KEY_UP)
	check(ui.page=="journal" and ui.log_offset==1 and ui._log_lines().size()==200,"对话回看")
	await frame("journal")
	press(KEY_RIGHT)
	press(KEY_RIGHT)
	check(ui.log_tab==3 and ui._log_lines().is_empty(),"未发现线索不泄露")
	press(KEY_ESCAPE)
	ui.b.phase = "defeat"
	press(KEY_ENTER)
	check(ui.b.phase=="deployment" and "move" in ui.rescue.notes.done,"重试保留教学进度")
	press(KEY_ENTER)
	check(ui.page=="" and "opening" not in ui.rescue.notes.done,"重试后未完成步骤可查阅")
	attack_feedback()
	press(KEY_P)
	press(KEY_DOWN)
	press(KEY_DOWN)
	press(KEY_ENTER)
	press(KEY_DOWN)
	press(KEY_ENTER)
	press(KEY_ENTER)
	press(KEY_A)
	press(KEY_ENTER)
	check(ui.stage=="night" and ui.state.quest_states[ui.Trip.RELIC].status=="available","委托二待出发")
	check(ui._clues().is_empty(),"尚未出发不显示委托二结算")
	if ui.page=="tutorial": press(KEY_ENTER)
	auto_slots()
	await layer_controls()
	await field_controls()
	ui.queue_free()
	await create_timer(0.22).timeout
	print("P7 checks=",checks," failed=",failures)
	quit(1 if failures else 0)
