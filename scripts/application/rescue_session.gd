@tool
extends "res://scripts/domain/rescue_quest.gd"

const SAVE_KEY := "snapshot.rescue_01"
const VERSION := 1
const Guild = preload("res://scripts/domain/guild_service.gd")
const Trip = Guild.Departure
var preparation := Guild.Departure.empty_draft()
var notes := preload("res://scripts/application/field_notes.gd").new()
var saves: CampaignSaveService
var automatic: CampaignSaveService


func _init(root := "user://p4") -> void:
	super()
	saves = CampaignSaveService.new(root + "/manual")
	automatic = CampaignSaveService.new(root + "/auto")


func commit_guild(quote: Dictionary) -> Dictionary:
	if battle: return {"ok":false,"message":"请先退出战斗"}
	var result := Guild.confirm(state,quote)
	if not result.ok: return result
	state = result.state
	if quote.action == "upgrade": notes.complete("growth")
	if quote.action == "drink": notes.complete("potion")
	if quote.action in ["breakout","depart","explore","observe","archive","withdraw"]:
		notes.record("选择",result.message)
	if quote.action == "depart": preparation = Guild.Departure.empty_draft()
	return result


# The persisted campaign is the checkpoint. Current combat is rebuilt separately.
func save_slot(slot: int) -> Dictionary:
	var copy := CampaignState.from_dictionary(state.to_dictionary())
	var record := {"version":VERSION,"phase":"map","notes":notes.snapshot()}
	if Guild.phase(state) == "day": record.preparation = preparation.duplicate(true)
	if battle:
		if battle.phase == "victory": return {"ok":false}
		record.phase = battle.phase
		record.actions = battle.journal.duplicate(true)
		record.combat = _combat_hash(battle)
	copy.quest_states[SAVE_KEY] = record
	record.digest = _digest(copy)
	return _store(slot).save_campaign(copy,maxi(1,slot),_valid)


func load_slot(slot: int) -> Dictionary:
	var result := _store(slot).load_campaign(maxi(1,slot),_valid)
	if not result.ok: return result
	var candidate = _restore(result.state)
	if candidate == null: return {"ok":false}
	notes = candidate.notes
	state = candidate.state
	preparation = candidate.preparation
	battle = candidate.battle
	return result


func _store(slot: int) -> CampaignSaveService:
	return automatic if slot == 0 else saves


static func _digest(copy: CampaignState) -> String:
	var data := copy.to_dictionary()
	data.quest_states[SAVE_KEY].erase("digest")
	# Normalize integers to the same representation Godot reads back from JSON.
	return JSON.stringify(JSON.parse_string(JSON.stringify(data))).sha256_text()


static func _combat_hash(b: Fight) -> String:
	var snapshot := [BattleSession._exercise_digest(b),b.freed,b.attempted,b.delayed,
		b.checks,b.campaign.completed_tutorial_ids]
	if not b.encounter.starts.is_empty():
		snapshot.append([b.wave,b.bound_until,b.escaped,b.trip])
		return JSON.stringify(JSON.parse_string(JSON.stringify(snapshot))).sha256_text()
	return JSON.stringify(snapshot).sha256_text()


func _valid(copy: CampaignState) -> bool:
	return _restore(copy) != null


func _restore(copy: CampaignState):
	var record: Dictionary = copy.quest_states.get(SAVE_KEY,{})
	if record.get("version") != VERSION or record.get("digest") != _digest(copy): return null
	var data: Dictionary = copy.quest_states.get(KEY,{})
	if data.get("node","") not in Definition.node_ids: return null
	if (data.status == "active") == copy.applied_settlement_ids.has(SETTLEMENT): return null
	var candidate = get_script().new()
	if not record.get("notes",{}) is Dictionary or not candidate.notes.restore(record.get("notes",{})): return null
	candidate.state = CampaignState.from_dictionary(copy.to_dictionary())
	candidate.state.quest_states.erase(SAVE_KEY)
	# JSON decodes all numbers as floats. Combat and growth expect integer panels.
	for m in candidate.state.member_states.values():
		for field in ["hp","mp","level","experience","injury","weak","fatigue","points"]:
			if m.has(field): m[field] = int(m[field])
		for i in m.attrs.size(): m.attrs[i] = int(m.attrs[i])
	if record.phase == "map":
		if not Guild.valid_state(candidate.state): return null
		if record.has("preparation"):
			if not Guild.Departure.valid_draft(record.preparation): return null
			candidate.preparation = record.preparation.duplicate(true)
		return candidate
	if record.phase not in ["deployment","active","defeat"] or not record.get("actions") is Array: return null
	if not Guild.valid_state(candidate.state) or not candidate.deploy(candidate.current_node()): return null
	var b: Fight = candidate.battle
	if record.phase != "deployment": b.start()
	if not BattleSession.replay_actions(b,record.actions): return null
	if b.phase != record.phase or _combat_hash(b) != record.combat: return null
	return candidate


func current_node() -> String:
	if Guild.phase(state) == "away": return state.quest_states[state.guild.next].node
	return q.node


func deploy(node: String) -> bool:
	if Guild.phase(state) != "away": return super(node)
	if battle or node != current_node() or node not in Trip.MAPS: return false
	var t: Dictionary = state.quest_states[state.guild.next]
	var party: Array = t.team.filter(func(id): return Guild.Members.unavailable(state,id) == "")
	if party.is_empty() or t.status != "active": return false
	battle = Fight.new(CampaignState.from_dictionary(state.to_dictionary()),Trip.MAPS[node],party)
	return true


func retry() -> bool:
	if Guild.phase(state) != "away": return super()
	if not battle or battle.phase != "defeat": return false
	battle = null
	return deploy(current_node())


func abandon() -> bool:
	if Guild.phase(state) != "away": return super()
	if not battle: return Trip.settle(state,"withdrawn") == ""
	if battle.phase != "defeat": return false
	_record_trip()
	return Trip.settle(state,"failure") == ""


func _record_trip() -> void:
	state = battle.campaign
	var t := battle.trip
	# 兼容 P5 已出发的档案。
	t.merge({"downed":[],"rewards":{}})
	var deployed := []
	for u in battle.units.values():
		if u.enemy: continue
		deployed.append(u.id)
		var m: Dictionary = state.member_states[u.id]
		if u.downs and u.id not in t.downed: t.downed.append(u.id)
		m.mp = u.mp
		m.hp = battle.escaped.get(u.id,u.hp)
		m.weak = u.weak
		m.fatigue = mini(1,u.fatigue)
		if u.retired: m.injury = 2
		elif m.hp <= 0 and battle.phase == "victory":
			m.hp = 1
			m.weak = 2
	if battle.phase == "victory":
		var key := battle.encounter.encounter_id + ".victory"
		var xp := battle.encounter.experience
		if key not in state.applied_settlement_ids:
			for id in deployed: state.member_states[id].experience += xp
			t.rewards[key] = {"actors":deployed,"xp":xp}
			state.applied_settlement_ids.append(key)
		state.guild.detail = "%s胜利 · 参战成员经验 +%d" % [battle.encounter.title,xp]
		state.guild.extra = ""
	if t.node == "breakout": t.escaped = battle.escaped.keys()
	if t.node == "final": t.device_used = battle.bound_until > 0
	battle = null


func finish_victory() -> bool:
	if Guild.phase(state) != "away": return super()
	if not battle or battle.phase != "victory": return false
	_record_trip()
	var t: Dictionary = state.quest_states[state.guild.next]
	match t.node:
		"outpost":
			t.box = true
			t.node = "route"
			state.guild.extra = "取得密封匣 · 退路已被封锁。"
		"ruins": t.node = "elite"
		"elite": t.node = "final"
		_: return Trip.settle(state,"success",state.guild.detail) == ""
	return true
