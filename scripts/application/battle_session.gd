@tool
extends RefCounted
class_name BattleSession

const Party = preload("res://scripts/application/training_party.gd")
var party: Party
const KEY := "quest.rescue_01"
const VERSION := 2
const EXERCISE_VERSION := 2
var battle: BattleService
var saves: CampaignSaveService
var checkpoint: Dictionary


func _init(root: String = "user://p3/manual") -> void:
	saves = CampaignSaveService.new(root)
	new_game()


func new_game() -> void:
	party = null
	var state := _initial_state(CampaignState.create_new().campaign_id)
	checkpoint = state.to_dictionary()
	battle = BattleService.new(state)


static func _initial_state(id: String) -> CampaignState:
	var state := CampaignState.new()
	state.campaign_id = id
	for panel in BattleService.OPENING.deployment:
		if CharacterProgression.CATALOG.heroes.has(panel.template):
			state.member_states[panel.id] = CharacterProgression.create(panel.template)
	return state


func train(selection: Party) -> void:
	party = selection
	checkpoint = party.state.to_dictionary()
	battle = BattleService.new(CampaignState.from_dictionary(checkpoint),party.roster())
	battle.training = true
	battle.start()


func retry() -> bool:
	if battle.phase != "defeat":
		return false
	if battle.training:
		train(party)
		return true
	var restored := CampaignState.from_dictionary(checkpoint)
	restored.completed_tutorial_ids = battle.campaign.completed_tutorial_ids.duplicate()
	battle = BattleService.new(restored)
	return true


func abandon() -> bool:
	if battle.phase != "defeat":
		return false
	battle.phase = "abandoned"
	return true


# Include the resulting state, not just the command count. A replay that
# reaches a different legal position must not replace the live battle.
static func _exercise_digest(b: BattleService) -> String:
	return JSON.stringify([b.phase, b.revision, b.round_number, b.order, b.turn, b.ap,
		b.units, b.mud, b.warning, b.counter_round, b.first_rescue_used, b.summon_clock,
		b.summons, b.queued_bats, b.campaign.random_streams, b.journal], "", true).sha256_text()


func save_slot(slot: int) -> Dictionary:
	if battle.training:
		var rehearsal := CampaignState.create_new()
		rehearsal.campaign_id = party.state.campaign_id
		rehearsal.quest_states[KEY] = {"exercise":EXERCISE_VERSION,"config":party.config(),
			"journal":battle.journal,"phase":battle.phase,"digest":_exercise_digest(battle)}
		return saves.save_campaign(rehearsal,slot,_valid_save)
	var state := CampaignState.from_dictionary(battle.campaign.to_dictionary())
	var positions := {}
	for u in battle.units.values():
		positions[u.id] = {"x": u.pos.x, "y": u.pos.y, "hp": u.hp, "facing": u.facing, "index": u.index,
			"used": u.used, "moved": u.moved, "attacked": u.attacked,
			"fatigue": u.fatigue, "mp": u.mp, "slow": u.slow, "weak": u.weak,
			"downs": u.downs, "dying": u.dying, "down_round": u.down_round, "retired": u.retired}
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
	if data.has("exercise"):
		var restored = _replay(state,data)
		if restored == null: return {"ok":false}
		party = restored.party
		checkpoint = restored.checkpoint
		battle = restored.battle
		return result
	var candidate := BattleService.new(state)
	if not _restore(candidate, data): return {"ok":false}
	party = null
	checkpoint = data.checkpoint.duplicate(true)
	state.quest_states.erase(KEY)
	battle = candidate
	return result


# Exercises have a deterministic seed, roster and ordered commands. Replaying
# on a detached session restores effects without trusting serialized stat edits.
func _replay(state: CampaignState, data: Dictionary):
	if not _number(data.exercise,1,EXERCISE_VERSION) or not data.get("config") is Dictionary or not data.get("journal") is Array:
		return null
	var selection := Party.new(state.campaign_id)
	if not selection.restore(data.config): return null
	var sim := BattleSession.new()
	sim.train(selection)
	var b := sim.battle
	if not replay_actions(b,data.journal): return null
	if data.get("phase") == "abandoned": sim.abandon()
	if data.get("phase") != b.phase: return null
	# The first playable build stored commands without a state digest.
	if data.exercise == EXERCISE_VERSION and data.get("digest") != _exercise_digest(b): return null
	return sim


static func replay_actions(b: BattleService, actions: Array) -> bool:
	for row in actions:
		if not row is Array or row.size() != 5 or not row[0] is String or not row[4] is String: return false
		if not _number(row[1],0,11) or not _number(row[2],0,9) or not row[3] is Array: return false
		var path := []
		for pair in row[3]:
			if not pair is Array or pair.size()!=2 or not _number(pair[0],0,11) or not _number(pair[1],0,9): return false
			path.append(Vector2i(int(pair[0]),int(pair[1])))
		var plan := b.preview(row[0],Vector2i(int(row[1]),int(row[2])),path,row[4])
		if not plan.ok or not b.execute(plan,b.actor().enemy).ok: return false
	return true


func _valid_save(state: CampaignState) -> bool:
	var data: Dictionary = state.quest_states.get(KEY, {})
	if data.has("exercise"): return _replay(state,data) != null
	if not data.get("checkpoint") is Dictionary:
		return false
	var base: Dictionary = data.checkpoint
	# This standalone node always starts with the same three fresh members.
	var initial := _initial_state(state.campaign_id)
	if JSON.parse_string(JSON.stringify(initial.to_dictionary())) != base:
		return false
	for id in initial.member_states:
		if not state.member_states.has(id):
			return false
		var member: Dictionary = state.member_states[id].duplicate(true)
		member.experience = 0
		if JSON.parse_string(JSON.stringify(initial.member_states[id])) != JSON.parse_string(JSON.stringify(member)):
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
		if not row.get("used") is bool or not row.get("moved") is bool or not _number(row.get("fatigue"), 0, 2):
			return false
		if row.has("attacked") and not row.attacked is bool:
			return false
		if not _number(row.get("mp"), 0, u.max_mp):
			return false
		if u.template != "char.guard" and row.fatigue != 0:
			return false
		if b.phase == "deployment" and (row.used or row.moved or row.get("attacked",false) or row.fatigue != 0 or row.mp != u.mp):
			return false
		if not row.get("slow") is bool or not row.get("retired") is bool:
			return false
		if not _number(row.get("weak"), 0, 2) or not _number(row.get("downs"), 0, 1000000):
			return false
		if not _number(row.get("dying"), 0, 100) or not _number(row.get("down_round"), 0, 1000000):
			return false
		if u.enemy or b.phase == "deployment":
			if row.retired or row.slow or row.weak or row.downs or row.dying or row.down_round:
				return false
		elif row.hp == 0:
			if row.downs == 0 or row.retired != (row.dying == 0) or row.down_round == 0:
				return false
		elif row.retired or row.dying > 0 or row.down_round > 0:
			return false
		u.retired = row.retired
		u.slow = row.slow
		u.weak = int(row.weak)
		u.downs = int(row.downs)
		u.dying = int(row.dying)
		u.down_round = int(row.down_round)
		u.mp = int(row.mp)
		u.fatigue = int(row.fatigue)
		u.used = row.used
		if row.used and not u.enemy: u.casts.append(u.id + ".1")
		u.moved = row.moved
		u.attacked = row.get("attacked",false)
		var pos := Vector2i(int(row.x), int(row.y))
		if b.phase == "deployment" and (pos != u.pos or row.hp != u.hp or row.facing != u.facing):
			return false
		if not b.grid.open(pos):
			return false
		u.pos = pos
		u.hp = int(row.hp)
		u.facing = int(row.facing)
		if u.hp > 0 or u.dying > 0:
			if blocked.has(pos):
				return false
			blocked[pos] = true
	if not data.get("order") is Array or not _number(data.get("turn"), 0, data.order.size() - 1):
		return false
	# Units killed this round may still be in the saved queue. Keep their slots.
	var expected: Array = []
	for id in b.order:
		if b.units[id].hp > 0 or b.units[id].dying > 0 or data.order.has(id):
			expected.append(id)
	if expected != data.order or not data.get("history") is Array or data.history.size() > 100:
		return false
	for line in data.history:
		if not line is String or line.length() > 160:
			return false
	b.order = expected
	b.turn = int(data.turn)
	b.history = data.history.duplicate()
	var max_ap: int = b.actor().max_ap
	if (b.phase == "active" and b.actor().hp == 0) or not _number(data.get("ap"), 0, max_ap):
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
		# A two-AP skill or first aid can be the only command this turn.
		minimum_actions += int(b.ap < max_ap) if b.phase == "active" else 1
		if b.revision < 1 + minimum_actions:
			return false
	if b.history.size() != mini(100, maxi(0, b.revision - 1)):
		return false
	var stream: Dictionary = b.campaign.random_streams.get(BattleService.STREAM, {})
	if not stream.is_empty() and stream.seed != str(b.campaign.campaign_id.hash()):
		return false
	for unit in b.units.values():
		if unit.down_round > b.round_number or ((unit.used or unit.moved or unit.attacked) and unit.id != b.actor().id):
			return false
		if unit.used and unit.template == "enemy.short_blade":
			return false
		if unit.weak > 0 and unit.downs == 0:
			return false
		if unit.dying > 0:
			var start: int = [100, 70, 40, 20][mini(3, unit.downs - 1)]
			if unit.dying != start - 20 * maxi(0, b.round_number - unit.down_round - 1):
				return false
		if unit.hp < unit.max_hp and stream.is_empty():
			return false
	if b.phase == "deployment" and (b.turn != 0 or b.revision != 0 or not stream.is_empty()):
		return false
	var won := b.phase == "victory"
	var lost := b.phase in ["defeat", "abandoned"]
	if won != (b.living(true).is_empty() and not lost) or lost != b.living(false).is_empty():
		return false
	if won and b.actor().enemy:
		return false
	if won != b.campaign.applied_settlement_ids.has(BattleService.REWARD):
		return false
	for u in b.units.values():
		if not u.enemy:
			var xp: int = BattleService.OPENING.experience if won else 0
			if not _number(b.campaign.member_states.get(u.id, {}).get("experience"), xp, xp):
				return false
	return true
