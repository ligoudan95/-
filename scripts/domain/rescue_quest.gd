@tool
extends RefCounted

const Definition = preload("res://data/quests/rescue_01.tres")
const Check = preload("res://scripts/domain/attribute_check.gd")
const Fight = preload("res://scripts/domain/rescue_battle.gd")
const MAPS := {"opening": BattleService.OPENING, "shelter": preload("res://data/encounters/shelter.tres"),
	"ritual": preload("res://data/encounters/ritual.tres")}
const RECRUITS := ["char.ranger", "char.priest"]
const KEY := "quest.rescue_01"
const SETTLEMENT := "quest.rescue_01.closed"
var state: CampaignState
var battle: Fight
var q: Dictionary:
	get: return state.quest_states[KEY]


func _init() -> void:
	state = CampaignState.create_new()
	for id in Definition.required_character_ids: state.member_states[id] = CharacterProgression.create(id)
	state.quest_states[KEY] = {"node":String(Definition.start_node_id), "status":"active",
		"route":[String(Definition.start_node_id)], "party":Array(Definition.required_character_ids).duplicate(),
		"results":{}, "reports":{}, "rewards":{}, "flags":{}, "loot":0, "lost":0, "downed":[], "report":[]}


func eligible() -> Array:
	return q.party.filter(func(id): return state.member_states[id].injury < 2 and state.member_states[id].hp > 0)


func _advance(outcome: String) -> void:
	for edge in Definition.transitions:
		if edge.from == q.node and outcome in edge.on:
			if outcome != "skip": q.reports[q.node] = q.report.duplicate()
			q.node = edge.to
			q.route.append(q.node)
			return
	assert(false, "缺少结果边 %s / %s" % [q.node,outcome])


func _award(id: String, actors: Array, xp: int) -> void:
	if id in state.applied_settlement_ids: return
	for actor in actors: state.member_states[actor].experience += xp
	q.rewards[id] = {"actors":actors.duplicate(), "xp":xp}
	state.applied_settlement_ids.append(id)


func preview_event(node: String, id: String, index: int) -> Dictionary:
	if battle or node != q.node or not Definition.events.has(node) or id not in eligible(): return {}
	if q.status != ("success" if node == "site" else "active"): return {}
	var event: Dictionary = Definition.events[node]
	if index < 0 or index >= event.methods.size() or event.id in q.results: return {}
	if node == "testimony" and index == 1 and not q.flags.has("first"): return {}
	return Check.preview(state, id, event.methods[index], event.dc)


func investigate(node: String, id: String, index: int) -> bool:
	var plan := preview_event(node,id,index)
	if plan.is_empty(): return false
	var result := Check.roll(state,plan)
	if result.is_empty(): return false
	var event: Dictionary = Definition.events[node]
	q.results[event.id] = result
	var member: Dictionary = state.member_states[id]
	var summary: String = event.success if result.success else event.failure
	if result.success: _award(event.id,[id],event.xp)
	match node:
		"camp":
			q.flags.first = true
			q.flags.observation = result.success
			if result.success: q.loot += 1
		"valley":
			q.flags.shortcut = result.success
			if result.outcome == "failure":
				# A crossing must leave the last party member able to continue.
				var loss := mini(4, member.hp - 1)
				member.hp -= loss
				summary += "生命 −%d。" % loss
			elif result.outcome == "fumble":
				member.injury = 1
				member.hp = mini(member.hp, CharacterProgression.max_hp(id,member))
				summary = "被碎石划伤，轻伤。生命上限降至 80%，探索检定 −2。"
		"testimony":
			q.flags.trap = true
			_recruit()
		"site":
			if result.success and not state.permanent_clue_ids.has(event.clue):
				state.permanent_clue_ids.append(event.clue)
	var grade: String = {"critical":"大成功", "success":"成功", "failure":"失败", "fumble":"大失败"}[result.outcome]
	q.report = ["%s · %s  %d %+d = %d / DC %d   %s%s" % [CharacterProgression.CATALOG.heroes[id].label,
		result.label,result.die,result.bonus,result.total,result.dc,grade,"  经验 +%d" % event.xp if result.success else ""],summary]
	if result.outcome == "critical": q.report.append(event.critical)
	if node == "camp": q.report.append("幸存者说，委托写着清剿小怪，可路标把我们引进了包围圈。")
	_advance(result.outcome)
	return true


func _recruit() -> void:
	for id in RECRUITS:
		if state.member_states.has(id): continue
		state.member_states[id] = CharacterProgression.create(id)
		state.applied_settlement_ids.append("join." + id)


func reinforce(id: String) -> bool:
	if battle or q.node != "reinforce" or id not in RECRUITS or id in q.party: return false
	q.party.append(id)
	q.report = ["%s加入关底小队，另一名增援留守公会。" % CharacterProgression.CATALOG.heroes[id].label]
	_advance("joined")
	return true


func deploy(node: String) -> bool:
	if battle or q.status != "active" or node != q.node or not MAPS.has(node) or eligible().is_empty(): return false
	# Keep the entire pre-battle campaign intact until victory or confirmed defeat.
	battle = Fight.new(CampaignState.from_dictionary(state.to_dictionary()), MAPS[node], eligible())
	return true


func cancel_deployment() -> bool:
	if not battle or battle.phase != "deployment": return false
	battle = null
	return true


func retry() -> bool:
	if not battle or battle.phase != "defeat" or q.status != "active": return false
	state.completed_tutorial_ids = battle.campaign.completed_tutorial_ids.duplicate()
	battle = null
	return deploy(q.node)


func _record_battle() -> void:
	state.random_streams = battle.campaign.random_streams.duplicate(true)
	state.completed_tutorial_ids = battle.campaign.completed_tutorial_ids.duplicate()
	var deployed := []
	for u in battle.units.values():
		if u.enemy: continue
		deployed.append(u.id)
		var m: Dictionary = state.member_states[u.id]
		if u.downs and u.id not in q.downed: q.downed.append(u.id)
		m.mp = u.mp
		m.hp = u.hp
		m.weak = u.weak
		m.fatigue = mini(1,u.fatigue)
		if u.retired: m.injury = 2
		elif u.hp <= 0 and battle.phase == "victory":
			m.hp = 1
			m.weak = 2
	if battle.phase == "victory":
		_award(battle.encounter.encounter_id + ".victory",deployed,battle.encounter.experience)
		q.report = ["战斗胜利 · 参战成员各获 %d 经验" % battle.encounter.experience]
	if q.node == "ritual":
		q.flags.early = battle.freed
		q.flags.rescued = battle.freed or battle.phase == "victory"
		q.cage_checks = battle.checks.duplicate(true)
	battle = null


func finish_victory() -> bool:
	if not battle or battle.phase != "victory" or q.status != "active": return false
	_record_battle()
	if q.node == "shelter": q.flags.second = true
	if q.node == "ritual":
		q.report.append("失踪者已提前撤至安全点。" if q.flags.early else "首领倒下，囚笼解除。失踪者获救。")
		_settle("success")
	_advance("victory")
	return true


func abandon() -> bool:
	if q.status != "active" or (battle and battle.phase != "defeat"): return false
	var status := "failure" if battle else "withdrawn"
	if battle: _record_battle()
	q.report = ["已保留之前获得的经验，未取得委托完成奖励。"]
	_settle(status)
	q.node = "guild"
	q.route.append(q.node)
	return true


func _settle(status: String) -> void:
	var won := status == "success"
	var reward := Definition.completion
	if not state.apply_gold_change_once(SETTLEMENT, reward.gold if won else 0).applied: return
	q.status = status
	if won:
		_award(KEY + ".completion", q.party, reward.xp)
		q.report.append("委托完成 · 金币 +%d，出发与增援成员各获 %d 经验" % [reward.gold,reward.xp])
		if q.loot: state.inventory["item.root"] = state.inventory.get("item.root",0) + q.loot
	else:
		q.lost = q.loot
	q.loot = 0
	for id in state.member_states:
		var m: Dictionary = state.member_states[id]
		if id in q.downed: m.injury = maxi(m.injury,1)
		m.hp = CharacterProgression.max_hp(id,m)
		m.mp = CharacterProgression.max_mp(id,m.level)
		m.erase("fatigue")
		m.erase("weak")
	state.quest_states[reward.next] = {"status":"available"}


func return_home() -> bool:
	if q.node != "site" or q.status != "success": return false
	_advance("skip")
	return true


func join_at_guild() -> bool:
	if q.node != "guild" or state.member_states.has(RECRUITS[0]): return false
	_recruit()
	q.flags.late = true
	q.report = ["沈弦带着沿途的消息赶到。白芷放下药箱，请求留下照顾伤员。", "两人正式入会，各获 50 点基础经验。"]
	return true
