@tool
extends RefCounted

const Economy = preload("res://scripts/domain/guild_economy.gd")
const Members = preload("res://scripts/domain/guild_members.gd")
const Departure = preload("res://scripts/domain/guild_departure.gd")
const Rescue = preload("res://scripts/domain/rescue_quest.gd")
const DATA = Economy.DATA


static func initial() -> Dictionary:
	var stock := {}
	for item in Economy.INGREDIENTS: stock[item] = DATA.products[item].stock
	return {"phase":"night", "next":Departure.RELIC, "witch":false, "last_departure":1,
		"stock":stock, "prices":{}, "recipes":{"item.grain+item.root":"meal.stew"},
		"kitchen":1, "workshop":1, "survey":"available", "dispatch":{}, "history":[],
		"detail":"", "extra":"", "revision":0}


static func phase(s: CampaignState) -> String:
	if s.quest_states.get(Rescue.KEY,{}).get("node") != "guild": return "rescue"
	return s.guild.get("phase","night")


# The same rules run on a detached copy for quotes and commits. Unknown rolls
# are drawn only at commit. No partial debits reach the live campaign.
static func plan(state: CampaignState, action: String, args := {}) -> Dictionary:
	var copy := CampaignState.from_dictionary(state.to_dictionary())
	var error := _apply(copy,action,args,true)
	if error != "": return {"ok":false,"message":error}
	return {"ok":true, "action":action, "args":args.duplicate(true),"instance":state.get_instance_id(),
		"day":state.calendar_day,"revision":int(state.guild.get("revision",0)),
		"before":state.gold, "after":copy.gold,"detail":copy.guild.detail,"extra":copy.guild.extra}


static func confirm(state: CampaignState, quote: Dictionary) -> Dictionary:
	if not quote.get("ok",false) or not quote.get("action") is String or not quote.get("args") is Dictionary: return {"ok":false,"message":"请重新预览"}
	var action: String = quote.action
	var current := plan(state,action,quote.args)
	if not current.ok: return current
	if not current.recursive_equal(quote,12): return {"ok":false,"message":"状态已变化，请重新预览"}
	var copy := CampaignState.from_dictionary(state.to_dictionary())
	var error := _apply(copy,action,quote.args,false)
	if error != "": return {"ok":false,"message":error}
	var g := copy.guild
	g.revision = int(g.revision)+1
	var receipt: Dictionary = g.get("receipt",{})
	receipt.merge({"id":"guild.%d" % g.revision,"day":state.calendar_day,"source":action,
		"delta":copy.gold-state.gold,"result":g.detail,"extra":g.extra,"args":quote.args.duplicate(true)})
	g.history.append(receipt)
	g.erase("receipt")
	return {"ok":true,"state":copy,"message":g.detail}


static func _apply(s: CampaignState, action: String, args: Dictionary, preview: bool) -> String:
	var stage := phase(s)
	if stage == "rescue": return "请先完成搜救委托并返会"
	if s.guild.is_empty(): s.guild = initial()
	var g := s.guild
	g.extra = ""
	if action == "rest" and stage in ["night","day"]: return _rest(s)
	if action == "recruit" and stage == "recruit":
		var rescue := Rescue.new()
		rescue.state = s
		if not rescue.join_at_guild(): return "增援已经入会"
		g.phase = "witch"
		g.detail = "沈弦与白芷入会，各获 50 点基础经验。"
		return ""
	if action == "witch" and stage == "witch" and not g.witch:
		g.witch = true
		g.phase = "day"
		Economy.add(s,"item.herb",1)
		g.recipes.merge(DATA.recipes)
		g.detail = "收到绛叶的香草 ×1，学会草药饼。"
		return ""
	if not args.get("id","") is String: return "成员或商品编号无效"
	var id: String = args.get("id","")
	if not args.get("node",0) is int or not args.get("item","") is String: return "操作参数无效"
	if stage == "away":
		var t: Dictionary = s.quest_states[g.next]
		if t.status != "active": return "委托已关闭"
		match action:
			"explore": return Departure.explore(s,id,args.get("node",0),preview)
			"breakout":
				if t.node != "route" or not t.get("box",false): return "无法突围"
				t.node = "breakout"
				g.detail = "正面突围 · 携匣逐人撤离，不必清场。"
				g.extra = "六敌分批赶来，倒地者须先急救。确认后无法改道。"
				return ""
			"upgrade":
				if id not in t.team or Members.unavailable(s,id) != "": return "请选择可行动的队员"
				return Members.service(s,action,id,0)
			"observe":
				if g.next != Departure.RELIC: return "当前位置没有旧路"
				return Departure.observe(s,id,preview)
			"drink": return Departure.drink(s,id,args.get("item",""))
			"withdraw": return Departure.settle(s,"withdrawn")
	if stage != "day": return "请先休息并完成次日必要剧情"
	match action:
		"archive": return Departure.archive(s,args.get("item",""),id)
		"treat","reset","upgrade","skill": return Members.service(s,action,id,args.get("node",0))
		"buy":
			if not args.get("count") is int: return "数量须为正整数"
			return Economy.buy(s,id,args.count)
		"craft": return Economy.make(s,DATA.workshop.inputs,false,preview)
		"cook":
			if not args.get("items") is Array: return "请先选择食材"
			return Economy.make(s,args.items,true,preview)
		"depart": return Departure.depart(s,args)
		"build":
			if g.survey != "available": return "测绘台已开工或完工"
			if s.gold < DATA.survey.price: return "建设需要 60 金币"
			s.gold -= DATA.survey.price
			g.survey = "building"
			g.due = s.calendar_day + DATA.survey.nights - 1
			g.detail = "建造遗迹测绘台，第 %d 日夜晚完工。" % g.due
		"dispatch":
			if args.size() != 1 or not args.has("id"): return "请选择恰好一名成员"
			if not g.dispatch.is_empty(): return "已有一份派遣正在进行"
			var reason := Members.unavailable(s,id)
			if reason != "": return reason
			g.dispatch = {"id":"dispatch.courier.%d" % s.calendar_day, "definition":DATA.courier.id,
				"member":id,"day":s.calendar_day,"due":s.calendar_day,"status":"active"}
			g.detail = "%s递送文书，今晚返回，收入 20 金币。" % Members.Catalog.heroes[id].label
			g.extra = "派遣期间无法加入出发队伍。"
		_: return "该操作当前不可用"
	return ""


static func _rest(s: CampaignState) -> String:
	var g := s.guild
	var day := s.calendar_day
	var key := "guild.night.%d" % day
	if s.applied_settlement_ids.has(key): return "本夜已经结算"
	var changes := Members.recover(s)
	var notes := []
	if g.dispatch.get("due") == day:
		var task: Dictionary = g.dispatch
		if not s.apply_gold_change_once(task.id,DATA.courier.gold).applied: return "派遣已结算"
		task.status = "done"
		task.reward = DATA.courier.gold
		g.receipt = {"dispatch":task}
		g.dispatch = {}
		Members.refill(s)
		notes.append(Members.Catalog.heroes[task.member].label + "返回 +20 金币")
	if g.survey == "building" and g.due == day:
		g.survey = "complete"
		notes.append("测绘台完工")
	if Economy.replenish(g,day+1): notes.append("食材补货")
	s.calendar_day += 1
	s.applied_settlement_ids.append(key)
	g.phase = "day" if g.witch else "witch"
	if not s.member_states.has(Rescue.RECRUITS[0]): g.phase = "recruit"
	g.detail = "第 %d 日 → 第 %d 日  %s" % [day,day+1," · ".join(notes)]
	g.extra = "  ".join(changes) if changes else "本夜没有重伤成员需要休养。"
	return ""


static func valid_state(s: CampaignState) -> bool:
	var g := s.guild
	if g.is_empty(): return true
	if phase(s) not in ["night","recruit","witch","day","away","ending"]: return false
	if not g.get("witch") is bool or not g.get("recipes") is Dictionary or not g.get("prices") is Dictionary: return false
	if g.get("survey") not in ["available","building","complete"]: return false
	if g.survey == "building" and g.get("due") != s.calendar_day: return false
	if g.witch != (g.phase in ["night","day","away","ending"]): return false
	for id in Members.Catalog.heroes:
		if id in Rescue.RECRUITS and g.phase == "recruit":
			if id in s.member_states: return false
			continue
		if not s.member_states.has(id): return false
		var m: Dictionary = s.member_states[id]
		if m.injury not in [0,1,2] or m.get("nights",0) < 0 or m.get("nights",0) >= 3: return false
	if g.get("next") not in [Departure.RELIC, Departure.RUINS]: return false
	if not g.get("stock") is Dictionary or not g.get("dispatch") is Dictionary: return false
	if not g.get("history") is Array or g.history.size() != g.get("revision"): return false
	if g.phase in ["day","away"] and (not g.witch or s.member_states.size()!=5): return false
	for item in Economy.INGREDIENTS:
		if g.stock.get(item,-1)<0 or g.stock[item]>DATA.products[item].stock: return false
	if not g.dispatch.is_empty():
		if g.dispatch.get("member") not in s.member_states or g.dispatch.get("due") != s.calendar_day: return false
	if g.phase == "ending":
		return g.next == Departure.RUINS and Departure.RUINS+".closed" in s.applied_settlement_ids and s.quest_states.get(g.next,{}).get("status") in ["success","withdrawn","failure"]
	if g.phase == "away":
		var trip: Dictionary = s.quest_states.get(g.next,{})
		if not Departure.valid_draft(trip) or trip.team.is_empty() or trip.team.size()>4 or trip.leader not in trip.team: return false
		if not trip.get("effect") is Dictionary or not trip.get("loot") is Dictionary: return false
		if trip.get("node") not in (["border","outpost","route","breakout","detour_normal","detour_critical"] if g.next == Departure.RELIC else ["ruins","elite","final"]): return false
		if g.next == Departure.RELIC and trip.get("box",false) != (trip.node not in ["border","outpost"]): return false
		if not trip.team.any(func(id): return Members.unavailable(s,id) == ""): return false
		for item in trip.supplies:
			if trip.supplies[item] < 0 or trip.supplies[item] > DATA.products[item].limit: return false
		for id in trip.team:
			if trip.team.count(id) != 1 or id not in s.member_states or g.dispatch.get("member") == id: return false
		return trip.get("status") == "active" and trip.day == s.calendar_day
	return s.quest_states.get(g.next,{}).get("status") == "available"
