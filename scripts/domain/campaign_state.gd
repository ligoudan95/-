@tool
extends RefCounted
class_name CampaignState

const STATE_SCHEMA_VERSION := 1
const RANDOM_ALGORITHM := "godot-random-number-generator"
const RANDOM_ENGINE_VERSION := "4.8"

var campaign_id: String = ""
var calendar_day: int = 1
var gold: int = 120
var inventory: Dictionary = {}
var guild: Dictionary = {}
var member_states: Dictionary = {}
var quest_states: Dictionary = {}
var permanent_clue_ids: PackedStringArray = PackedStringArray()
var completed_tutorial_ids: PackedStringArray = PackedStringArray()
var applied_settlement_ids: PackedStringArray = PackedStringArray()
var random_streams: Dictionary = {}


static func create_new() -> CampaignState:
	var state := CampaignState.new()
	state.campaign_id = Crypto.new().generate_random_bytes(16).hex_encode()
	return state


func validate() -> Array[String]:
	var errors: Array[String] = []
	if campaign_id.is_empty():
		errors.append("campaign_id is required")
	if calendar_day < 1:
		errors.append("calendar_day must be at least 1")
	if gold < 0:
		errors.append("gold cannot be negative")
	for id in inventory:
		var count: Variant = inventory[id]
		if not is_stable_id(str(id)) or not (count is int or count is float) or count < 0 or count != int(count):
			errors.append("invalid inventory entry: %s" % str(id))
	for key in member_states.keys():
		if not is_stable_id(str(key)):
			errors.append("invalid member ID: %s" % str(key))
		if not member_states[key] is Dictionary:
			errors.append("member state must be a Dictionary: %s" % str(key))
	for key in quest_states.keys():
		if not is_stable_id(str(key)):
			errors.append("invalid quest ID: %s" % str(key))
		if not quest_states[key] is Dictionary:
			errors.append("quest state must be a Dictionary: %s" % str(key))
	for settlement_id in applied_settlement_ids:
		if not is_stable_id(settlement_id):
			errors.append("invalid settlement ID: %s" % settlement_id)
	if _has_duplicates(applied_settlement_ids):
		errors.append("applied_settlement_ids contains duplicates")
	for clue_id in permanent_clue_ids:
		if not is_stable_id(clue_id):
			errors.append("invalid clue ID: %s" % clue_id)
	if _has_duplicates(permanent_clue_ids):
		errors.append("permanent_clue_ids contains duplicates")
	for tutorial_id in completed_tutorial_ids:
		if not is_stable_id(tutorial_id):
			errors.append("invalid tutorial ID: %s" % tutorial_id)
	if _has_duplicates(completed_tutorial_ids):
		errors.append("completed_tutorial_ids contains duplicates")
	for stream_id in random_streams:
		if not is_stable_id(str(stream_id)):
			errors.append("invalid random stream ID: %s" % str(stream_id))
		var stream: Variant = random_streams[stream_id]
		if not stream is Dictionary:
			errors.append("random stream state must be a Dictionary: %s" % str(stream_id))
			continue
		if typeof(stream.get("seed")) != TYPE_STRING or not str(stream.get("seed", "")).is_valid_int():
			errors.append("random stream seed must be a decimal string: %s" % str(stream_id))
		if typeof(stream.get("state")) != TYPE_STRING or not str(stream.get("state", "")).is_valid_int():
			errors.append("random stream state must be a decimal string: %s" % str(stream_id))
		if str(stream.get("algorithm", "")) != RANDOM_ALGORITHM:
			errors.append("random stream algorithm is unsupported: %s" % str(stream_id))
		if str(stream.get("engine_version", "")) != RANDOM_ENGINE_VERSION:
			errors.append("random stream engine version is unsupported: %s" % str(stream_id))
	return errors


func apply_gold_change_once(settlement_id: String, delta: int) -> Dictionary:
	if not is_stable_id(settlement_id):
		return {"ok": false, "applied": false, "error": "invalid_settlement_id"}
	if applied_settlement_ids.has(settlement_id):
		return {"ok": true, "applied": false, "gold": gold}
	if gold + delta < 0:
		return {"ok": false, "applied": false, "error": "insufficient_gold", "gold": gold}
	gold += delta
	applied_settlement_ids.append(settlement_id)
	return {"ok": true, "applied": true, "gold": gold}


func roll_range(stream_id: String, minimum: int, maximum: int, initial_seed: int) -> Dictionary:
	if not is_stable_id(stream_id):
		return {"ok": false, "error": "invalid_stream_id"}
	if minimum > maximum:
		return {"ok": false, "error": "invalid_range"}
	var rng := RandomNumberGenerator.new()
	var saved: Variant = random_streams.get(stream_id, null)
	if saved is Dictionary:
		var saved_state := str(saved.get("state", ""))
		if typeof(saved.get("state")) != TYPE_STRING or not saved_state.is_valid_int():
			return {"ok": false, "error": "invalid_saved_stream_state"}
		if not str(saved.get("seed", "")).is_valid_int():
			return {"ok": false, "error": "invalid_saved_stream_seed"}
		rng.seed = int(saved.seed)
		rng.state = int(saved_state)
	else:
		rng.seed = initial_seed
	var value := rng.randi_range(minimum, maximum)
	random_streams[stream_id] = {
		"seed": str(rng.seed),
		"state": str(rng.state),
		"algorithm": RANDOM_ALGORITHM,
		"engine_version": RANDOM_ENGINE_VERSION,
	}
	return {"ok": true, "value": value}


func to_dictionary() -> Dictionary:
	var result := {
		"state_schema_version": STATE_SCHEMA_VERSION,
		"campaign_id": campaign_id,
		"calendar_day": calendar_day,
		"gold": gold,
		"inventory": inventory.duplicate(),
		"member_states": member_states.duplicate(true),
		"quest_states": quest_states.duplicate(true),
		"permanent_clue_ids": Array(permanent_clue_ids),
		"completed_tutorial_ids": Array(completed_tutorial_ids),
		"applied_settlement_ids": Array(applied_settlement_ids),
		"random_streams": random_streams.duplicate(true),
	}
	# Preserve the digest of pre-guild campaign snapshots.
	if not guild.is_empty(): result.guild = guild.duplicate(true)
	return result


static func from_dictionary(data: Dictionary) -> CampaignState:
	var state := CampaignState.new()
	state.campaign_id = str(data.get("campaign_id", ""))
	state.calendar_day = int(data.get("calendar_day", 0))
	state.gold = int(data.get("gold", -1))
	if data.get("guild") is Dictionary: state.guild = data.guild.duplicate(true)
	if data.get("inventory") is Dictionary: state.inventory = data.inventory.duplicate()
	state.member_states = data.get("member_states", {}).duplicate(true)
	state.quest_states = data.get("quest_states", {}).duplicate(true)
	state.random_streams = data.get("random_streams", {}).duplicate(true)
	state.permanent_clue_ids = _string_array(data.get("permanent_clue_ids", []))
	state.completed_tutorial_ids = _string_array(data.get("completed_tutorial_ids", []))
	state.applied_settlement_ids = _string_array(data.get("applied_settlement_ids", []))
	return state


static func is_stable_id(value: String) -> bool:
	if value.is_empty() or value != value.to_lower():
		return false
	var expression := RegEx.new()
	if expression.compile("^[a-z][a-z0-9]*(?:[._-][a-z0-9]+)*$") != OK:
		return false
	return expression.search(value) != null


static func _string_array(value: Variant) -> PackedStringArray:
	var result := PackedStringArray()
	if value is Array or value is PackedStringArray:
		for item in value:
			result.append(str(item))
	return result


static func _has_duplicates(values: PackedStringArray) -> bool:
	var seen := {}
	for value in values:
		if seen.has(value):
			return true
		seen[value] = true
	return false