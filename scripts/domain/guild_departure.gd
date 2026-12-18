@tool
extends RefCounted

const Members = preload("res://scripts/domain/guild_members.gd")
const Economy = preload("res://scripts/domain/guild_economy.gd")
const Check = preload("res://scripts/domain/attribute_check.gd")
const DATA = Economy.DATA
const RELIC := "quest.relic_02"
const RUINS := "quest.ruins_03"
const BOX := "item.sealed_box"
const ARCHIVES := {"story.rescue_archive":"clue.rescue_ritual", "story.sealed_archive":"clue.sealed_resonance"}
const MAPS := {
	"outpost":preload("res://data/encounters/guard.tres"),
	"breakout":preload("res://data/encounters/breakout.tres"),
	"detour_normal":preload("res://data/encounters/detour_normal.tres"),
	"detour_critical":preload("res://data/encounters/detour_critical.tres"),
	"ruins":preload("res://data/encounters/elimination.tres"),
	"elite":preload("res://data/encounters/elite.tres"),
	"final":preload("res://data/encounters/final.tres")}
const CHECKS := {"outpost":[["辨识符号",3,"symbol"],["拆解支架",2,"lock"]],
	"route":[["穿越碎坡",2,"agility"],["追踪小径",1,"track"]]}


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


static func box_count(s: CampaignState) -> int:
	return int(s.inventory.get(BOX,0)) if s.guild.get("next") == RUINS else 0


static func validate(s: CampaignState, d: Dictionary) -> String:
	if not valid_draft(d): return "整备数据不完整"
	if d.team.is_empty() or d.team.size() > 4: return "请选 1 至 4 人出发"
	for id in d.team:
		if not id is String or d.team.count(id) != 1: return "队伍成员重复或无效"
		var error := Members.unavailable(s,id)
		if error != "": return error
	if d.get("leader","") not in d.team: return "请指定队内成员为队长"
	if box_count(s) > 1: return "密封匣最多携带 1 件"
	if d.supplies.size() + box_count(s) > 8: return "最多携带 8 类物资"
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
	trip.box = box_count(s) == 1
	if trip.box: s.inventory.erase(BOX)
	trip.downed = []
	trip.rewards = {}
	s.quest_states[g.next] = trip
	g.phase = "away"
	g.last_departure = s.calendar_day
	g.detail = "%s带队，%d 人出发%s" % [Members.Catalog.heroes[d.leader].label,d.team.size()," · 未满编，战斗风险较高" if d.team.size()<4 else ""]
	g.extra = "料理 · " + trip.effect.get("label","不使用") + "    药剂 · 生命 %d / 魔力 %d" % [d.supplies.get("item.health",0),d.supplies.get("item.mana",0)]
	if trip.box: g.extra += " · 密封匣随队共享"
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


static func archive(s: CampaignState, story: String, witness: String) -> String:
	if story not in ARCHIVES or ARCHIVES[story] not in s.permanent_clue_ids: return "没有可核对的记录"
	if story in s.applied_settlement_ids: return "已完成核对"
	if story == "story.rescue_archive":
		if witness not in ["char.mage","char.rogue"]: return "请找闻星或乔芽核对地图"
		s.guild.detail = Members.Catalog.heroes[witness].label + " · 残符和假委托地图都刻反了。"
		s.guild.extra = "制图者知道古代设施的位置。谁发的委托，还查不出来。"
	else:
		s.guild.detail = "闻星 · 拓印和遗迹文书里的插槽吻合。"
		s.guild.extra = "密封匣能启动束缚装置。里面是什么，文书没说。"
	s.applied_settlement_ids.append(story)
	return ""


static func understood(s: CampaignState) -> bool:
	for story in ARCHIVES:
		if story not in s.applied_settlement_ids: return false
	return true


static func explore(s: CampaignState, id: String, method: int, preview: bool) -> String:
	var t: Dictionary = s.quest_states[s.guild.next]
	if t.node not in CHECKS or method not in [0,1] or id not in t.team: return "当前无法检定"
	if Members.unavailable(s,id) != "": return "请选择可行动的队员"
	var camp: bool = t.node == "outpost"
	if camp and t.has("camp"): return "断墙营地已调查"
	var p := Check.preview(s,id,CHECKS[t.node][method],12 if camp else 15)
	if id == t.leader and ((id == "char.ranger" and p.action == "track") or (id == "char.mage" and p.action == "symbol")):
		p.bonus += 1
	s.guild.detail = "%s · %s  %s  1d20 %+d / DC %d" % [Members.Catalog.heroes[id].label,p.label,p.attribute,p.bonus,p.dc]
	s.guild.extra = "仅能尝试一次，失败仍可进攻据点。" if camp else "成功直接返会。失败遭伏击，自然 1 遇精英。"
	if preview: return ""
	var r := Check.roll(s,p,"explore.relic_02")
	if r.is_empty(): return "检定随机状态无效"
	t["camp" if camp else "detour"] = r
	s.guild.detail = "%s  %d %+d / %d · %s" % [p.label,r.die,p.bonus,p.dc,"成功，经验 +5" if r.success else "失败"]
	if r.success: s.member_states[id].experience += 5
	if camp:
		if r.success: s.permanent_clue_ids.append(ARCHIVES["story.sealed_archive"])
		s.guild.extra = "收录空支架拓印，返会后可核对。" if r.success else "风沙磨平了刻痕。继续前往守卫据点。"
		if r.die == 20: s.guild.extra += "凹槽留着金属划痕。"
	elif r.success:
		var note: String = s.guild.detail
		if r.die == 20: note += "，发现隐蔽山径"
		return settle(s,"success",note)
	else:
		t.node = "detour_critical" if r.die == 1 else "detour_normal"
		s.guild.extra = "精英截断了去路！" if r.die == 1 else "前方有埋伏。战胜后直接返程。"
	return ""


static func settle(s: CampaignState, result: String, note := "") -> String:
	var g := s.guild
	var t: Dictionary = s.quest_states[g.next]
	var won := result == "success"
	var relic: bool = g.next == RELIC
	if t.status != "active" or g.phase != "away": return "委托已关闭"
	if result not in ["failure","withdrawn","success"]: return "未知委托结果"
	if won:
		var detour: bool = relic and t.node == "route" and t.get("detour",{}).get("success",false)
		var last := ["breakout","detour_normal","detour_critical"] if relic else ["final"]
		if not detour and (t.node not in last or MAPS[t.node].encounter_id+".victory" not in s.applied_settlement_ids):
			return "尚未达成委托目标"
	if won and relic and not t.get("box",false): return "未携带密封匣"
	var gold := (55 if relic else 80) if won else 0
	if not s.apply_gold_change_once(g.next+".closed",gold).applied: return "委托已结算"
	for item in t.supplies: Economy.add(s,item,t.supplies[item])
	if won:
		for item in t.loot: Economy.add(s,item,t.loot[item])
		if relic or t.get("box",false): Economy.add(s,BOX,1)
		if relic:
			for id in t.team: s.member_states[id].experience += 20
	else:
		t.lost = t.loot.duplicate()
		t.lost_box = t.get("box",false)
	t.status = result
	t.box = false
	t.supplies = {}
	t.effect = {}
	t.loot = {}
	for id in s.member_states:
		var m: Dictionary = s.member_states[id]
		if id in t.get("downed",[]): m.injury = maxi(1,m.injury)
		m.erase("weak")
		m.erase("fatigue")
	Members.refill(s)
	g.detail = note if won else "委托关闭，保留经验和已记线索，未用药剂返库。"
	if relic:
		g.next = RUINS
		s.quest_states[RUINS] = {"status":"available"}
		g.phase = "night"
		g.extra = "密封匣入库 · 金币 +55，全队经验 +20" if won else "失去临时谷物 ×%d，未带回密封匣。委托三开放。" % t.lost.get("item.grain",0)
	else:
		g.phase = "ending"
		g.extra = "异变暂止 · 金币 +80" if won else "遗迹异变扩散，未取得通关奖励。"
	return ""
