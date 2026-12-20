extends "res://scripts/presentation/campaign_screen.gd"


func _draw() -> void:
	if standalone or rescue:
		super()
		if not page and not overlay and not prompt and not quote and review < 0 and not show_records and not (rescue and rescue.battle and rescue.battle.needs_explanation()):
			if rescue and not rescue.battle:
				_button("guide",558,18,145,"手册  F1")
				if stage != "day" and scene_time<8 and settings.saved.text!=2: text(556,73,"Z 展开全文",14,DIM,145)
			else:
				text(32,106,"F1 手册    P 暂停    滚轮缩放" if rescue else "P 暂停    滚轮缩放",17,PAPER)
				if motion: text(40,583,"Z 跳过动画",18,GOLD)
				elif b.warning.x >= 0: text(40,583,"震荡预警  ·  下次首领行动时命中叹号格",20,GOLD)
				elif rescue and rescue.current_node()=="opening" and b.phase=="active" and "opening" not in rescue.notes.done:
					var hint := ""
					for k in ["move","attack","end"]:
						if k not in rescue.notes.done: hint += {"move":"移动  ","attack":"普攻  ","end":"结束行动  "}[k]
					text(40,583,"练习  ·  "+hint+"F1 查看",17,GOLD)
	else: _landscape()
	if not page:
		if rescue and auto_error:
			draw_rect(Rect2(0,688,1280,32),INK)
			text(36,711,"本次自动保存失败，当前进度仍在内存。F5 重试    P 存档列表    ·    " + auto_error,18,RED)
		return
	buttons.clear()
	if page == "battle_menu":
		_battle_menu()
		return
	if page == "home":
		_choices_menu(HOME,806,206,320)
		text(806,550,"↑ ↓ 选择     Enter 确认",18,DIM)
		if notice: text(754,603,notice,18,GOLD)
		return
	draw_rect(Rect2(-1800,-1200,4900,3300),Color("051319d9"))
	draw_rect(Rect2(184,52,912,616),PANEL)
	draw_rect(Rect2(184,52,912,616),EDGE, false,2)
	diamond(Vector2(234,105),GOLD,0.46,2)
	diamond(Vector2(234,105),GOLD,0.2)
	text(275,115,PAGES.get(page,"确认操作" if page=="confirm" else "旅途指引"),28,GOLD)
	draw_line(Vector2(218,143),Vector2(1062,143),EDGE,2)
	if page == "confirm":
		var warning: String = {"new":"替换槽 %d 的手动和自动进度，开始新战役？" % pending_slot,"save":"覆盖手动槽 %d 的进度？" % pending_slot,"load":"读取存档？未保存的进度将丢失。","quit":"退出游戏？未保存的进度将丢失。","home":"返回标题？未保存的进度将丢失。"}[operation]
		text(238,322,warning,24,PAPER)
	elif page == "pause":
		_choices_menu(PAUSE,239,175,327)
		text(639,225,"已暂停    ·    自动档 %d" % rescue.active_slot if rescue else "已暂停",24,GOLD)
		text(639,286,"F1  查看手册      Tab  翻阅记录" if rescue else "返回棋盘后按 Tab 查看战报",18,PAPER)
		text(639,332,"Esc 或 P 返回原处",18,DIM)
	elif page == "settings": _options()
	elif page in ["save","new","load"]:
		for i in summaries.size():
			var index: int = summaries.keys()[i]
			var label := "手动槽 %d" % index if index > 0 else "自动档 %d" % -index
			_button("file_"+str(i),240,168+i*61,792,label+"       ·       "+summaries[index],i==focus)
		if page=="new": text(241,474,"新游戏替换所选槽的手动和自动进度，其他槽保持不变。",18,DIM)
	elif page == "journal": _journal()
	else: _guide()
	if notice: text(238,571,notice,18,RED)
	if page in ["settings","confirm","save","new","load"]:
		_button("cancel",238,598,185,"取消   Esc")
		_button("accept",830,598,207,"应用   Enter" if page=="settings" else "确认   Enter",true)
	elif page != "pause": _button("accept",825,598,222,"继续   Enter",true)


func _battle_menu() -> void:
	draw_rect(Rect2(0,76,1280,644),Color("07151c75"))
	_settings_button(true)
	var panel := Rect2(956,70,299,303 if notice else 268)
	draw_rect(panel,PANEL)
	draw_rect(panel,GOLD,false,1.5)
	var items := BATTLE_MENU.keys()
	for i in items.size():
		var key: String = items[i]
		var label: String = BATTLE_MENU[key]
		if key == "slot": label = label % slot
		var y := 86 + 49*i
		_button(key,972,y,267,label,i == focus)
		var color := INK if i == focus else GOLD
		if key == "slot":
			diamond(Vector2(996,y+20),color,0.25,2)
			text(1199,y+26,"›",22,color,26)
		else: Glyph.draw(self,key,Vector2(984,y+8),color)
	if notice: text(961,357,notice,16,RED,289)
	# 最后登记背景，点击菜单外只收起菜单。
	buttons["cancel"] = get_global_transform_with_canvas().affine_inverse() * get_viewport_rect()


func _choices_menu(items: Dictionary, x: int, y: int, w: int) -> void:
	for i in items.size():
		var key: String = items.keys()[i]
		_button(key,x,y+i*53,w,items[key],focus==i)
		Glyph.draw(self,key,Vector2(x+20,y+i*53+8),INK if focus==i else GOLD)
		if focus == i: diamond(Vector2(x-19,y+i*53+20),GOLD,0.21)


func _landscape() -> void:
	draw_rect(Rect2(-2000,-2000,5200,4800),INK)
	# 远山、针叶林与窗灯。宽屏延伸到两侧。
	var rng := RandomNumberGenerator.new()
	rng.seed = 17
	for i in 88:
		draw_rect(Rect2(-1500,i*8,4300,8),Color("173041").lerp(Color("eab275"),minf(1,i/64.0)))
	for i in 160: draw_circle(Vector2(rng.randf_range(-220,1500),rng.randf_range(0,275)),rng.randf_range(.45,1.45),PAPER)
	draw_circle(Vector2(532,197),94,Color("fff3c411"))
	draw_circle(Vector2(532,197),68,Color("ffe3ac"))
	for row in 3:
		var shade := [Color("45616a"),Color("304b56"),Color("1c363e")][row] as Color
		for x in range(-900,2200,111):
			var y := rng.randf_range(188,329)+row*66
			poly([x-254,548,x-54,y+39,x,y,x+240,548],shade)
			if row==0: poly([x-54,y+39,x,y,x+45,y+49,x+5,y+25,x-15,y+36,x-17,y+26],Color("9dad9e"))
	draw_rect(Rect2(-1600,518,4600,220),Color("1c363e"))
	for x in range(-850,2200,26):
		var y := rng.randf_range(375,459)
		for tier in 3: poly([x-28,y+53+tier*23,x,y+tier*16,x+28,y+53+tier*23],INK)
	draw_set_transform(Vector2(-174,47),0,Vector2(1.6,1.6))
	for house in [[217,276,79],[349,225,44],[433,266,67]]:
		var x: int = house[0]
		var y: int = house[1]
		var w: int = house[2]
		draw_rect(Rect2(x-w,y,w*2,328-y),Color("372f32"))
		poly([x-w-16,y+4,x,y-59,x+w+16,y+4],INK)
		poly([x-w-9,y,x,y-56,x+w+9,y,x,y-41],Color("aa6444"))
		for j in [-1,0,1]:
			var px: int = x+j*27
			draw_rect(Rect2(px-7,y+12,14,25),GOLD)
			draw_line(Vector2(px,y+12),Vector2(px,y+37),INK,2)
			draw_line(Vector2(px-8,y+21),Vector2(px+8,y+21),INK,2)
	draw_set_transform(Vector2.ZERO)
	poly([-1024,534,55,492,393,546,680,499,2400,540,2400,910,-1024,910],INK)
	text(98,132,"冒险者公会",58,PAPER)
	text(104,181,"林 间 救 援     /     序 章",22,GOLD)
	draw_rect(Rect2(730,80,472,565),Color("0f1d26f5"))
	draw_rect(Rect2(740,90,452,545),EDGE,false,1)
	diamond(Vector2(966,149),GOLD,0.76,2)
	diamond(Vector2(966,149),GOLD,0.37)


func _options() -> void:
	text(764,113,"↑ ↓ 选择     ← → 调整",18,DIM)
	for i in 8:
		var field: String = Settings.OPTIONS.keys()[i]
		var y := 161+i*48
		if focus == i:
			draw_rect(Rect2(226,y,830,41),EDGE)
			draw_rect(Rect2(226,y,5,41),GOLD)
		Glyph.draw(self,field,Vector2(248,y+9),MINT)
		text(290,y+28,Settings.OPTIONS[field][0],19,PAPER)
		if i < 3:
			for step in 10: draw_rect(Rect2(458+step*20,y+14,14,14),MINT if step<settings.edit[field] else INK)
		_button("adjust_l"+str(i),698,y,51,"←")
		text(751,y+28,settings.label(field),18,GOLD,225)
		_button("adjust_r"+str(i),978,y,51,"→")


func _journal() -> void:
	var lines := _log_lines()
	var end := lines.size()-log_offset
	text(743,111,["本场战报","对话与选择","委托和公会","已知线索"][log_tab]+"    %d / %d" % [end,lines.size()],19,MINT)
	if not lines: text(238,296,"暂无记录",20,DIM)
	for i in mini(8,end):
		var line: String = lines[end-i-1]
		var y := 505-i*46
		text(239,y,line.left(41),18,PAPER)
		if line.length()>41: text(239,y+21,line.substr(41,41),17,DIM)
	_button("left",238,598,96,"← 上页")
	_button("right",346,598,96,"下页 →")
	text(480,626,"↑ ↓ 或滚轮翻阅",18,DIM)


func _guide() -> void:
	var data: Array = Notes.TOPICS[chapter]
	Glyph.draw(self,chapter,Vector2(238,170),MINT,34)
	text(291,198,data[0],24,PAPER)
	text(869,196,"已完成" if chapter in rescue.notes.done else "操作指引",18,MINT)
	for i in range(1,data.size()): text(240,244+i*36,data[i],20,PAPER)
	var steps := {"opening":["方向键","Enter 预览","Enter 确认","Space 结束"],"save":["P 暂停","选择槽位","保存","读取"],"explore":["选择队员","选择方式","确认检定","查看结果"],"clinic":["进入医疗室","选择轻伤","预览费用","确认治疗"],"growth":["查看经验","查看概率","确认升级","分配技能"],"aid":["查看濒死","移动到相邻格","H 急救","确认"],"settle":["查看损失","检查伤病","恢复至上限","休息"],"potion":["J 或 K","选择队员","确认恢复","查看余量"]}
	var flow: Array = steps.get(chapter,["等待该队员","按 1 选技能","预览目标","确认"])
	var symbols: Array = {"opening":["opening","move","attack","end"],"aid":["alert","move","aid","hp"],"potion":["potion","party","hp","mp"],"save":["end","settings","save","load"],"settle":["gold","clinic","hp","home"],"growth":["party","growth","settle","opening"],"explore":["party","explore","quest","log"]}.get(chapter,["party",chapter,"attack","settle"])
	if chapter == "opening": flow = ["起始 3 AP","移动 −1 AP","普攻 −1 AP","Space 结束"]
	if chapter == "char.rogue.1": flow = ["看敌人朝向","移至蓝色闪烁格","按 1 选敌人","确认加伤"]
	if chapter == "char.mage.1": flow = ["查看魔力","按 1 选敌人","核对四邻误伤","确认施放"]
	for i in 4:
		draw_rect(Rect2(238+i*203,389,176,130),INK)
		var point := Vector2(326+i*203,434)
		if chapter == "opening" and i<3:
			if i == 0:
				for j in [-1,0,1]: diamond(point+Vector2(j*40,0),GOLD,0.42)
			else:
				diamond(point-Vector2(38,0),MINT,0.6,2)
				diamond(point+Vector2(38,0),RED if i==2 else GOLD,0.6,2)
				Glyph.draw(self,symbols[i],point-Vector2(14,14),PAPER,28)
		elif i == 1 and chapter == "char.rogue.1": _example_grid(point,"背")
		elif i == 2 and chapter in ["char.mage.1","aid"]: _example_grid(point,"误" if chapter=="char.mage.1" else "救")
		else: Glyph.draw(self,symbols[i],point-Vector2(19,19),MINT,38)
		text(238+i*203,488,flow[i],18,GOLD,176)
		if i<3: text(417+i*203,460,"→",19,MINT)
	if page == "guide":
		_button("left",238,598,140,"← 上一条")
		_button("right",389,598,140,"下一条 →")
		text(565,625,"%d / %d" % [focus+1,rescue.notes.seen.size()],18,DIM)
	else: text(239,625,"关闭后仍可按 F1 查阅",18,DIM)


func _example_grid(point: Vector2, label: String) -> void:
	var cells := [Vector2(-26,-13),Vector2(-26,13),Vector2(26,-13),Vector2(26,13)]
	if label == "背": cells = [cells[0],cells[1],Vector2(-52,0)]
	var color := RED if label == "误" else Color("62baff") if label == "背" else MINT
	for delta in cells:
		var cell: Vector2 = point + delta
		diamond(cell,color,0.63,1.5)
		if label == "背": diamond(cell,Color(color,0.5),0.6)
		else: text(cell.x-15,cell.y+5,label,14,color,30)
	diamond(point,GOLD,0.63)
	text(point.x-16,point.y+5,"→" if label=="背" else "倒" if label=="救" else "敌",15,INK,32)
