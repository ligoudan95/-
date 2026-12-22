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
var show_records := false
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
	show_records = false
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
	if not rescue or rescue.battle or stage == "rescue" or prompt != "" or review >= 0:
		super(key)
		return
	queue_redraw()
	message = ""
	if show_records:
		if key in ["cancel","accept","log"]: show_records = false
		return
	if key == "log" and stage in ["away","ending"] and quote.is_empty():
		show_records = true
		return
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
		"ending":
			if key == "accept": super("cancel")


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
	if tab == 0 and key in ["slot_1","slot_2","slot_3"]:
		var story := "story.sealed_archive" if key == "slot_3" else "story.rescue_archive"
		if _can_review(story): _show_quote("archive",{"item":story,"id":"char.rogue" if key == "slot_2" else "char.mage"})
		return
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
	var node := rescue.current_node()
	if key == "accept":
		if node == "border": _show_quote("observe",{"id":team[row]})
		elif node == "route": _show_quote("breakout")
		elif rescue.deploy(node): _changed()
	elif key in ["slot_3","slot_4"] and node in Trip.CHECKS:
		_show_quote("explore",{"id":team[row],"node":int(key.right(1))-3})
	elif key == "level": _show_quote("upgrade",{"id":team[row]})
	elif key == "abandon": _show_quote("withdraw")
	elif key in ["slot_1","slot_2"]: _show_quote("drink",{"id":team[row],"item":Market.POTIONS[int(key.right(1))-1]})


func _map() -> void:
	if stage == "rescue" or g.is_empty():
		super()
	else:
		_hall()
	if not quote.is_empty(): _confirmation()
	if show_records: _records()


func _confirmation() -> void:
	buttons.clear()
	draw_rect(Rect2(0,0,1280,720),Color("06161dcc"))
	draw_rect(Rect2(286,218,708,284),PANEL)
	draw_rect(Rect2(286,218,708,284),GOLD,false,1)
	var caption: String = {"rest":"确认免费休息？","depart":"确认出发？","withdraw":"确认撤离并关闭委托？"}.get(quote.action,"确认操作？")
	if quote.action == "withdraw" and g.next == Trip.RUINS: caption = "确认撤离？将进入坏结局并结束 Demo"
	text(322,268,caption,24,GOLD)
	text(322,312,quote.detail,18,PAPER)
	if quote.action == "upgrade":
		var plan := CharacterProgression.preview(state,quote.args.id)
		var rates := PackedStringArray()
		for rate in plan.rates: rates.append(str(rate)+"%")
		text(322,347,"力 / 感 / 敏 / 智 / 意 / 体     "+"  ".join(rates),17,DIM)
		text(322,393,"经验    %d → %d" % [plan.before.experience,plan.after.experience],18,MINT)
		_confirm_buttons()
		return
	text(322,346,quote.extra,16,DIM)
	text(322,392,"金币    %d    →    %d" % [quote.before,quote.after],18,MINT)
	_confirm_buttons()


func _confirm_buttons() -> void:
	_button("cancel",322,428,195,"取消   Esc")
	_button("accept",756,428,198,"确认   Enter",true)


func _hall() -> void:
	buttons.clear()
	var place: String = ["hall","clinic","forge","shop","forge","kitchen","desk","desk","desk"][tab]
	if stage == "away": place = state.quest_states[g.next].node
	elif stage == "night": place = "guild"
	elif stage == "witch": place = "shop"
	elif stage == "ending": place = "guild" if state.quest_states[Trip.RUINS].status == "success" else "final"
	Art.backdrop(self,place,Color("485464") if stage == "away" else Color.WHITE)
	draw_rect(Rect2(0,0,1280,76 if stage == "day" else 138),Color("0b2031e9"))
	draw_rect(Rect2(0,595,1280,125),Color("0b2031e8"))
	var title: String = {"night":"返会夜晚","witch":"绛叶的小店","recruit":"来访者","day":"冒险者公会","away":"远行小队","ending":"战役终章"}[stage]
	draw_texture_rect(Art.BADGE,Rect2(19,10,54,54),false)
	text(84,49,title,26,PAPER)
	text(293,47,"第 %d 日   /   %d 金币" % [state.calendar_day,state.gold],19,GOLD)
	_button("slot",720,18,108,"槽位 %d  C" % slot)
	_button("save",837,18,128,"保存  Ctrl+S")
	_button("load",974,18,128,"读取  Ctrl+L")
	_button("cancel",1111,18,145,"大厅  Esc" if tab else "暂停  Esc")
	if stage == "day":
		for i in TABS.size(): _button("tab_"+str(i),32+i*136,86,128,TABS[i],tab==i)
	else:
		draw_line(Vector2(32,88),Vector2(1247,88),EDGE,1)
		text(37,125,"委托二   /   取回密封匣" if g.next==Trip.RELIC else "委托三   /   阻止遗迹异变",18,GOLD)
	if stage != "day" or tab != 3:
		if stage != "away":
			if stage != "day" or tab == 0:
				Art.panel(self,Rect2(32,329,745,257),Color("0c2132e6"))
			else:
				Art.panel(self,Rect2(32,146,745,440),Color("0c2132dc"))
		Art.panel(self,Rect2(796,146,452,440))
		_members()
	var command := ""
	if stage == "day":
		_button("path",32,646,188,"免费休息   R")
		command = _day_panel()
	elif stage == "away": command = _border()
	elif stage == "ending": command = _ending()
	else: command = _story()
	if command != "": _button("accept",1003,646,245,command + "   Enter",true)
	text(36,619,message if message else g.detail,17,RED if message else MINT)
	if not message and g.extra: text(702,619,g.extra,15,DIM)
	if stage in ["away","ending"]: _button("log",774,646,207,"战役记录   Tab")
	if stage == "day": text(249,673,"← → 切换面板    ·    ↑ ↓ 选择    ·    Esc 返回    ·    提交后自动保存",16,DIM)


func _members() -> void:
	var roster := _roster()
	var selecting := stage == "away" or (stage=="day" and tab in [1,2,7,8])
	text(819,185,"远行队伍" if stage == "away" else "成员名册",21,GOLD)
	text(1080,184,"↑ ↓  选择成员" if selecting else "生命 / 魔力",15,DIM)
	if stage == "away": text(820,554,"检定、用药和升级均由所选成员执行",16,DIM)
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
		Art.face(self,id,Rect2(821,y+6,54,54))
		text(886,y+26,"%s   %s   Lv.%d" % [Catalog.heroes[id].label,Catalog.heroes[id].role,m.level],17,PAPER)
		text(1060,y+26,status,15,MINT if status=="健康" else RED)
		text(1170,y+26,badge,16,GOLD)
		text(886,y+51,"生命 %d/%d     魔力 %d/%d     经验 %d" % [m.hp,CharacterProgression.max_hp(id,m),m.mp,CharacterProgression.max_mp(id,m.level),m.experience],15,DIM)


func _shop() -> void:
	var key: String = PRODUCTS[row]
	var unit := Market.unit_price(g,key)
	var total := quantity*unit
	var owned: int = state.inventory.get(key,0)
	var paper := Color("f7edd8f5")
	var dark := Color("342836")
	Art.panel(self,Rect2(429,157,478,418),paper)
	text(455,194,"公会商店",23,dark)
	text(686,194,"单价      现货      持有",16,dark)
	for i in PRODUCTS.size():
		var id: String = PRODUCTS[i]
		var y := 207+i*61
		var rect := Rect2(445,y,445,57)
		buttons["row_"+str(i)] = rect
		var color := dark
		if i == row:
			draw_rect(rect,Color("226367"))
			draw_rect(rect.grow(-2),GOLD,false,1)
			diamond(Vector2(445,y+28),GOLD,0.31)
			color = PAPER
		elif rect.has_point(mouse): draw_rect(rect,Color("e5d1ae"))
		Art.item(self,id,462,y+4,49)
		text(524,y+36,DATA.products[id].label,20,color)
		text(674,y+36,str(Market.unit_price(g,id)),19,color,56)
		text(746,y+36,str(g.stock.get(id,"不限")),17,color,56)
		text(818,y+36,str(state.inventory.get(id,0)),18,color,56)
	text(462,550,"第 8 日首次补货，此后每 7 日补满食材。",16,dark)
	Art.panel(self,Rect2(926,157,320,418))
	text(926,202,DATA.products[key].label,26,GOLD,320)
	Art.item(self,key,1023,214,126)
	var tip := {"item.health":"生命 +12","item.mana":"魔力 +8","item.root":"厨房料理  ·  工坊制药","item.grain":"炖菜  ·  草药饼","item.herb":"草药饼  ·  工坊制药"}
	text(926,369,tip[key],19,PAPER,320)
	_button("party",961,392,58,"−")
	_button("end",1153,392,58,"+")
	text(1019,422,str(quantity),26,PAPER,134)
	text(926,482,"合计  %d 金币" % total,23,RED if total>state.gold else GOLD,320)
	text(926,534,"余额不足" if total>state.gold else "购买后剩余  %d 金币" % (state.gold-total),17,RED if total>state.gold else DIM,320)


func _story() -> String:
	match stage:
		"recruit":
			text(62,375,"门外的两位来客",24,GOLD)
			story_line(62,428,"沈弦把边境巡路线图交到柜台。白芷放下药箱，问起伤员的情况。","公会",0)
			text(62,482,"两人申请加入公会，各自带有 50 点基础经验。",17,MINT)
			return "接见增援"
		"witch":
			text(62,375,"旧地图上的河道",24,GOLD)
			story_line(62,422,"绛叶掀开木箱，把当桌布的旧地图转了半圈。","公会",0)
			story_line(62,464,"“拿反了不怕，故意把河道画反才麻烦。这张旧图留给你们，","绛叶",1)
			story_line(62,500,"还有这包香草，饼得自己做。”","绛叶",2)
			text(62,548,"香草 ×1    ·    草药饼配方",17,MINT)
			return "收下香草与食谱"
		_:
			text(62,385,"队伍已经返会",24,GOLD)
			text(62,442,"确认休息后结算当夜派遣、工程与重伤恢复，次日开放经营。",18,PAPER)
			if g.next == Trip.RUINS: text(62,500,_briefing(),16,MINT)
			return "免费休息"


func _day_panel() -> String:
	var id: String = _roster()[mini(row,_roster().size()-1)]
	var m: Dictionary = state.member_states[id]
	var project: String = {"available":"未建造","building":"施工中 · 今晚完工","complete":"已完工"}[g.survey]
	var task := "空闲" if g.dispatch.is_empty() else "%s · 第 %d 日晚返回" % [Catalog.heroes[g.dispatch.member].label,g.dispatch.due]
	if tab not in [0,3]: text(60,191,TABS[tab],25,GOLD)
	match tab:
		0:
			text(58,369,"委托二   /   取回密封匣" if g.next==Trip.RELIC else "委托三   /   阻止遗迹异变",24,GOLD)
			var ready := _roster().any(func(member): return Guild.Members.unavailable(state,member)=="")
			text(58,411,"今天即可出发。至少 1 人，最多 4 人，料理和药剂可选。" if ready else "暂无可出勤成员，请先休息或治疗。",17,PAPER)
			text(58,453,"测绘台    " + project + "        文书派遣    " + task,16,DIM)
			if _can_review("story.rescue_archive"):
				_button("slot_1",58,473,215,"1  闻星 · 核对残符")
				_button("slot_2",281,473,215,"2  乔芽 · 核对残符")
			if _can_review("story.sealed_archive"): _button("slot_3",504,473,235,"3  拓印比对遗迹文书")
			if not Trip.ARCHIVES.keys().any(_can_review): text(58,494,_briefing(),16,MINT)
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
				CombatPanel.icon(self,k,Vector2(80,240+i*54),26,INK if k in m.equipped else MINT)
				text(315,246+i*54,"Lv.%d   %s" % [skill.level,Skills.TIPS[k]],15,DIM)
			_button("master",60,510,230,"重置技能   M")
			text(310,537,"费用 %d 金币，免费初始技能保留" % (m.level*20),16,DIM)
			return "升级预览"
		3:
			_shop()
			return "购买预览"
		4:
			Art.item(self,"item.health",605,200,118)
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
				if food: Art.item(self,food,292,211+i*49,35)
				text(332,236+i*49,desc,16,MINT if food else DIM)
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
	for i in PRODUCTS.size():
		var id: String = PRODUCTS[i]
		var x := 52+142*i
		Art.item(self,id,x,527,33)
		text(x+36,550,"%s %d" % [DATA.products[id].label,state.inventory.get(id,0)],15,DIM)


func _meal_tip(meal: String) -> String:
	if meal == "": return "不吃料理也可以出发"
	if meal == "meal.cake": return "首次属性检定 +2"
	return "前三场战斗各获 %d 护盾" % DATA.meals[meal].shield


func _equipment() -> String:
	var d := draft_party
	text(239,189,"出战 %d / 4    ·    合格 %d 人    ·    物资 %d / 8 类" % [d.team.size(),_roster().filter(func(id): return Guild.Members.unavailable(state,id)=="").size(),d.supplies.size()+Trip.box_count(state)],17,DIM)
	_button("party",59,221,238,"加入或移除   Q")
	_button("end",314,221,231,"设为队长   Space")
	_button("master",59,289,238,"料理   M    " + (DATA.meals[d.meal].label if d.meal else "无"))
	if d.meal: Art.item(self,d.meal,65,293,32)
	text(314,316,"库存 %d   ·   %s" % [state.inventory.get(d.meal,0),_meal_tip(d.meal)] if d.meal else _meal_tip(""),16,DIM)
	for i in 2:
		var item: String = Market.POTIONS[i]
		_button("slot_"+str(i+1),59,350+i*54,238,"%d   %s   ×%d" % [i+1,DATA.products[item].label,d.supplies.get(item,0)])
		Art.item(self,item,66,353+i*54,34)
		text(315,377+i*54,"公会持有 %d    ·    再按递增，最多 3 瓶后清空" % state.inventory.get(item,0),16,DIM)
	if Trip.box_count(state):
		Art.item(self,"item.sealed_box",62,451,32)
		text(105,474,"密封匣 ×1    ·    强制携带，占用 1 栏，队伍共享",16,MINT)
	var reason := Trip.validate(state,d)
	if not reason: reason = "未满编，战斗风险较高" if d.team.size()<4 else "队伍已满编，可以出发"
	text(60,509,reason,18,GOLD)
	text(60,550,_briefing(),16,DIM)
	return "出发预览"


func _can_review(story: String) -> bool:
	return Trip.ARCHIVES[story] in state.permanent_clue_ids and story not in state.applied_settlement_ids


func _briefing() -> String:
	if g.next != Trip.RUINS: return "确认出发才消耗料理并装入药剂，单人队伍自动指定队长。"
	if not state.inventory.get(Trip.BOX,0): return "白芷 · 没带回启动物，按没有装置支援的方案准备。"
	if Trip.understood(state): return "密封匣自动随队 · 装置束缚首领两轮，伤害、防御、命中和闪避减半。"
	return "陆砚 · 匣上的刻痕与遗迹插槽相合。出发时自动装入共享物资。"


func _border() -> String:
	var t: Dictionary = state.quest_states[g.next]
	var node: String = t.node
	var heading: String = {"border":"边境入口   /   旧路观察","route":"带回密封匣   /   选择返程"}.get(node,"")
	if node in Trip.MAPS: heading = Trip.MAPS[node].title
	var command := "查看部署"
	var lines := []
	match node:
		"border":
			command = "观察预览"
			var p := Trip.road_preview(state,t.team[row])
			lines = ["在路边寻找守卫留下的足迹，确认前往据点的路径。",
				"感知 %+d    专长 %+d    队长 %+d    料理 %+d    轻伤 %+d" % [p.modifier,p.specialty,p.leader,p.food,p.injury]]
		"outpost":
			lines = ["击败据点全部守卫，取回密封匣。", "一旁的断墙下有处废营地。开战后将无法调查。" if not t.has("camp") else "断墙营地已调查。"]
		"route":
			command = "正面突围"
			lines = ["乔芽 · 匣子外壳的刻痕记下来。里面是什么先别猜，送回去再对照。","正面有六敌分批追击。绕行成功直接返会，失败只打一场。"]
		"breakout": lines = ["沿山道向左突围，到金色撤离格按 F 逐人离场。", "倒地队员须先急救，重伤者转移至安全区。不必清场。"]
		"detour_normal","detour_critical": lines = ["小路被堵住了。清除伏兵，携匣直接返会。"]
		"ruins": lines = ["封印破裂，碎石从拱顶落下。清除前厅的四名短刃和萨满。"]
		"elite": lines = ["弩箭封锁了内门。击败弩猎精英即可通过，随从无需清除。"]
		"final":
			lines = ["击败遗迹吞噬者。清场可提前转段，最迟第 3、6 轮加入新敌。"]
			if t.get("box",false) and Trip.understood(state): lines.append("首领登场后，任一队员在装置四邻按 F 消耗密封匣和 1 AP。")
	if node in ["ruins","final"] and g.survey == "complete":
		lines.append("测绘 · 首领第 3 轮末首次召唤。半血以下每 2 轮 3 名，否则每 3 轮 2 名。")
	var options := node == "route" or (node == "outpost" and not t.has("camp"))
	var top := 429 - 28*lines.size() - (54 if options else 0)
	Art.vista(self,node,Rect2(32,146,745,top-146))
	Art.panel(self,Rect2(32,top,745,586-top))
	text(58,top+35,heading,23,GOLD)
	for i in lines.size(): story_line(58,top+66+i*28,lines[i],"乔芽" if node=="route" and i==0 else heading,i)
	if options:
		for i in 2:
			var option: Array = Trip.CHECKS[node][i]
			var prefix := "绕行" if node == "route" else "调查"
			_button("slot_"+str(i+3),58+i*354,431,339,"%d  %s · %s  %s DC%d" % [i+3,prefix,option[0],Trip.Check.ATTRIBUTES[option[1]],15 if node=="route" else 12])
	text(58,508,"料理 · %s" % t.effect.get("label","无"),17,DIM)
	if t.get("box",false): Art.item(self,"item.sealed_box",376,483,32)
	text(416,508,"共享物资 · %s" % ("密封匣" if t.get("box",false) else "无任务物品"),17,DIM)
	for i in 2:
		var item: String = Market.POTIONS[i]
		_button("slot_"+str(i+1),58+i*236,528,221,"%d   %s   ×%d" % [i+1,DATA.products[item].label,t.supplies.get(item,0)])
		Art.item(self,item,65+i*236,533,30)
	_button("level",530,528,221,"升级预览   U")
	_button("abandon",32,646,185,"撤离   A")
	return command


func _ending() -> String:
	var won: bool = state.quest_states[Trip.RUINS].status == "success"
	text(60,370,"普通结尾   /   未署名的委托" if won else "坏结局   /   越过山口的震动",24,GOLD)
	var lines := []
	if won:
		lines.append("吞噬者倒下，遗迹的震动暂时停止。")
		if rescue.q.flags.get("rescued",false): lines.append("获救的失踪者在公会登记了最后一份证词。")
		if Trip.understood(state): lines.append("残符和支架拓印指向同一座古代设施。")
		lines.append("假委托从何而来，档案仍留着空白。" if rescue.q.flags.get("trap",false) else "公会封存了这次行动的记录。")
	else:
		lines = ["队伍停止了这次行动。遗迹的震动越过山口，", "公会记录下撤退的时刻。调查在危机扩散前没能完成。"]
	for i in lines.size(): story_line(60,414+i*34,lines[i],"终章",i)
	text(60,561,"Demo 结束    ·    第 %d 日" % state.calendar_day,16,MINT)
	return "返回主界面"


func _records() -> void:
	buttons.clear()
	draw_rect(Rect2(0,0,1280,720),Color("071520dc"))
	draw_rect(Rect2(257,94,766,532),PANEL)
	draw_rect(Rect2(257,94,766,532),GOLD,false,1)
	text(301,150,"战役记录   /   第 %d 日" % state.calendar_day,24,GOLD)
	var lines := _clues()
	for i in lines.size(): text(302,189+i*31,lines[i],17,PAPER)
	_button("cancel",780,560,202,"关闭   Esc",true)


func _clues() -> Array:
	var lines := []
	if rescue.q.flags.get("trap",false): lines.append("两组证词相互印证，低级讨伐委托是陷阱。")
	if rescue.q.flags.get("rescued",false): lines.append("仪式遗址的失踪者已经获救。")
	if g.get("witch",false): lines.append("绛叶指出，旧图上的河道被人故意画反。")
	for story in Trip.ARCHIVES:
		if Trip.ARCHIVES[story] not in state.permanent_clue_ids: continue
		var first: bool = story == "story.rescue_archive"
		var result := "仪式残符" if first else "空支架拓印"
		if story in state.applied_settlement_ids:
			result += " · 反向刻痕指向古代设施。" if first else " · 密封匣可启动遗迹装置。"
		else: result += " · 已收录，尚未核对。"
		lines.append(result)
	if Trip.RELIC not in state.quest_states: return lines
	var relic: Dictionary = state.quest_states[Trip.RELIC]
	if relic.status == "success": lines.append("委托二完成，密封匣已登记交接。")
	elif relic.status in ["failure","withdrawn"]: lines.append("委托二结束，未带回密封匣。")
	for node in Trip.MAPS:
		var map: EncounterDefinition = Trip.MAPS[node]
		if map.encounter_id + ".victory" in state.applied_settlement_ids:
			lines.append("%s · 参战成员各获 %d 经验" % [map.title,map.experience])
	return lines
