@tool
extends McpTestSuite

var session: BattleSession
var b: BattleService


func suite_name() -> String:
	return "p2_battle"


func setup() -> void:
	session = BattleSession.new("user://p2_tests/" + str(Time.get_ticks_usec()))
	b = session.battle
	b.campaign.campaign_id = "test.opening"
	session.checkpoint = b.campaign.to_dictionary()
	b.start()


func teardown() -> void:
	var root := ProjectSettings.globalize_path(session.saves.get_slot_path(1).get_base_dir())
	for file in DirAccess.get_files_at(root) if DirAccess.dir_exists_absolute(root) else []:
		DirAccess.remove_absolute(root.path_join(file))
	DirAccess.remove_absolute(root)


func test_initiative_turns_and_ap() -> void:
	assert_eq(b.actor().id, "char.rogue")
	assert_eq(b.ap, 3)
	assert_eq(b.order[1], "enemy.short_blade.1")
	assert_eq(b.order[3], "char.mage")
	assert_eq(b.occupied().size(), 6)
	for i in range(6):
		assert_eq(b.turn, i)
		assert_eq(b.ap, 2 if b.actor().enemy else 3)
		assert_true(b.execute(b.preview("end"), b.actor().enemy).ok)
	assert_eq(b.round_number, 2)
	assert_eq(b.turn, 0)
	assert_eq(b.ap, 3)


func test_automatic_manual_blocked_routes() -> void:
	var pos := Vector2i(3, 5)
	var plan := b.preview("move", pos)
	assert_eq(plan.route, [Vector2i(2, 5), pos])
	var manual := b.preview("move", pos, [Vector2i(3, 6)])
	assert_eq(manual.route, [Vector2i(3, 6), pos])
	assert_false(b.preview("move", Vector2i(1, 4)).ok)
	assert_false(b.preview("move", Vector2i(5, 5)).ok)
	assert_false(b.preview("move", Vector2i(9, 6)).ok)
	assert_true(b.execute(manual).ok)
	assert_eq(b.actor().pos, pos)
	assert_eq(b.ap, 2)
	assert_false(b.execute(manual).ok)
	assert_eq(b.ap, 2)


func test_stale_path_rejected_before_cost() -> void:
	var plan := b.preview("move", Vector2i(4, 6))
	b.units["char.guard"].pos = Vector2i(3, 6)
	assert_false(b.execute(plan).ok)
	assert_eq(b.ap, 3)
	assert_true(b.campaign.random_streams.is_empty())


func test_supercover_symmetry() -> void:
	assert_false(b.grid.visible(Vector2i(4, 3), Vector2i(5, 2)))
	assert_false(b.grid.visible(Vector2i(5, 2), Vector2i(4, 3)))
	assert_true(b.grid.visible(Vector2i(1, 2), Vector2i(10, 2)))
	for x in 120:
		for y in 120:
			var a := Vector2i(x % 12, floori(x / 12.0))
			var z := Vector2i(y % 12, floori(y / 12.0))
			if b.grid.visible(a, z) != b.grid.visible(z, a):
				assert_true(false, "asymmetric ray")
				return


func test_preview_roll_and_reload() -> void:
	var blade: Dictionary = b.units["enemy.short_blade.2"]
	assert_false(b.preview("attack", blade.pos).ok)
	blade.pos = Vector2i(3, 6)
	var plan := b.preview("attack", blade.pos)
	assert_eq(plan.chance, 87)
	assert_eq(plan.damage, 4)
	assert_true(b.campaign.random_streams.is_empty())
	var first := b.execute(plan)
	assert_true(first.ok)
	assert_eq(first.loss, 4 if first.roll <= 87 else 0)
	assert_true(session.save_slot(2).ok)
	assert_false(b.preview("attack",blade.pos).ok)
	var next := b.execute(b.preview("move",Vector2i(2,5)))
	assert_true(next.ok)
	var loaded := session.load_slot(2)
	assert_true(loaded.ok, str(loaded.get("error_code")))
	var restored := session.battle
	assert_eq(restored.ap, 2)
	assert_true(restored.actor().attacked)
	var replay := restored.execute(restored.preview("move",Vector2i(2,5)))
	assert_true(replay.ok)
	assert_eq(next.route,replay.route)
	assert_eq(b.campaign.random_streams, restored.campaign.random_streams)
	assert_eq(restored.campaign.random_streams[BattleService.STREAM].seed, str(b.campaign.campaign_id.hash()))


func test_corrupt_board_falls_back_or_preserves_live_state() -> void:
	for attempt in 2:
		assert_true(session.save_slot(1).ok)
		var path := session.saves.get_slot_path(1)
		var raw: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(path))
		raw.state.quest_states[BattleSession.KEY].units["char.guard"].x = 99
		var file := FileAccess.open(path, FileAccess.WRITE)
		file.store_string(JSON.stringify(raw))
		file.close()
		assert_false(session.load_slot(1).ok)
		assert_true(session.battle == b)
	assert_true(session.save_slot(2).ok)
	assert_true(session.save_slot(2).ok)
	var file := FileAccess.open(session.saves.get_slot_path(2), FileAccess.WRITE)
	file.store_string("{")
	file.close()
	var loaded := session.load_slot(2)
	assert_true(loaded.ok and loaded.recovered)


func _autoplay_action() -> Dictionary:
	if b.actor().enemy: return b.enemy_intent()
	for skill in b.actor().equipped:
		for target in b.living(true):
			var plan := b.preview("skill",target.pos,[],skill)
			if plan.ok: return plan
	return b.approach()


func _play(wait_only: bool) -> void:
	for step in 240:
		if b.phase != "active":
			return
		var enemy: bool = b.actor().enemy
		var plan := b.preview("end") if wait_only and not enemy else _autoplay_action()
		if not b.execute(plan, enemy).ok:
			assert_true(false, "illegal command")
			return
	assert_true(false, "battle stalled")


func test_defeat_load_retry_and_abandon() -> void:
	_play(true)
	assert_eq(b.phase, "defeat")
	b.campaign.completed_tutorial_ids.append("tutorial.move")
	assert_true(session.save_slot(1).ok)
	assert_true(session.load_slot(1).ok)
	assert_true(session.retry())
	assert_eq(session.battle.phase, "deployment")
	assert_eq(session.battle.actor().hp, 11)
	assert_true(session.battle.campaign.completed_tutorial_ids.has("tutorial.move"))
	assert_true(session.battle.campaign.random_streams.is_empty())
	assert_true(session.load_slot(1).ok)
	assert_true(session.abandon())
	assert_false(session.retry())


func test_play_to_victory_once() -> void:
	_play(false)
	assert_eq(b.phase, "victory")
	assert_false(b.preview("end").ok)
	assert_true(session.save_slot(3).ok)
	assert_true(session.load_slot(3).ok)
	assert_eq(session.battle.phase, "victory")
	for member in session.battle.campaign.member_states.values():
		assert_eq(int(member.experience), 30)
	assert_false(session.retry())


func test_deployment_and_invalid_save_do_not_overwrite_slot() -> void:
	session.new_game()
	assert_true(session.save_slot(1).ok)
	session.battle.start()
	session.battle.actor().pos = Vector2i(5, 4)
	assert_false(session.save_slot(1).ok)
	assert_true(session.load_slot(1).ok)
	assert_eq(session.battle.phase, "deployment")
	assert_eq(session.battle.actor().pos, Vector2i(2, 6))


func test_blocked_ranged_attack_and_defense() -> void:
	for step in 4:
		b.execute(b.preview("end"), b.actor().enemy)
	assert_eq(b.actor().id, "enemy.slinger")
	b.actor().pos = Vector2i(6, 4)
	var mage: Dictionary = b.units["char.mage"]
	assert_false(b.preview("attack", mage.pos).ok)
	assert_eq(b.ap, 2)
	b.actor().pos = Vector2i(4, 2)
	var guard: Dictionary = b.units["char.guard"]
	var plan := b.preview("attack",guard.pos)
	assert_eq(plan.damage, 1)
	assert_eq(plan.chance, 80)
	assert_false(b.execute(plan).ok)
	assert_true(b.execute(plan,true).ok)
	assert_eq(b.ap, 1)


func test_retry_replays_same_roll_from_unrewarded_node() -> void:
	_play(true)
	var previous := b.history.duplicate()
	assert_true(session.retry())
	b = session.battle
	assert_true(b.campaign.applied_settlement_ids.is_empty())
	b.start()
	_play(true)
	assert_eq(previous, b.history)


func test_both_corridors_remain_walkable() -> void:
	var start := Vector2i(4,4)
	var goal := Vector2i(6,4)
	for corridor in [2,6]:
		var route := b.grid.via(start,[Vector2i(5,corridor),goal],b.occupied(),6)
		assert_eq(route.size(),6)
		assert_eq(route.back(),goal)


func test_last_good_backup_survives_resave_after_recovery() -> void:
	var path := session.saves.get_slot_path(1)
	for i in 3:
		assert_true(session.save_slot(1).ok)
		assert_true(b.execute(b.preview("end"), b.actor().enemy).ok)
	for broken in [path, path + ".backup_1"]:
		var file := FileAccess.open(broken, FileAccess.WRITE)
		file.store_string("{")
		file.close()
	var recovered := session.load_slot(1)
	assert_true(recovered.ok and recovered.recovered)
	assert_eq(session.battle.revision, 1)
	assert_true(session.save_slot(1).ok)
	var damaged := FileAccess.open(path, FileAccess.WRITE)
	damaged.store_string("{")
	damaged.close()
	assert_true(session.load_slot(1).ok, "saving after recovery must retain a valid fallback")


func test_old_preview_cannot_cross_load_boundary() -> void:
	var plan := b.preview("move", Vector2i(3, 6))
	assert_true(session.save_slot(3).ok)
	assert_true(session.load_slot(3).ok)
	assert_false(session.battle.execute(plan).ok)
	assert_eq(session.battle.ap, 3)
	assert_eq(session.battle.actor().pos, Vector2i(2, 6))


func test_invalid_queue_snapshot_cannot_replace_current_battle() -> void:
	assert_true(session.save_slot(1).ok)
	var path := session.saves.get_slot_path(1)
	var original: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(path))
	for key in ["turn", "ap", "order", "revision"]:
		var raw := original.duplicate(true)
		var data: Dictionary = raw.state.quest_states[BattleSession.KEY]
		match key:
			"turn": data.turn = 1
			"ap": data.ap = 1
			"order": data.order.reverse()
			"revision": data.revision = 0
		var file := FileAccess.open(path, FileAccess.WRITE)
		file.store_string(JSON.stringify(raw))
		file.close()
		assert_false(session.load_slot(1).ok, "invalid " + key)
		assert_true(session.battle == b)


func test_roundtrip_after_each_command_and_terminal_replay() -> void:
	var last: Dictionary
	for step in 240:
		if b.phase != "active":
			break
		last = b.preview("end") if b.actor().enemy else _autoplay_action()
		assert_true(b.execute(last, b.actor().enemy).ok)
		assert_true(session.save_slot(2).ok)
		assert_true(session.load_slot(2).ok)
		var after := session.battle
		assert_eq(after.phase, b.phase)
		assert_eq(after.units, b.units)
		assert_eq(after.ap, b.ap)
		assert_eq(after.turn, b.turn)
		assert_eq(after.order, b.order)
		assert_eq(after.history, b.history)
		assert_eq(after.campaign.random_streams, b.campaign.random_streams)
		b = after
	assert_eq(b.phase, "victory")
	assert_false(b.execute(last).ok)
	assert_eq(b.campaign.applied_settlement_ids.size(), 1)
	for member in b.campaign.member_states.values():
		assert_eq(int(member.experience), 30)


func test_hit_miss_and_rejected_attack_costs() -> void:
	var blade: Dictionary = b.units["enemy.short_blade.1"]
	blade.pos = Vector2i(3, 6)
	var plan := b.preview("attack", blade.pos)
	var facing: int = blade.facing
	var bad := plan.duplicate(true)
	bad.damage = 99
	assert_false(b.execute(bad).ok)
	assert_false(b.execute({"ok": true}).ok)
	assert_true(b.campaign.random_streams.is_empty())
	assert_eq(b.ap, 3)
	var outcomes := {}
	for i in 64:
		var state := CampaignState.create_new()
		state.campaign_id = "attack-%d" % i
		var fight := BattleService.new(state)
		fight.start()
		var target: Dictionary = fight.units[blade.id]
		target.pos = blade.pos
		var attack := fight.preview("attack", target.pos)
		var result := fight.execute(attack)
		assert_eq(fight.ap, 2)
		assert_eq(target.facing, facing)
		assert_eq(result.hit, result.roll <= attack.chance)
		assert_eq(target.hp, target.max_hp - (attack.damage if result.hit else 0))
		assert_false(fight.execute(attack).ok)
		outcomes[result.hit] = true
		if outcomes.size() == 2:
			break
	assert_eq(outcomes.size(), 2)


func test_backups_skip_invalid_battle_payload_and_reject_unknown_state_schema() -> void:
	for i in 3:
		assert_true(session.save_slot(1).ok)
		assert_true(b.execute(b.preview("end"), b.actor().enemy).ok)
	var path := session.saves.get_slot_path(1)
	var raw: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(path))
	raw.state.state_schema_version = 999
	var file := FileAccess.open(path, FileAccess.WRITE)
	file.store_string(JSON.stringify(raw))
	file.close()
	assert_eq(session.load_slot(1).error_code, "unsupported_state_schema")
	assert_true(session.battle == b)
	raw.state.state_schema_version = CampaignState.STATE_SCHEMA_VERSION
	raw.state.quest_states[BattleSession.KEY].units["char.guard"].x = 99
	file = FileAccess.open(path, FileAccess.WRITE)
	file.store_string(JSON.stringify(raw))
	file.close()
	var recovered := session.load_slot(1)
	assert_true(recovered.ok and recovered.recovered)
	assert_eq(session.battle.revision, 2)


func test_long_log_reload_and_three_slot_isolation() -> void:
	for slot in range(1, 4):
		for step in 40:
			assert_true(b.execute(b.preview("end"), b.actor().enemy).ok)
		assert_true(session.save_slot(slot).ok)
	for slot in range(3, 0, -1):
		assert_true(session.load_slot(slot).ok)
		assert_eq(session.battle.history.size(), mini(100, 40 * slot))
		assert_eq(session.battle.revision, 1 + 40 * slot)
		assert_eq(session.battle.turn, (40 * slot) % 6)
