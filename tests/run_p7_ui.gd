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
	check(ui.BOARD_AREA.end.x==ui.SIDEBAR.position.x and ui.SIDEBAR.size.x==240,"棋盘延伸至收窄后的侧栏")
	for id in rows:
		check(ui.SIDEBAR.encloses(rows[id]),"行动行与悬停区在侧栏内 "+id)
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
	point_at(ui.SIDEBAR.position+Vector2(4,234),true)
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


func middle_at(pos: Vector2, pressed: bool, twice := false) -> void:
	var event := InputEventMouseButton.new()
	event.position = ui.get_global_transform_with_canvas() * pos
	event.button_index = MOUSE_BUTTON_MIDDLE
	event.pressed = pressed
	event.double_click = twice
	ui._input(event)


func pan_controls() -> void:
	var origin: Vector2 = ui.board_offset
	var start := Vector2(420,310)
	var delta := Vector2(105,-68)
	var target := Vector2i(3,6)
	var before: Vector2 = ui.center(target)
	var cursor: Vector2i = ui.cursor
	var revision: int = ui.b.revision
	var rows: Dictionary = ui._order_rows()
	var end_button: Rect2 = ui.buttons.end
	for pos in [ui.SIDEBAR.get_center(),ui.FOOTER.get_center(),Vector2(100,30)]:
		middle_at(pos,true)
		check(not ui.panning,"界面区域不开始拖动")
		middle_at(pos,false)
	middle_at(start,true)
	point_at(start+delta)
	point_at(end_button.get_center(),true)
	middle_at(start+delta,false)
	await frame("pan_"+str(root.size.x))
	check(ui.center(target).is_equal_approx(before+delta),"中键按画布坐标平移，松开保持位置")
	check(ui.cursor==cursor and not ui.pending and ui.b.revision==revision,"拖动不选格或结束回合")
	check(ui.buttons.end==end_button and ui._order_rows()==rows,"侧栏和底栏位置不变")
	point_at(rows["enemy.short_blade.1"].get_center())
	await frame("pan_hover")
	check(ui.SAFE_FEET.grow(1).has_point(ui.center(ui.b.units["enemy.short_blade.1"].pos)),"悬停仍可查看画外角色")
	ui._clear_hover()
	await frame("pan_back")
	check(ui.board_offset.is_equal_approx(origin+delta),"悬停结束恢复拖动后视角")
	point_at(before+delta,true)
	check(ui.pending.get("cell")==target,"拖动后点击落点匹配")
	middle_at(start,true)
	point_at(start-delta)
	middle_at(start-delta,false)
	await frame("pan_preview")
	check(ui.pending.get("cell")==target and ui.board_offset.is_equal_approx(origin),"二次拖动保留移动预览")
	press(KEY_ESCAPE)
	middle_at(start,true)
	point_at(start+delta)
	ui._clear_hover()
	point_at(start)
	check(not ui.panning and ui.board_offset.is_equal_approx(origin+delta),"移出窗口后停止拖动")
	press(KEY_P)
	middle_at(start,true)
	check(not ui.panning,"暂停时不能拖动")
	middle_at(start,false)
	press(KEY_ESCAPE)
	middle_at(start,true,true)
	middle_at(start,false)
	await frame("pan_reset")
	check(ui.board_offset.is_equal_approx(origin),"双击中键恢复自动取景")


func layer_controls() -> void:
	ui._home()
	ui.zoom = 1.5
	ui._action("single")
	ui._action("accept")
	for size in [Vector2i(1920,1080),Vector2i(1440,900)]:
		if DisplayServer.get_name() != "headless": root.size = size
		await frame("opening_"+str(size.x))
		await pan_controls()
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
		var enemy: Dictionary = ui.b.units[far_id]
		var feet: Vector2 = ui.center(enemy.pos)
		check(ui.SAFE_FEET.has_point(feet),"开局最右侧敌人完整可见")
		point_at(feet-Vector2(0,32))
		check(ui.cursor==enemy.pos,"收窄侧栏后露出的棋盘可选中敌人")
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


func combat_panel_controls() -> void:
	ui._home()
	ui._action("single")
	ui._action("accept")
	await frame("panel_opening")
	check(ui.buttons.has("slot_1") and not ui.buttons.has("slot_2"),"空技能格不接收点击")
	var actor: Dictionary = ui.b.actor()
	var foe: Dictionary = ui.b.units["enemy.short_blade.1"]
	var rev: int = ui.b.revision
	await click_button("attack")
	check(ui.mode=="attack" and ui.message and ui.b.revision==rev,"普攻无目标可取消")
	await click_button("cancel")
	foe.pos = actor.pos+Vector2i.RIGHT
	await click_button("attack")
	await frame("attack_range")
	check(ui.mode=="attack" and ui.cursor==foe.pos and ui.b.ap==3,"普攻推荐射程内目标")
	point_at(ui.center(foe.pos)-Vector2(0,38),true)
	check(ui.pending.get("target")==foe.id and ui.b.ap==3,"普攻点选角色只预览")
	await click_button("accept")
	press(KEY_Z)
	check(ui.b.ap==2 and actor.attacked and ui.b.revision==rev+1,"确认普攻消耗一段 AP")
	await click_button("attack")
	check(ui.mode=="" and ui.message=="本回合已攻击" and ui.b.ap==2,"本回合不能再次普攻")
	var party := BattleSession.Party.new("p7.hotbar")
	var seen := {}
	var atlas: Image = ui.CombatPanel.ICONS.get_image()
	for hero in ui.HEROES:
		party.team = [hero]
		ui.game.train(party)
		ui.b.turn = ui.b.order.find(hero)
		ui.b.ap = 3
		ui._reset_cursor()
		ui.message = ""
		await frame("panel_"+hero)
		for i in 5:
			var key: String = hero+"."+str(i+1)
			var source: Rect2 = ui.CombatPanel.icon_source(key)
			check(not seen.has(source) and atlas.get_region(Rect2i(source)).get_used_rect().has_area(),"技能图标独立且非空 "+key)
			seen[source] = true
		var rect: Rect2 = ui.buttons.attack
		check(rect.size.x==rect.size.y and rect.end.x==ui.buttons.slot_1.position.x and rect.end.y==ui.buttons.slot_3.end.y,"正方形普攻与两排技能拼接")
		check(ui.buttons.slot_1.end==ui.buttons.slot_4.position and ui.buttons.slot_2.end.y==ui.buttons.slot_4.position.y,"技能按两行两列排列")
		check(ui.buttons.aid.end.y<ui.buttons.path.position.y and ui.buttons.path.end.y<ui.buttons.end.position.y,"三个辅助操作纵排")
		for i in 4:
			var key := "slot_"+str(i+1)
			point_at(ui.buttons[key].get_center(),true)
			check(ui.skill_key==ui.b.actor().equipped[i],"技能格按装配顺序选中 "+hero+key)
			press(KEY_ESCAPE)


func feedback_controls() -> void:
	ui._home()
	ui._action("single")
	ui._action("accept")
	ui.zoom = 1.5
	await frame("feedback_start")
	var slot: Vector2 = ui.buttons.slot_1.get_center()
	point_at(slot)
	ui._process(1.99)
	check(ui._tooltip_button()=="","悬停不足两秒不弹出")
	point_at(slot+Vector2(3,1))
	ui._process(0.01)
	check(ui._tooltip_button()=="slot_1","同一按钮内移动保留计时，满两秒显示技能")
	await frame("feedback_tooltip")
	point_at(ui.buttons.attack.get_center())
	check(ui._tooltip_button()=="","换按钮立即收起说明")
	ui._process(2.0)
	check(ui._tooltip_button()=="attack","普攻也可查看说明")
	point_at(slot+Vector2(165,0))
	ui._process(2.0)
	check(ui._tooltip_button()=="","空槽无说明")
	ui.b.ap = 1
	point_at(slot)
	ui._process(2.0)
	check(ui._tooltip_button()=="slot_1","不可用技能仍可查看")
	press(KEY_P)
	press(KEY_ESCAPE)
	await frame("feedback_resumed")
	ui._process(1.0)
	check(ui._tooltip_button()=="","暂停返回重新计时")
	ui._clear_hover()
	ui._process(2.0)
	check(ui._tooltip_button()=="","失焦后清除悬停")
	ui.b.ap = 3
	var foe: Dictionary = ui.b.units["enemy.short_blade.1"]
	foe.pos = ui.b.actor().pos+Vector2i.RIGHT
	ui.Skills.apply_status(ui.b,foe,foe,"meal.shield",3)
	point_at(slot,true)
	await frame("feedback_aim")
	var face: Vector2 = ui.center(foe.pos)-Vector2(0,30)
	point_at(face,true)
	var hits: Dictionary = ui._forecast_hits(ui.pending)
	check(hits.has(foe.id) and hits[foe.id].loss==ui.pending.damage-3 and hits[foe.id].chance==ui.pending.chance,"预扣血已扣除护盾，命中率来自当前目标")
	var revision: int = ui.b.revision
	var hp: int = foe.hp
	ui.feedback_time = 1.0/6
	await frame("feedback_bright")
	if DisplayServer.get_name()!="headless":
		var canvas: Transform2D = root.get_stretch_transform()*ui.get_global_transform_with_canvas()
		var feet: Vector2 = ui.center(foe.pos)
		var loss := Vector2i(canvas*(feet+Vector2(16,-63)))
		var remain := Vector2i(canvas*(feet+Vector2(-16,-63)))
		var bright := root.get_texture().get_image()
		ui._process(1.0/3)
		await frame("feedback_dim")
		var dim := root.get_texture().get_image()
		check(bright.get_pixelv(loss).g > dim.get_pixelv(loss).g+0.3 and bright.get_pixelv(remain)==dim.get_pixelv(remain),"仅将损失的血条区间明暗闪烁")
		var start := Vector2(410,310)
		var end := start+Vector2(ui.BOARD_AREA.end.x-36-feet.x,0)
		middle_at(start,true)
		point_at(end)
		middle_at(end,false)
		await frame("feedback_panned")
		var edge := root.get_texture().get_image()
		var label := Vector2i(canvas*(ui.center(foe.pos)+Vector2(-19,-88)))
		check(edge.get_pixelv(label).is_equal_approx(ui.INK),"右侧贴边且左侧有行动箭头时，命中率移到血条上方")
		middle_at(start,true,true)
		middle_at(start,false)
	check(foe.hp==hp and ui.b.revision==revision and ui.b.ap==3,"预览不结算或扣除资源")
	press(KEY_ESCAPE)
	check(not ui.pending and not ui.mode,"取消清除攻击预览")
	ui.b.turn = ui.b.order.find("char.mage")
	var mage: Dictionary = ui.b.actor()
	mage.learned.append("char.mage.5")
	mage.equipped = ["char.mage.5"]
	mage.mp = 20
	foe.pos = Vector2i(4,5)
	var other: Dictionary = ui.b.units["enemy.short_blade.2"]
	other.pos = Vector2i(4,6)
	other.agility = 20
	other.hp = 1
	ui._reset_cursor()
	press(KEY_1)
	ui.cursor = foe.pos
	press(KEY_ENTER)
	hits = ui._forecast_hits(ui.pending)
	check(hits.size()==2 and hits[other.id].chance<hits[foe.id].chance and hits[other.id].loss==1,"群攻分别显示各敌人命中率，过量伤害封顶")
	await frame("feedback_multiple")
	press(KEY_ESCAPE)
	ui._home()
	ui._action("single")
	ui._action("accept")
	foe = ui.b.units["enemy.short_blade.1"]
	foe.pos = Vector2i(7,4)
	ui.b.turn = ui.b.order.find(foe.id)
	ui.b.ap = 1
	ui._reset_cursor()
	var animation: int = ui.settings.saved.animation
	ui.settings.saved.animation = 0
	var route: Array = ui.intent.route.duplicate()
	check(ui._enemy_route()==route and route.has(Vector2i(7,6)) and route.back()==Vector2i(5,6),"敌人绕墙预告显示真实转弯格与终点")
	await frame("feedback_intent")
	ui._process(1.1)
	ui._process(0.2)
	check(ui.b.actor().id!=foe.id and ui.motion.actor==foe.id and ui._enemy_route()==route,"逻辑切换行动者后仍绘制当前移动动画的路径")
	await frame("feedback_moving")
	ui._process(0.4)
	check(not ui.motion and ui._enemy_route()==ui.intent.get("route",[]),"移动结束后不残留上一条路线")
	ui.settings.saved.animation = animation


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


func unit_animations() -> void:
	ui._home()
	ui._action("single")
	ui._action("accept")
	ui.settings.saved.animation = 0
	ui.settings.saved.reduce = 0
	for template in ui.PIECE_IDS:
		var unit := {"template":template,"id":template,"index":0,"hp":1,"facing":1}
		var texture: Texture2D = ui._piece_texture(template)
		check(texture.get_size()==Vector2(1440,1296),template+" 载入 30 帧图集")
		for i in 4:
			ui.feedback_time = (i+0.5)/3.0
			check(ui._piece_frame(unit)==i,template+" 待机帧")
			for facing in [-1,1]:
				unit.facing = facing
				check(ui._on_piece(unit,Vector2(0,-32)),template+" 待机时上身始终可点击")
	ui.settings.saved.reduce = 1
	var reduced_motion_unit := {"template":"char.guard","id":"reduce-check","index":0,"hp":1,"facing":1}
	ui.feedback_time = 0.1
	var first_idle_frame: int = ui._piece_frame(reduced_motion_unit)
	ui.feedback_time = 0.5
	check(first_idle_frame!=ui._piece_frame(reduced_motion_unit),"减少闪烁开启时待机帧会变化")
	ui.motion = {"actor":"reduce-check","kind":"attack","reduce":true,"struck":[],"t":0.5}
	check(ui._piece_frame(reduced_motion_unit)==ui.ATTACK+3,"减少闪烁开启时保留攻击动作")
	ui.motion.clear()
	var hero: Dictionary = ui.b.actor()
	var foe: Dictionary = ui.b.units["enemy.short_blade.1"]
	ui.motion = {"actor":hero.id,"kind":"skill","reduce":false,"struck":[foe.id],"t":0.4}
	check(ui._piece_frame(hero)==ui.SKILL+2 and ui._piece_frame(foe)==ui.IDLE,"施法蓄力时受击者等待")
	ui.motion.t = 0.8
	check(ui._piece_frame(foe)==ui.HIT+2,"命中后播放受击")
	ui.motion.clear()
	ui.settings.saved.reduce = 0
	for enemy in ui.b.living(true): enemy.hp = 0
	foe.hp = 1
	foe.pos = hero.pos+Vector2i.RIGHT
	ui.settings.saved.reduce = 1
	ui.b.campaign.campaign_id = "motion.0"
	ui.b.campaign.random_streams.clear()
	ui.pending = ui.b.preview("attack",foe.pos)
	ui._action("accept")
	check(ui.b.phase=="victory" and not ui.motion.is_empty(),"最后一击保留演出")
	ui._process(0.7)
	check(ui._piece_frame(hero)==ui.ATTACK+5 and ui._piece_frame(foe)==ui.FALL+3,"减少闪烁开启时保留最后一击和倒地")
	ui._process(0.1)
	check(ui.motion.is_empty() and ui.b.phase=="victory","动画结束后胜利结果有效")
	ui.settings.saved.reduce = 0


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
	await combat_panel_controls()
	await feedback_controls()
	await field_controls()
	unit_animations()
	ui.queue_free()
	await create_timer(0.22).timeout
	print("P7 checks=",checks," failed=",failures)
	quit(1 if failures else 0)
