@tool
extends RefCounted

const Members = preload("res://scripts/domain/guild_members.gd")
const Economy = preload("res://scripts/domain/guild_economy.gd")
const Check = preload("res://scripts/domain/attribute_check.gd")
const DATA = Economy.DATA
const RELIC := "quest.relic_02"
const RUINS := "quest.ruins_03"


static func empty_draft() -> Dictionary:
	return {"team":[],"leader":"","meal":"","supplies":{}}


static func valid_draft(d: Variant) -> bool:
	if not d is Dictionary or not d.get("team") is Array or not d.get("leader") is String: return false
	if not d.get("supplies") is Dictionary or not d.get("meal") is String: return false
	if d.meal != "" and d.meal not in DATA.meals: return false
	for id in d.team:
		if not id is String: return false
	for item in d.supplies:
		var n: Variant = d.supplies[item]
		if item not in Economy.POTIONS or not (n is int or n is float) or n != int(n): return false
	return true


static func validate(s: CampaignState, d: Dictionary) -> String:
	if not valid_draft(d): return "整备数据不完整"
	if d.team.is_empty() or d.team.size() > 4: return "请选 1 至 4 人出发"
	for id in d.team:
		if not id is String or d.team.count(id) != 1: return "队伍成员重复或无效"
		var error := Members.unavailable(s,id)
		if error != "": return error
	if d.get("leader","") not in d.team: return "请指定队内成员为队长"
	if not d.get("supplies") is Dictionary or d.supplies.size() > 8: return "最多携带 8 类物资"
	for item in d.supplies:
		var n: Variant = d.supplies[item]
		if item not in Economy.POTIONS or not (n is int or n is float) or n != int(n) or n <= 0: return "物资种类或数量无效"
		if n > DATA.products[item].limit: return "每种药剂最多装入 3 瓶"
		if n > s.inventory.get(item,0): return "药剂库存不足"
	if d.get("meal", "") != "" and (d.meal not in DATA.meals or s.inventory.get(d.meal,0) < 1): return "所选料理库存不足"
	return ""


static func depart(s: CampaignState, d: Dictionary) -> String:
	var g := s.guild
	if not g.witch or g.last_departure == s.calendar_day: return "今天不能再次出发"
	if s.quest_states.get(g.next,{}).get("status") != "available": return "主线尚未开放"
	var error := validate(s,d)
	if error != "": return error
	var trip := {"team":d.team.duplicate(),"leader":d.leader,"meal":d.meal,"supplies":d.supplies.duplicate()}
	trip.status = "active"
	trip.node = "border" if g.next == RELIC else "ruins"
	trip.day = s.calendar_day
	trip.loot = {}
	trip.effect = {}
	if d.meal != "":
		Economy.add(s,d.meal,-1)
		trip.effect = DATA.meals[d.meal].duplicate()
	for item in d.supplies: Economy.add(s,item,-d.supplies[item])
	s.quest_states[g.next] = trip
	g.phase = "away"
	g.last_departure = s.calendar_day
	g.detail = "%s带队，%d 人出发%s" % [Members.Catalog.heroes[d.leader].label,d.team.size()," · 未满编，战斗风险较高" if d.team.size()<4 else ""]
	g.extra = "料理 · " + trip.effect.get("label","不使用") + "    药剂 · 生命 %d / 魔力 %d" % [d.supplies.get("item.health",0),d.supplies.get("item.mana",0)]
	return ""


static func road_preview(s: CampaignState, id: String) -> Dictionary:
	var t: Dictionary = s.quest_states[s.guild.next]
	if t.get("node") != "border" or id not in t.team or Members.unavailable(s,id) != "": return {}
	var p := Check.preview(s,id,["旧路观察",1,"track"],10)
	p.leader = int(t.leader == id and id == "char.ranger")
	p.food = int(t.effect.get("bonus",0))
	p.bonus += p.food + p.leader
	return p


static func observe(s: CampaignState, id: String, preview: bool) -> String:
	var t: Dictionary = s.quest_states[RELIC]
	var p := road_preview(s,id)
	if p.is_empty(): return "该成员或观察点不可用"
	s.guild.detail = "%s 观察旧路 · 感知 1d20 %+d / DC 10" % [Members.Catalog.heroes[id].label,p.bonus]
	s.guild.extra = "失败损失 4 生命，最低保留 1。自然 1 改为轻伤。"
	if preview: return ""
	var result := Check.roll(s,p,"explore.relic_02")
	if result.is_empty(): return "检定随机状态无效"
	t.effect.erase("bonus")
	t.observation = result
	t.node = "outpost"
	var m: Dictionary = s.member_states[id]
	if result.success:
		m.experience += 5
		t.loot["item.grain"] = 1
		s.guild.extra = "发现安全道路，经验 +5，临时谷物 +1。"
		if result.die == 20: s.guild.extra += "还找到一处落脚点。"
	elif result.die == 1:
		m.injury = 1
		m.hp = mini(m.hp,CharacterProgression.max_hp(id,m))
		s.guild.extra = "大失败，受轻伤。仍找到据点入口。"
	else:
		var loss := mini(4,m.hp-1)
		m.hp -= loss
		s.guild.extra = "失足，生命 −%d。仍找到据点入口。" % loss
	s.guild.detail = "%s 观察旧路 · %d %+d = %d / 10" % [Members.Catalog.heroes[id].label,result.die,result.bonus,result.total]
	return ""


static func drink(s: CampaignState, id: String, item: String) -> String:
	var t: Dictionary = s.quest_states[s.guild.next]
	if id not in t.team or Members.unavailable(s,id) != "": return "请选择可行动的队员"
	if item not in Economy.POTIONS or t.supplies.get(item,0)<1: return "没有携带该药剂"
	var m: Dictionary = s.member_states[id]
	var info: Dictionary = DATA.products[item]
	var cap := CharacterProgression.max_hp(id,m) if info.field == "hp" else CharacterProgression.max_mp(id,m.level)
	var gain := mini(info.amount,cap-m[info.field])
	if gain <= 0: return "资源已满，不消耗药剂"
	m[info.field] += gain
	t.supplies[item] -= 1
	s.guild.detail = "%s 使用%s，恢复 %d，剩余 %d 瓶" % [Members.Catalog.heroes[id].label,info.label,gain,t.supplies[item]]
	return ""


static func withdraw(s: CampaignState) -> String:
	var g := s.guild
	if g.next != RELIC: return "该委托不能返回公会"
	var t: Dictionary = s.quest_states[RELIC]
	if t.status != "active": return "委托已关闭"
	for item in t.supplies: Economy.add(s,item,t.supplies[item])
	t.status = "withdrawn"
	t.supplies = {}
	t.effect = {}
	t.loot = {}
	Members.refill(s)
	s.applied_settlement_ids.append(RELIC + ".closed")
	g.next = RUINS
	s.quest_states[RUINS] = {"status":"available"}
	g.phase = "night"
	g.detail = "撤离委托二，保留已得经验，未用药剂返库。"
	g.extra = "放弃临时战利品，未取得密封匣。委托三开放。"
	return ""
