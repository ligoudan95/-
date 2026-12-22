extends RefCounted

# 头像和图标共用职业行序。技能列按定义编号查找，与玩家的装配顺序无关。
const HEROES := ["char.guard","char.mage","char.rogue","char.ranger","char.priest"]
const COMMANDS := ["attack","aid","path","end"]
const ICONS := preload("res://data/ui/combat_icons.svg")
const Art := preload("res://scripts/presentation/series_one.gd")
const ATTACK := Rect2(422,608,82,82)
const SKILL_SIZE := Vector2(165,41)
const COMMAND_SIZE := Vector2(118,26)
const Skills := BattleService.Skills
const Catalog := CharacterProgression.CATALOG


static func icon_source(key: String) -> Rect2:
	var row := HEROES.size()
	var column := COMMANDS.find(key)
	if column < 0:
		row = HEROES.find(key.get_basename())
		column = int(key.get_extension())-1
	return Rect2(column*144,row*144,144,144)


static func icon(ui: CanvasItem, key: String, center: Vector2, side: float, color: Color) -> void:
	var size := Vector2.ONE*side
	ui.draw_texture_rect_region(ICONS,Rect2(center-size/2,size),icon_source(key),color)


static func _gradient(ui: CanvasItem, rect: Rect2, top: Color, bottom: Color) -> void:
	var corners := PackedVector2Array([rect.position,Vector2(rect.end.x,rect.position.y),rect.end,Vector2(rect.position.x,rect.end.y)])
	ui.draw_polygon(corners,PackedColorArray([top,top,bottom,bottom]))


static func _commands(ui, unit: Dictionary) -> void:
	var ready: bool = not unit.attacked and ui.b.ap >= 1
	ui.buttons.attack = ATTACK
	var hover: bool = ATTACK.has_point(ui.mouse)
	if ready:
		_gradient(ui,ATTACK,Color("fff1bc") if hover else Color("ffe6a1"),ui.GOLD if hover else Color("f6bf60"))
	else: ui.draw_rect(ATTACK,Color("263940"))
	var ink: Color = ui.INK if ready else Color("84989a")
	icon(ui,"attack",Vector2(463,638),49,ink)
	ui.text(422,678,"普攻",18,ink,82)
	for i in 4:
		var rect := Rect2(ATTACK.position+Vector2(ATTACK.size.x+SKILL_SIZE.x*(i%2),SKILL_SIZE.y*(i>>1)),SKILL_SIZE)
		if i >= unit.equipped.size():
			ui.draw_rect(rect,Color("1a3039"))
			ui.diamond(rect.get_center(),Color("39535b"),0.17,1.3)
		else:
			var key: String = unit.equipped[i]
			ui.buttons["slot_"+str(i+1)] = rect
			var enabled := Skills.skill_error(ui.b,unit,key).is_empty()
			if enabled:
				_gradient(ui,rect,Color("304d56"),Color("263f49"))
			else: ui.draw_rect(rect,Color("20323a"))
			if rect.has_point(ui.mouse): ui.draw_rect(rect,Color("ffffff16"))
			icon(ui,key,rect.position+Vector2(25,20.5),30,ui.MINT if enabled else Color("728c91"))
			ui.text(rect.position.x+41,rect.position.y+27,Catalog.skills[key].label,17,ui.PAPER if enabled else Color("97aaad"),106)
		ui.draw_rect(rect,ui.INK,false,1.6)
	ui.draw_rect(Rect2(422,608,412,82),Color("53737a"),false,1)
	ui.draw_line(Vector2(853,610),Vector2(853,688),ui.EDGE,1)
	for i in 3:
		var key: String = COMMANDS[i+1]
		var rect := Rect2(Vector2(870,608+28*i),COMMAND_SIZE)
		ui.buttons[key] = rect
		var enabled: bool = [ui.b.ap>=2,not unit.moved,true][i]
		var color: Color = ui.GOLD if key=="end" else ui.PAPER
		var bg: Color = Color("3e5155") if key=="end" else ui.EDGE
		if not enabled:
			color = Color("97aaad")
			bg = Color("20323a")
		ui.draw_rect(rect,bg.lightened(0.12) if rect.has_point(ui.mouse) else bg)
		icon(ui,key,rect.position+Vector2(26,13),20,ui.MINT if enabled and i==0 else color)
		ui.text(rect.position.x+40,rect.position.y+19,["急救","路线","结束"][i],16,color,56)

	var tooltip: String = ui._tooltip_button()
	if tooltip: _tooltip(ui,unit,tooltip)


static func _tooltip(ui, unit: Dictionary, button: String) -> void:
	var key := "attack"
	var title := "普攻"
	var stats := "1 AP    射程 %d 格    基础伤害 4" % unit.reach
	var effect := "攻击单个敌人。普攻和攻击技能每回合共限一次。"
	var reason := "本回合已攻击" if unit.attacked else ("行动点不足" if ui.b.ap < 1 else "")
	if button != "attack":
		key = unit.equipped[int(button.right(1))-1]
		var skill: Dictionary = Catalog.skills[key]
		title = skill.label
		stats = "%d AP" % Skills.ap_cost(key,int(unit.effects.has("screech")))
		if skill.mp: stats += "    魔力 %d" % skill.mp
		stats += "    射程 %d 格" % skill.reach if skill.reach else "    自身"
		if skill.base: stats += "    基础伤害 %d" % skill.base
		effect = Skills.TIPS[key]
		reason = Skills.skill_error(ui.b,unit,key)
		if skill.once: title += "   ·   每场一次"
	var anchor: float = ui.buttons[button].get_center().x
	var height := 110 if reason else 86
	var width := maxf(340,ui.font.get_string_size(effect,HORIZONTAL_ALIGNMENT_LEFT,-1,16).x+32)
	var box := Rect2(anchor-width/2,ui.FOOTER.position.y-10-height,width,height)
	var x := box.position.x
	var y := box.position.y
	ui.draw_rect(Rect2(box.position+Vector2(0,4),box.size),Color("08131980"))
	_gradient(ui,box,Color("233e46"),ui.INK)
	ui.draw_rect(box,ui.GOLD,false,1.4)
	ui.poly([anchor-8,box.end.y,anchor+8,box.end.y,anchor,box.end.y+7],ui.GOLD)
	icon(ui,key,Vector2(x+31,y+29),36,ui.MINT)
	ui.text(x+60,y+25,title,19,ui.GOLD)
	ui.text(x+60,y+47,stats,15,ui.MINT)
	ui.text(x+14,y+73,effect,16,ui.PAPER)
	if reason: ui.text(x+14,y+97,reason,15,ui.RED)


static func _field_actions(ui) -> Array:
	var actions := []
	var b: BattleService = ui.b
	if not b.encounter.starts.is_empty():
		actions.append(["cage0","生命 ×%d" % b.trip.supplies.get("item.health",0)])
		actions.append(["cage1","魔力 ×%d" % b.trip.supplies.get("item.mana",0)])
		if not b.encounter.exits.is_empty(): actions.append(["finish","撤离"])
		elif b.encounter.device.x >= 0 and b.trip.get("box",false) and ui.Rescue.Trip.understood(b.campaign):
			actions.append(["finish","装置"])
	elif not b.encounter.boss_id.is_empty() and not ui.rescue.battle.freed:
		actions = [["cage0","开锁"],["cage1","破门"],["cage2","破符"]]
	return actions


static func draw(ui, unit: Dictionary, title: String, hint: String) -> void:
	var selecting: bool = ui.pending or ui.mode or ui.manual
	var actions := [] if selecting else _field_actions(ui)
	var extra := PackedStringArray()
	if unit.max_mp: extra.append("魔力 %d/%d" % [unit.mp,unit.max_mp])
	if unit.weak: extra.append("虚弱")
	if unit.slow: extra.append("牵制")
	if unit.fatigue==1: extra.append("疲劳")
	var info := "   ".join(extra)
	var note: String = ui.message if ui.message else hint
	var note_color: Color = ui.GOLD if ui.message else ui.DIM
	var lines := PackedStringArray()
	if info: lines.append(info)
	if note and not selecting: lines.append_array(note.split("\n"))
	var count := mini(lines.size(),2 if actions else 3)
	var y := (635 if actions else 649) - 9*count
	Art.face(ui,unit.template,Rect2(38,608,82,82))
	ui.text(138,y+9,unit.label,24,ui.PAPER)
	ui.draw_line(Vector2(204,y-11),Vector2(204,y+11),Color("4b696b"),1.5)
	ui.text(220,y+7,unit.role,18,Color("c4dad5"))
	ui.text(282,y+6,"AP",16,ui.GOLD)
	for i in unit.max_ap:
		var bar := Rect2(315+i*27,y-4,23,8)
		if i < ui.b.ap: _gradient(ui,bar,Color("ffe6a1"),Color("f6bf60"))
		else: ui.draw_rect(bar,ui.EDGE)
	for i in count:
		var color: Color = ui.MINT if info and i==0 else note_color
		ui.draw_string(ui.font,Vector2(138,y+24+i*17),lines[i],HORIZONTAL_ALIGNMENT_LEFT,275,14,color)
	if selecting:
		ui.text(422,635,title,17,ui.PAPER)
		ui.draw_multiline_string(ui.font,Vector2(422,660),note,HORIZONTAL_ALIGNMENT_LEFT,432,15,2,note_color)
		if ui.manual and not ui.pending:
			ui._button("clear",870,608,118,"清空")
			ui._button("finish",870,650,118,"预览路线",true)
		else:
			ui._button("cancel",870,608,118,"取消")
			ui._button("accept",870,650,118,"确认" if ui.pending else "预览",true)
		return
	for i in actions.size():
		var rect := Rect2(138+91*i,663,86,27)
		ui.buttons[actions[i][0]] = rect
		ui.draw_rect(rect,ui.EDGE.lightened(0.12) if rect.has_point(ui.mouse) else ui.EDGE)
		var potion: bool = not ui.b.encounter.starts.is_empty() and i < 2
		if potion: Art.item(ui,Art.ITEM_IDS[i],rect.position.x+2,666,21)
		ui.text(rect.position.x+(21 if potion else 0),682,actions[i][1],14,ui.PAPER,65 if potion else 86)
	_commands(ui,unit)
