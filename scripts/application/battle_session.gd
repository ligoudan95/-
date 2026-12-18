@tool
extends RefCounted
class_name BattleSession

const KEY := "quest.rescue_01"
const VERSION := 1
var battle: BattleService
var saves: CampaignSaveService
var checkpoint: Dictionary


func _init(root: String = "user://p2/manual") -> void:
	saves = CampaignSaveService.new(root)
	new_game()


func new_game() -> void:
	var state := _initial_state(CampaignState.create_new().campaign_id)
	checkpoint = state.to_dictionary()
	battle = BattleService.new(state)


static func _initial_state(id: String) -> CampaignState:
	var state := CampaignState.new()
	state.campaign_id = id
	for panel in BattleService.OPENING.deployment:
		if not panel.enemy:
			state.member_states[panel.id] = {"experience": 0}
	return state


func retry() -> bool:
	if battle.phase != "defeat":
		return false
	var restored := CampaignState.from_dictionary(checkpoint)
	restored.completed_tutorial_ids = battle.campaign.completed_tutorial_ids.duplicate()
	battle = BattleService.new(restored)
	return true


func abandon() -> bool:
	if battle.phase != "defeat":
		return false
	battle.phase = "abandoned"
	return true


func save_slot(slot: int) -> Dictionary:
	var state := CampaignState.from_dictionary(battle.campaign.to_dictionary())
	var positions := {}
	for u in battle.units.values():
		positions[u.id] = {"x": u.pos.x, "y": u.pos.y, "hp": u.hp, "facing": u.facing, "index": u.index}
	state.quest_states[KEY] = {
		"version": VERSION, "encounter": BattleService.OPENING.encounter_id,
		"phase": battle.phase, "round": battle.round_number, "ap": battle.ap,
		"order": battle.order, "turn": battle.turn, "units": positions,
		"history": battle.history, "revision": battle.revision, "checkpoint": checkpoint,
	}
	return saves.save_campaign(state, slot, _valid_save)


func load_slot(slot: int) -> Dictionary:
	var result := saves.load_campaign(slot, _valid_save)
	if not result.ok:
		return result
	var state: CampaignState = result.state
	var data: Dictionary = state.quest_states[KEY]
	var candidate := BattleService.new(state)
	_restore(candidate, data)
	checkpoint = data.checkpoint.duplicate(true)
	state.quest_states.erase(KEY)
	battle = candidate
	return result


func _valid_save(state: CampaignState) -> bool:
	var data: Dictionary = state.quest_states.get(KEY, {})
	if not data.get("checkpoint") is Dictionary:
		return false
	var base: Dictionary = data.checkpoint
	# This standalone node always starts with the same three fresh members.
	var initial := _initial_state(state.campaign_id)
	if JSON.parse_string(JSON.stringify(initial.to_dictionary())) != base:
		return false
	return _restore(BattleService.new(state), data)


static func _number(value: Variant, low: int, high: int) -> bool:
	return (value is int or value is float) and value >= low and value <= high and value == int(value)


# Only ever hydrate a detached candidate. Publication happens after all checks.
static func _restore(b: BattleService, data: Dictionary) -> bool:
	if not _number(data.get("version"), VERSION, VERSION) or data.get("encounter") != BattleService.OPENING.encounter_id:
		return false
	if not data.get("phase") in ["deployment", "active", "victory", "defeat", "abandoned"]:
		return false
	b.phase = data.phase
	if not data.get("units") is Dictionary or data.units.size() != b.units.size():
		return false
	var blocked := {}
	for u in b.units.values():
		var row: Variant = data.units.get(u.id)
		if not row is Dictionary or not _number(row.get("index"), u.index, u.index):
			return false
		if not _number(row.get("x"), 0, b.grid.bounds.end.x - 1) or not _number(row.get("y"), 0, b.grid.bounds.end.y - 1):
			return false
		if not _number(row.get("hp"), 0, u.max_hp) or not _number(row.get("facing"), -1, 1) or row.facing == 0:
			return false
		var pos := Vector2i(int(row.x), int(row.y))
		if b.phase == "deployment" and (pos != u.pos or row.hp != u.hp or row.facing != u.facing):
			return false
		if not b.grid.open(pos):
			return false
		u.pos = pos
		u.hp = int(row.hp)
		u.facing = int(row.facing)
		if u.hp > 0 or not u.enemy:
			if blocked.has(pos):
				return false
			blocked[pos] = true
	if not data.get("order") is Array or not _number(data.get("turn"), 0, data.order.size() - 1):
		return false
	# Units killed this round may still be in the saved queue. Keep their slots.
	var expected: Array = []
	for id in b.order:
		if b.units[id].hp > 0 or data.order.has(id):
			expected.append(id)
	if expected != data.order or not data.get("history") is Array or data.history.size() > 100:
		return false
	for line in data.history:
		if not line is String or line.length() > 160:
			return false
	b.order = expected
	b.turn = int(data.turn)
	b.history = data.history.duplicate()
	var max_ap := 2 if b.actor().enemy else 3
	if b.actor().hp == 0 or not _number(data.get("ap"), 0, max_ap):
		return false
	if not _number(data.get("round"), 0, 1000000) or not _number(data.get("revision"), 0, 20000000):
		return false
	b.round_number = int(data.round)
	b.ap = int(data.ap)
	b.revision = int(data.revision)
	if (b.phase == "active") != (b.ap > 0) or (b.phase == "deployment") != (b.round_number == 0):
		return false
	# A completed round requires at least one action from each side. Within
	# the current round a live unit before the cursor must have acted once.
	if b.phase != "deployment":
		var minimum_actions := 2 * (b.round_number - 1)
		for i in b.turn:
			if b.units[b.order[i]].hp > 0:
				minimum_actions += 1
		minimum_actions += max_ap - b.ap if b.phase == "active" else 1
		if b.revision < 1 + minimum_actions:
			return false
	if b.history.size() != mini(100, maxi(0, b.revision - 1)):
		return false
	var stream: Dictionary = b.campaign.random_streams.get(BattleService.STREAM, {})
	if not stream.is_empty() and stream.seed != str(b.campaign.campaign_id.hash()):
		return false
	for unit in b.units.values():
		if unit.hp < unit.max_hp and stream.is_empty():
			return false
	if b.phase == "deployment" and (b.turn != 0 or b.revision != 0 or not stream.is_empty()):
		return false
	var won := b.phase == "victory"
	var lost := b.phase in ["defeat", "abandoned"]
	if won != b.living(true).is_empty() or lost != b.living(false).is_empty():
		return false
	if (won and b.actor().enemy) or (lost and not b.actor().enemy):
		return false
	if won != b.campaign.applied_settlement_ids.has(BattleService.REWARD):
		return false
	for u in b.units.values():
		if not u.enemy:
			var xp: int = BattleService.OPENING.experience if won else 0
			if not _number(b.campaign.member_states.get(u.id, {}).get("experience"), xp, xp):
				return false
	return true
