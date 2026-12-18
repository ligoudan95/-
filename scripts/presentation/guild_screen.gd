extends "res://scripts/presentation/rescue_screen.gd"

const Guild = Rescue.Guild
const Market = Guild.Economy
const Trip = Guild.Departure
const DATA = Guild.DATA
const TABS := ["公会大厅","医疗室","养成室","商店","工坊","厨房","测绘台","文书派遣","出发整备"]
const PRODUCTS := ["item.health","item.mana","item.root","item.grain","item.herb"]
const MENUS := [["item.root","item.grain"],["item.grain","item.herb"],["item.root","item.herb"],["item.root"],["item.grain"],["item.herb"]]
const MEALS := ["","meal.stew","meal.cake","meal.hash"]
var tab := 0
var row := 0
var quantity := 1
var quote := {}
var state: CampaignState:
	get: return rescue.state
var g: Dictionary:
	get: return state.guild
var stage: String:
	get: return Guild.phase(state)
var draft_party: Dictionary:
	get: return rescue.preparation


func _load_rescue(index: int) -> void:
	var original := rescue
	super(index)
	if rescue != original: _reset_guild()


func _reset_guild() -> void:
	tab = 0
	row = 0
	quantity = 1
	quote = {}


func _show_quote(action: String, args := {}) -> void:
	var request := Guild.plan(state,action,args)
	if not request.ok:
		message = request.message
		return
	quote = request


func _submit() -> void:
	var previous := stage
	var result := rescue.commit_guild(quote)
	quote = {}
	if not result.ok:
		message = result.message
		return
	if previous != stage: _reset_guild()
	message = ""
	_auto_save()


func _action(key: String) -> void:
	if not rescue or stage == "rescue" or prompt != "" or review >= 0:
		super(key)
		return
	queue_redraw()
	message = ""
	if not quote.is_empty():
		if key == "cancel": quote = {}
		elif key == "accept": _submit()
		return
	if key == "log" and stage == "day" and tab == 0:
		super(key)
		return
	if key in ["save","load","slot"]:
		super(key)
		return
	if key == "cancel":
		if tab != 0: _reset_guild()
		else:
			_reset_guild()
			super(key)
		return
	match stage:
		"night":
			if key in ["accept","path"]: _show_quote("rest")
			elif g.is_empty(): super(key)
		"witch","recruit":
			if key == "accept":
				_show_quote(stage)
				if not quote.is_empty(): _submit()
		"day": _day_action(key)
		"away": _away_action(key)


func _roster() -> Array:
	if stage == "away": return state.quest_states[g.next].team
	return HEROES.filter(func(id): return state.member_states.has(id))


func _select(key: String, count: int) -> bool:
	if key in ["up","down"]: row = posmod(row + (1 if key == "down" else -1),count)
	elif key.begins_with("row_"): row = clampi(int(key.right(1)),0,count-1)
	else: return false
	quantity = 1
	return true


func _day_action(key: String) -> void:
	if key == "path":
		_show_quote("rest")
		return
	if key in ["left","right"] or key.begins_with("tab_") or (tab==0 and key=="accept"):
		if key.begins_with("tab_"): tab = int(key.right(1))
		elif key == "accept": tab = 8
		else: tab = posmod(tab + (1 if key == "right" else -1),TABS.size())
		row = 0
		quantity = 1
		return
	var count := MENUS.size() if tab==5 else (PRODUCTS.size() if tab==3 else _roster().size())
	if _select(key,count): return
	var id: String = _roster()[mini(row,_roster().size()-1)]
	match tab:
		1:
			if key=="accept": _show_quote("treat",{"id":id})
		2:
			if key in ["accept","level"]: _show_quote("upgrade",{"id":id})
			elif key=="master": _show_quote("reset",{"id":id})
			elif key.begins_with("slot_"): _show_quote("skill",{"id":id,"node":int(key.right(1))})
		3:
			if key=="party": quantity = maxi(1,quantity-1)
			elif key=="end": quantity = mini(999,quantity+1)
			elif key=="accept": _show_quote("buy",{"id":PRODUCTS[row],"count":quantity})
		4:
			if key=="accept": _show_quote("craft")
		5:
			if key=="accept": _show_quote("cook",{"items":MENUS[row]})
		6:
			if key=="accept": _show_quote("build")
		7:
			if key=="accept": _show_quote("dispatch",{"id":id})
		8: _prepare(key,id)


func _prepare(key: String, id: String) -> void:
	var d := draft_party
	match key:
		"party":
			if id in d.team:
				d.team.erase(id)
				if d.leader == id: d.leader = ""
			elif d.team.size() >= 4: message = "队伍已满，请先移除一名成员"
			else:
				message = Guild.Members.unavailable(state,id)
				if message == "": d.team.append(id)
			if d.team.size()==1: d.leader = d.team[0]
		"end":
			if id in d.team: d.leader = id
			else: message = "请先让该成员加入出发队伍"
		"master": d.meal = MEALS[(MEALS.find(d.meal)+1)%MEALS.size()]
		"slot_1","slot_2":
			var item: String = Market.POTIONS[int(key.right(1))-1]
			var n := int(d.supplies.get(item,0))+1
			if n > mini(3,state.inventory.get(item,0)):
				d.supplies.erase(item)
				if not state.inventory.get(item,0): message = "公会库存不足，请到商店补给"
			else: d.supplies[item] = n
		"accept": _show_quote("depart",d)


func _away_action(key: String) -> void:
	var team := _roster()
	if _select(key,team.size()): return
	if key == "accept" and g.next == Trip.RELIC: _show_quote("observe",{"id":team[row]})
	elif key == "abandon" and g.next == Trip.RELIC: _show_quote("withdraw")
	elif key in ["slot_1","slot_2"]: _show_quote("drink",{"id":team[row],"item":Market.POTIONS[int(key.right(1))-1]})


func _map() -> void:
	if stage == "rescue" or g.is_empty():
		super()
	else:
		_hall()
	if not quote.is_empty(): _confirmation()


func _confirmation() -> void:
	buttons.clear()
	draw_rect(Rect2(0,0,1280,720),Color("06161dcc"))
	draw_rect(Rect2(286,218,708,284),PANEL)
	draw_rect(Rect2(286,218,708,284),GOLD,false,1)
	var caption: String = {"rest":"确认免费休息？","depart":"确认出发？","withdraw":"确认撤离并关闭委托？"}.get(quote.action,"确认操作？")
	text(322,268,caption,24,GOLD)
	text(322,312,quote.detail,18,PAPER)
	text(322,346,quote.extra,16,DIM)
	text(322,392,"金币    %d    →    %d" % [quote.before,quote.after],18,MINT)
	_button("cancel",322,428,195,"取消   Esc")
	_button("accept",756,428,198,"确认   Enter",true)


func _hall() -> void:
	buttons.clear()
	draw_rect(Rect2(-2000,-2000,5200,4800),Color("101f26"))
	var title: String = {"night":"返会夜晚","witch":"绛叶的小店","recruit":"来访者","day":"冒险者公会","away":"边境小队"}[stage]
	diamond(Vector2(46,40),GOLD,0.55,2)
	text(84,49,title,26,PAPER)
	text(293,47,"第 %d 日   /   %d 金币" % [state.calendar_day,state.gold],19,GOLD)
	_button("slot",720,18,108,"槽位 %d  C" % slot)
	_button("save",837,18,128,"保存  Ctrl+S")
	_button("load",974,18,128,"读取  Ctrl+L")
	_button("cancel",1111,18,145,"大厅  Esc" if tab else "主界面  Esc")
	if stage == "day":
		for i in TABS.size(): _button("tab_"+str(i),32+i*136,86,128,TABS[i],tab==i)
	else:
		draw_line(Vector2(32,88),Vector2(1247,88),EDGE,1)
		text(37,125,"委托二   /   取回密封匣" if g.next==Trip.RELIC else "委托三   /   阻止遗迹异变",18,GOLD)
	draw_rect(Rect2(32,146,745,440),PANEL)
	draw_rect(Rect2(796,146,452,440),PANEL)
	_members()
	var command := ""
	if stage == "day":
		_button("path",32,646,188,"免费休息   R")
		command = _day_panel()
	elif stage == "away": command = _border()
	else: command = _story()
	if command != "": _button("accept",1003,646,245,command + "   Enter",true)
	text(36,619,message if message else g.detail,17,RED if message else MINT)
	if not message and g.extra: text(702,619,g.extra,15,DIM)
	if stage == "day": text(249,673,"← → 切换面板    ·    ↑ ↓ 选择    ·    Esc 返回    ·    提交后自动保存",16,DIM)


func _members() -> void:
	var roster := _roster()
	var selecting := stage == "away" or (stage=="day" and tab in [1,2,7,8])
	text(819,185,"远行队伍" if stage == "away" else "成员名册",21,GOLD)
	text(1080,184,"↑ ↓  选择成员" if selecting else "生命 / 魔力",15,DIM)
	for i in roster.size():
		var id: String = roster[i]
		var m: Dictionary = state.member_states[id]
		var y := 205 + i*74
		var rect := Rect2(810,y,423,66)
		if selecting: buttons["row_"+str(i)] = rect
		var current: bool = selecting and row==i
		draw_rect(rect,EDGE if current or (selecting and rect.has_point(mouse)) else INK)
		var status: String = ["健康","轻伤","重伤 %d/3" % m.get("nights",0)][int(m.injury)]
		if g.dispatch.get("member")==id: status = "派遣中"
		var badge := ""
		var d: Dictionary = state.quest_states[g.next] if stage == "away" else draft_party
		if (tab==8 or stage=="away") and id in d.team: badge = "队长" if d.leader==id else "同行"
		if current: draw_rect(Rect2(810,y,4,66),GOLD)
		text(825,y+26,"%s   %s   Lv.%d" % [Catalog.heroes[id].label,Catalog.heroes[id].role,m.level],17,PAPER)
		text(1017,y+26,status,15,MINT if status=="健康" else RED)
		text(1152,y+26,badge,16,GOLD)
		text(825,y+51,"生命 %d/%d        魔力 %d/%d        经验 %d" % [m.hp,CharacterProgression.max_hp(id,m),m.mp,CharacterProgression.max_mp(id,m.level),m.experience],15,DIM)


func _illustration() -> void:
	# Layered ridge line and the guild's timber watchtower.
	draw_rect(Rect2(56,168,696,154),Color("648683"))
	draw_circle(Vector2(586,236),46,Color("ffdb98"))
	poly([56,271,147,195,203,241,285,182,403,265,523,221,581,259,686,206,752,240,752,322,56,322],Color("45686a"))
	poly([56,254,123,230,225,280,327,249,444,278,538,264,641,284,752,226,752,322,56,322],Color("27494c"))
	for i in 30:
		var x := 69+i*23
		var top := 263+int(22*sin(i*3.7))
		poly([x-13,319,x,top,x+13,319],Color("18353a"))
	for building in [[232,271,86],[450,270,78],[350,232,49]]:
		var x: int = building[0]
		var y: int = building[1]
		var w: int = building[2]
		draw_rect(Rect2(x-w,y,w*2,322-y),Color("60413a"))
		poly([x-w-12,y+4,x,y-51,x+w+12,y+4],Color("372e31"))
		poly([x-w-5,y-1,x,y-49,x+w+5,y-1,x,y-36],Color("c07445"))
		for j in [-1,0,1]:
			draw_rect(Rect2(x+j*w*0.62-7,y+13,14,22),GOLD)
			draw_line(Vector2(x+j*w*0.62,y+13),Vector2(x+j*w*0.62,y+35),INK,2)
	diamond(Vector2(350,217),GOLD,0.32,2)
	draw_rect(Rect2(333,282,34,40),INK)


func _story() -> String:
	_illustration()
	match stage:
		"recruit":
			text(62,375,"门外的两位来客",24,GOLD)
			text(62,428,"沈弦把边境巡路线图交到柜台。白芷放下药箱，问起伤员的情况。",18,PAPER)
			text(62,482,"两人申请加入公会，各自带有 50 点基础经验。",17,MINT)
			return "接见增援"
		"witch":
			text(62,375,"旧地图上的河道",24,GOLD)
			text(62,422,"绛叶掀开木箱，把当桌布的旧地图转了半圈。",18,PAPER)
			text(62,464,"“拿反了不怕，故意把河道画反才麻烦。这张旧图留给你们，",18,PAPER)
			text(62,500,"还有这包香草，饼得自己做。”",18,PAPER)
			text(62,548,"香草 ×1    ·    草药饼配方",17,MINT)
			return "收下香草与食谱"
		_:
			text(62,385,"队伍已经返会",24,GOLD)
			text(62,442,"确认休息后结算当夜派遣、工程与重伤恢复，次日开放经营。",18,PAPER)
			return "免费休息"


func _day_panel() -> String:
	var id: String = _roster()[mini(row,_roster().size()-1)]
	var m: Dictionary = state.member_states[id]
	var project: String = {"available":"未建造","building":"施工中 · 今晚完工","complete":"已完工"}[g.survey]
	var task := "空闲" if g.dispatch.is_empty() else "%s · 第 %d 日晚返回" % [Catalog.heroes[g.dispatch.member].label,g.dispatch.due]
	if tab != 0: text(60,191,TABS[tab],25,GOLD)
	match tab:
		0:
			_illustration()
			text(58,369,"委托二   /   取回密封匣" if g.next==Trip.RELIC else "委托三   /   阻止遗迹异变",24,GOLD)
			var ready := _roster().any(func(member): return Guild.Members.unavailable(state,member)=="")
			text(58,411,"今天即可出发。至少 1 人，最多 4 人，料理和药剂可选。" if ready else "暂无可出勤成员，请先休息或治疗。",17,PAPER)
			text(58,453,"测绘台    " + project + "        文书派遣    " + task,16,DIM)
			text(58,494,"重伤需休养三夜。无合格队员时仍可免费休息。",17,MINT)
			_stock()
			if not rescue.q.reports.is_empty(): _button("log",565,337,183,"搜救记录   Tab")
			return "整备队伍"
		1:
			text(60,247,"轻伤治疗    20 金币      /      重伤治疗    60 金币",20,PAPER)
			text(60,302,"轻伤会降低生命上限和探索检定。治疗后恢复新上限的 25%。",17,DIM)
			text(60,343,"重伤不能出勤。治疗后生命回满，也可免费休息三夜。",17,DIM)
			text(60,384,"治疗和普通休息均不补充魔力。",17,DIM)
			text(60,470,"%s   ·   %s" % [Catalog.heroes[id].label,["无伤病，无需付费","轻伤，可出勤","重伤，还需 %d 夜" % (3-int(m.get("nights",0)))][int(m.injury)]],21,MINT)
			return "治疗预览"
		2:
			text(211,189,"%s  ·  技能点 %d  ·  %s" % [Catalog.heroes[id].label,m.points,"已达等级上限" if m.level>=5 else "经验 %d/%d" % [m.experience,CharacterProgression.XP[m.level-1]]],17,PAPER)
			for i in 5:
				var k := id+"."+str(i+1)
				var skill: Dictionary = Catalog.skills[k]
				var label := "卸下" if k in m.equipped else ("装配" if k in m.learned else "学习")
				_button("slot_"+str(i+1),60,220+i*54,237,"%d   %s  ·  %s" % [i+1,skill.label,label],k in m.equipped)
				text(315,246+i*54,"Lv.%d   %s" % [skill.level,Skills.TIPS[k]],15,DIM)
			_button("master",60,510,230,"重置技能   M")
			text(310,537,"费用 %d 金币，免费初始技能保留" % (m.level*20),16,DIM)
			return "升级预览"
		3:
			text(309,188,"单价             商店现货          公会持有",16,DIM)
			for i in PRODUCTS.size():
				var key: String = PRODUCTS[i]
				_button("row_"+str(i),60,210+i*50,211,DATA.products[key].label,row==i)
				text(317,237+i*50,str(Market.unit_price(g,key)),18,PAPER)
				text(446,237+i*50,str(g.stock.get(key,"不限")),17,DIM)
				text(602,237+i*50,str(state.inventory.get(key,0)),17,MINT)
			_button("party",60,477,105,"−  Q")
			_button("end",252,477,128,"+  Space")
			text(175,505,str(quantity),18,PAPER,66)
			text(409,505,"合计  %d 金币" % (quantity*Market.unit_price(g,PRODUCTS[row])),18,GOLD)
			text(60,555,"第 8 日首次补货，此后每 7 日补满食材。",16,DIM)
			return "购买预览"
		4:
			text(60,260,"生命药剂 ×1",24,PAPER)
			text(60,308,"根茎 ×1  +  香草 ×1     ·     立即制作，无额外费用",18,MINT)
			text(60,362,"使用后恢复 12 生命，无法救起倒地成员。",17,DIM)
			_stock()
			return "合成预览"
		5:
			for i in MENUS.size():
				var combo: Array = MENUS[i]
				var food: String = g.recipes.get(Market.recipe_key(combo),"")
				_button("row_"+str(i),60,209+i*49,225,Market.ingredients_label(combo),row==i)
				var desc := "试配  ·  75% 成功，失败仍消耗材料"
				if food: desc = "%s ×%d   %s" % [DATA.meals[food].label,state.inventory.get(food,0),_meal_tip(food)]
				text(303,236+i*49,desc,16,MINT if food else DIM)
			_stock()
			return "制作预览"
		6:
			text(60,258,"遗迹测绘台    /    " + project,22,PAPER)
			text(60,318,"花费 60 金币，工期一夜。",18,GOLD)
			text(60,374,"完工后，委托三简报提供首领召唤时点，战斗显示召唤倒数。",17,DIM)
			text(60,418,"不影响首领强度，可以直接出发。",17,DIM)
			return "建设预览" if g.survey == "available" else ""
		7:
			text(60,252,"城镇文书递送    /    " + task,21,PAPER)
			text(60,309,"免费派出 1 名空闲成员，今晚返回，必得 20 金币。",18,GOLD)
			text(60,362,"轻伤可派遣。派遣中无法出战，无额外伤病、经验或材料。",17,DIM)
			text(60,413,"可以直接休息。派遣完成后全体恢复生命和魔力，保留伤病。",17,DIM)
			return "派遣预览" if g.dispatch.is_empty() else ""
		8: return _equipment()
	return ""


func _stock() -> void:
	var labels := []
	for id in PRODUCTS: labels.append("%s %d" % [DATA.products[id].label,state.inventory.get(id,0)])
	text(59,551,"    /    ".join(labels),16,DIM)


func _meal_tip(meal: String) -> String:
	if meal == "": return "不吃料理也可以出发"
	if meal == "meal.cake": return "首次属性检定 +2"
	return "前三场战斗各获 %d 护盾" % DATA.meals[meal].shield


func _equipment() -> String:
	var d := draft_party
	text(239,189,"出战 %d / 4    ·    物资 %d / 8 类" % [d.team.size(),d.supplies.size()],17,DIM)
	_button("party",59,221,238,"加入或移除   Q")
	_button("end",314,221,231,"设为队长   Space")
	_button("master",59,289,238,"料理   M    " + (DATA.meals[d.meal].label if d.meal else "无"))
	text(314,316,"库存 %d   ·   %s" % [state.inventory.get(d.meal,0),_meal_tip(d.meal)] if d.meal else _meal_tip(""),16,DIM)
	for i in 2:
		var item: String = Market.POTIONS[i]
		_button("slot_"+str(i+1),59,350+i*54,238,"%d   %s   ×%d" % [i+1,DATA.products[item].label,d.supplies.get(item,0)])
		text(315,377+i*54,"公会持有 %d    ·    再按递增，最多 3 瓶后清空" % state.inventory.get(item,0),16,DIM)
	var reason := Trip.validate(state,d)
	if not reason: reason = "未满编，战斗风险较高" if d.team.size()<4 else "队伍已满编，可以出发"
	text(60,499,reason,18,GOLD)
	text(60,550,"确认出发才消耗料理并装入药剂，单人队伍自动指定队长。",16,DIM)
	return "出发预览"


func _border() -> String:
	var t: Dictionary = state.quest_states[g.next]
	var border: bool = t.node == "border"
	text(60,195,{"border":"边境入口   /   旧路观察","outpost":"守卫据点外","ruins":"遗迹前厅"}[t.node],23,GOLD)
	if border:
		var p := Trip.road_preview(state,t.team[row])
		text(60,254,"在路边寻找守卫留下的足迹，确认前往据点的路径。",18,PAPER)
		text(60,307,"感知 %+d    专长 %+d    队长 %+d    料理 %+d    轻伤 %+d" % [p.modifier,p.specialty,p.leader,p.food,p.injury],17,MINT)
	else:
		text(60,258,"已到达本阶段终点。后续关卡将在 P6 接入。",18,PAPER)
		if t.node == "ruins" and g.survey == "complete":
			text(60,309,"测绘台情报 · 首领登场第 3 轮末首次召唤。",17,MINT)
			text(60,351,"此后生命至少一半时每 3 轮召唤 2 名，低于一半时每 2 轮召唤 3 名。",17,DIM)
	text(60,407,"已食用  ·  " + t.effect.get("label","无"),17,DIM)
	for i in 2:
		var item: String = Market.POTIONS[i]
		_button("slot_"+str(i+1),60+i*254,457,238,"%d   %s   ×%d" % [i+1,DATA.products[item].label,t.supplies.get(item,0)])
	if g.next == Trip.RELIC: _button("abandon",32,646,185,"撤离   A")
	return "观察预览" if border else ""
