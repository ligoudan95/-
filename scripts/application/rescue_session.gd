@tool
extends "res://scripts/domain/rescue_quest.gd"

const SAVE_KEY := "snapshot.rescue_01"
const VERSION := 1
const Guild = preload("res://scripts/domain/guild_service.gd")
var preparation := Guild.Departure.empty_draft()
var saves: CampaignSaveService
var automatic: CampaignSaveService


func _init(root := "user://p4") -> void:
	super()
	saves = CampaignSaveService.new(root + "/manual")
	automatic = CampaignSaveService.new(root + "/auto")


func commit_guild(quote: Dictionary) -> Dictionary:
	var result := Guild.confirm(state,quote)
	if not result.ok: return result
	state = result.state
	if quote.action == "depart": preparation = Guild.Departure.empty_draft()
	return result


# The persisted campaign is the checkpoint. Current combat is rebuilt separately.
func save_slot(slot: int) -> Dictionary:
	var copy := CampaignState.from_dictionary(state.to_dictionary())
	var record := {"version":VERSION,"phase":"map"}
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
	return JSON.stringify([BattleSession._exercise_digest(b),b.freed,b.attempted,b.delayed,
		b.checks,b.campaign.completed_tutorial_ids]).sha256_text()


func _valid(copy: CampaignState) -> bool:
	return _restore(copy) != null


func _restore(copy: CampaignState):
	var record: Dictionary = copy.quest_states.get(SAVE_KEY,{})
	if record.get("version") != VERSION or record.get("digest") != _digest(copy): return null
	var data: Dictionary = copy.quest_states.get(KEY,{})
	if data.get("node","") not in Definition.node_ids: return null
	if (data.status == "active") == copy.applied_settlement_ids.has(SETTLEMENT): return null
	var candidate = get_script().new()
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
	if not candidate.deploy(data.node): return null
	var b: Fight = candidate.battle
	if record.phase != "deployment": b.start()
	if not BattleSession.replay_actions(b,record.actions): return null
	if b.phase != record.phase or _combat_hash(b) != record.combat: return null
	return candidate
