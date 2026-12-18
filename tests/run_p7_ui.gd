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
		check(result.hit==hit and ui.motion.missed!=hit and (target.id in ui.motion.struck)==hit,"受击反馈与命中结果一致")
		press(KEY_Z)
		check(target.hp==before-result.loss,"跳过表现保留扣血结果")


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
	var step: Vector2i = ui.b.reachable([]).keys()[0]
	ui.cursor = step
	press(KEY_ENTER)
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
	press(KEY_L,true)
	press(KEY_ENTER)
	check("move" in ui.rescue.notes.done and ui.page=="","教学与读档")
	for i in 8:
		if ui.b.actor().enemy: break
		press(KEY_SPACE)
		press(KEY_ENTER)
	check(ui.b.actor().enemy,"到达敌方行动")
	rev = ui.b.revision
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
	ui.queue_free()
	await create_timer(0.22).timeout
	print("P7 checks=",checks," failed=",failures)
	quit(1 if failures else 0)
