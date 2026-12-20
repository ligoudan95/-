@tool
extends McpTestSuite

var session: BattleSession
var b: BattleService


func suite_name() -> String:
	return "p3_combat"


func setup() -> void:
	session = BattleSession.new("user://p3_tests/" + str(Time.get_ticks_usec()))
	b = session.battle
	b.campaign.campaign_id = "p3.test"
	session.checkpoint = b.campaign.to_dictionary()
	b.start()


func teardown() -> void:
	var path := ProjectSettings.globalize_path(session.saves.get_slot_path(1).get_base_dir())
	if DirAccess.dir_exists_absolute(path):
		for filename in DirAccess.get_files_at(path):
			DirAccess.remove_absolute(path.path_join(filename))
		DirAccess.remove_absolute(path)


func _until(id: String) -> void:
	for step in 12:
		if b.actor().id == id:
			return
		assert_true(b.execute(b.preview("end"), b.actor().enemy).ok)
	assert_true(false, "unit did not get a turn")


func test_guard_heavy_strike_and_recovery() -> void:
	_until("char.guard")
	var pos := Vector2i(2, 2)
	b.units["enemy.short_blade.1"].pos = pos
	var plan := b.preview("skill", pos)
	assert_eq(plan.damage, 12)
	assert_eq(plan.cost, 2)
	assert_true(b.campaign.random_streams.is_empty())
	assert_true(b.execute(plan).ok)
	assert_eq(b.ap, 1)
	assert_false(b.preview("skill", pos).ok)
	assert_false(b.preview("attack", pos).ok)
	var save := session.save_slot(1)
	assert_true(save.ok, str(save))
	var loaded := session.load_slot(1)
	assert_true(loaded.ok, str(loaded))
	b = session.battle
	assert_true(b.actor().used, "lost used flag")
	assert_true(b.actor().attacked, "lost attack limit")
	assert_true(b.execute(b.preview("end")).ok)
	_until("enemy.short_blade.1")
	var intent := b.enemy_intent()
	assert_eq(intent.target, "char.guard")
	assert_true(b.execute(intent, true).ok)
	_until("char.guard")
	assert_eq(b.preview("skill", pos).damage, 9)
	assert_eq(b.preview("attack", pos).damage, 3)
	assert_true(b.execute(b.preview("end")).ok)
	_until("char.guard")
	assert_eq(b.preview("attack", pos).damage, 4)


func test_catalog_growth_and_skill_tree() -> void:
	var catalog := CharacterProgression.CATALOG
	assert_eq(catalog.heroes.size(), 5)
	assert_eq(catalog.enemies.size(), 8)
	assert_eq(catalog.skills.size(), 25)
	for id in catalog.heroes:
		var state := CampaignState.create_new()
		var member := CharacterProgression.create(id)
		state.member_states[id] = member
		assert_eq(member.attrs.reduce(func(x, y): return x + y), 48)
		assert_eq(member.learned, [id + ".1"])
		assert_eq(member.equipped, member.learned)
		assert_eq(member.points, 0)
		assert_true(CharacterProgression.preview(state, id).is_empty())
		member.experience = 550
		for level in range(2, 6):
			var before := state.to_dictionary()
			var plan := CharacterProgression.preview(state, id)
			assert_eq(plan.after.level, level)
			assert_eq(plan.rates[catalog.heroes[id].primary_index], 100)
			assert_eq(CharacterProgression.preview(state, id), plan)
			assert_eq(before, state.to_dictionary())
			assert_true(CharacterProgression.confirm(state, plan))
			assert_false(CharacterProgression.confirm(state, plan))
			member = state.member_states[id]
			assert_eq(member.points, level - 1)
			assert_eq(member.hp, CharacterProgression.max_hp(id, member))
		assert_eq(member.experience, 30)
		assert_true(CharacterProgression.preview(state, id).is_empty())
		assert_false(CharacterProgression.learn(member, id, 4))
		for node in [2, 4, 3, 5]:
			assert_true(CharacterProgression.learn(member, id, node))
			assert_false(CharacterProgression.learn(member, id, node))
		assert_eq(member.points, 0)
		assert_false(CharacterProgression.equip(member, member.learned))
		assert_true(CharacterProgression.equip(member, member.learned.slice(1)))
		assert_false(CharacterProgression.equip(member, [id + ".2", id + ".2"]))


func test_growth_boundaries_and_stale_preview() -> void:
	assert_eq(CharacterProgression.growth(0, 10), 1)
	assert_eq(CharacterProgression.growth(0, 11), 0)
	assert_eq(CharacterProgression.growth(80, 81), 0)
	assert_eq(CharacterProgression.growth(100, 100), 1)
	assert_eq(CharacterProgression.growth(130, 30), 2)
	assert_eq(CharacterProgression.growth(130, 31), 1)
	var state := CampaignState.create_new()
	var member := CharacterProgression.create("char.guard")
	state.member_states["char.guard"] = member
	member.experience = 100
	var plan := CharacterProgression.preview(state, "char.guard")
	member.hp -= 1
	assert_false(CharacterProgression.confirm(state, plan))
	assert_true(state.random_streams.is_empty())


func test_backstab_all_directions_and_wall() -> void:
	var foe: Dictionary = b.units["enemy.short_blade.1"]
	foe.pos = Vector2i(8, 4)
	for facing in [-1, 1]:
		foe.facing = facing
		var legal := 0
		var boosted := 0
		for x in range(-1, 2):
			for y in range(-1, 2):
				if x == 0 and y == 0:
					continue
				b.actor().pos = foe.pos + Vector2i(x, y)
				var plan := b.preview("skill", foe.pos)
				if plan.ok:
					legal += 1
					assert_eq(plan.damage, 13 if (x - y) * facing < 0 else 9)
					boosted += int(plan.backstab)
		assert_eq(legal, 5)
		assert_eq(boosted, 3)
	foe.facing = -1
	foe.pos = Vector2i(4, 3)
	b.actor().pos = Vector2i(5, 2)
	assert_false(b.preview("skill", foe.pos).ok)
	assert_true(b.campaign.random_streams.is_empty())


func test_arcane_blast_friendly_fire_no_chain_and_roundtrip() -> void:
	_until("char.mage")
	var foe: Dictionary = b.units["enemy.short_blade.1"]
	foe.pos = Vector2i(2, 4)
	foe.hp = 10
	var second: Dictionary = b.units["enemy.short_blade.2"]
	second.pos = Vector2i(3, 4)
	second.hp = 2
	var plan := b.preview("skill", foe.pos)
	assert_eq(plan.splash, {"char.mage": 3, "enemy.short_blade.2": 2})
	assert_eq(b.actor().mp, 30)
	assert_true(b.campaign.random_streams.is_empty())
	var expected := CampaignState.from_dictionary(b.campaign.to_dictionary())
	expected.roll_range(BattleService.STREAM, 1, 100, expected.campaign_id.hash())
	var result := b.execute(plan)
	assert_true(result.hit, str(result.roll))
	assert_eq(second.hp, 0)
	assert_eq(b.actor().hp, 7)
	assert_eq(b.actor().mp, 25)
	assert_eq(b.campaign.random_streams, expected.random_streams)
	assert_true(session.save_slot(1).ok)
	assert_true(session.load_slot(1).ok)
	assert_eq(session.battle.units, b.units)


func test_rescue_and_two_future_turns() -> void:
	var mage: Dictionary = b.units["char.mage"]
	mage.pos = Vector2i(3, 6)
	b._hurt(mage, 10)
	assert_eq(mage.dying, 100)
	var plan := b.preview("aid", mage.pos)
	assert_true(b.execute(plan).ok)
	assert_eq(b.actor().id, "char.rogue")
	assert_eq(b.ap, 1)
	assert_eq(mage.hp, 1)
	assert_eq(mage.weak, 2)
	assert_true(b.campaign.random_streams.is_empty())
	for remaining in [2, 1, 0]:
		_until("char.mage")
		assert_eq(b.ap, 3)
		assert_eq(mage.weak, remaining)
		assert_eq(BattleService.budget(mage), 2 if remaining else 3)
		assert_true(b.execute(b.preview("end")).ok)


func test_dying_round_end_and_retirement() -> void:
	var guard: Dictionary = b.units["char.guard"]
	for value in [100,70,40,20]:
		guard.hp = 1
		b._hurt(guard, 1)
		assert_eq(guard.dying, value)
	for expected in [20, 0]:
		b.execute(b.preview("end"))
		_until("char.rogue")
		assert_eq(guard.dying, expected)
	assert_true(guard.retired)
	assert_false(b.occupied().has(guard.pos))
	assert_false(b.preview("aid",guard.pos).ok)


func test_enemy_intent_pin_and_budget() -> void:
	_until("enemy.slinger")
	b.actor().pos = Vector2i(3, 4)
	var intent := b.enemy_intent()
	assert_eq(intent.action, "pin")
	assert_eq(intent.target, "char.mage")
	assert_eq(intent, b.enemy_intent())
	assert_true(b.execute(intent, true).hit)
	assert_true(b.actor().attacked)
	assert_eq(b.enemy_intent().action, "move")
	assert_true(session.save_slot(2).ok)
	assert_true(session.load_slot(2).ok)
	b = session.battle
	_until("char.mage")
	assert_eq(BattleService.budget(b.actor()), 2)
	assert_false(b.preview("move", Vector2i(1, 7)).ok)
	assert_true(b.execute(b.preview("end")).ok)
	assert_false(b.units["char.mage"].slow)


func test_enemy_encirclement_and_invalidated_target() -> void:
	_until("enemy.short_blade.1")
	var mage: Dictionary = b.units["char.mage"]
	b.actor().pos = Vector2i(1, 3)
	b.units["enemy.short_blade.2"].pos = Vector2i(2, 4)
	b.units["enemy.slinger"].pos = Vector2i(1, 5)
	var plan := b.enemy_intent()
	assert_eq(plan.target, mage.id)
	assert_eq(plan.damage, 6)
	b._hurt(mage, 10)
	assert_false(b.execute(plan, true).ok)
	assert_eq(b.ap, 2)
	assert_eq(b.enemy_intent().target, "char.guard")


func _reserve_battle(id: String) -> void:
	var roster := BattleService.OPENING.deployment.duplicate(true)
	roster[2] = {"id": id, "label": CharacterProgression.CATALOG.heroes[id].label,
		"template": id, "pos": Vector2i(3, 6)}
	b.campaign.member_states[id] = CharacterProgression.create(id)
	b = BattleService.new(b.campaign, roster)
	b.start()
	_until(id)


func test_ranger_aim_before_and_after_moving() -> void:
	_reserve_battle("char.ranger")
	var target := Vector2i(8, 7)
	assert_eq(b.preview("skill", target).damage, 12)
	assert_true(b.execute(b.preview("move", Vector2i(4, 6))).ok)
	assert_eq(b.preview("skill", target).damage, 9)
	assert_true(b.execute(b.preview("skill", target)).ok)
	_until("char.ranger")
	assert_eq(b.preview("skill", target).damage, 12)


func test_prayer_revives_without_roll() -> void:
	_reserve_battle("char.priest")
	var mage: Dictionary = b.units["char.mage"]
	assert_false(b.preview("skill", mage.pos).ok)
	b._hurt(mage, 10)
	var prayer := b.preview("skill", mage.pos)
	assert_true(prayer.revive)
	assert_eq(prayer.heal, 10)
	assert_true(b.execute(prayer).ok)
	assert_eq(b.actor().mp, 29)
	assert_eq(mage.weak, 2)
	assert_eq(mage.hp, 10)
	assert_eq(mage.downs, 1)
	assert_true(b.campaign.random_streams.is_empty())


func test_miss_still_charges_fatigue_and_mana() -> void:
	for id in ["char.guard", "char.mage"]:
		b = BattleService.new(session.battle.campaign)
		b.start()
		_until(id)
		var foe: Dictionary = b.units["enemy.short_blade.1"]
		foe.pos = b.actor().pos + Vector2i.RIGHT
		var plan := b.preview("skill", foe.pos)
		var stream := b.campaign.random_streams
		var rng := RandomNumberGenerator.new()
		rng.seed = b.campaign.campaign_id.hash()
		var before := rng.state
		while rng.randi_range(1, 100) <= plan.chance:
			before = rng.state
		stream[BattleService.STREAM] = {"seed": str(rng.seed), "state": str(before)}
		var result := b.execute(plan)
		assert_false(result.hit)
		assert_eq(foe.hp, foe.max_hp)
		assert_eq(b.ap, 1)
		assert_true(b.actor().used)
		assert_eq(b.actor().mp, b.actor().max_mp - plan.mp)
		assert_eq(b.actor().fatigue, 2 if id == "char.guard" else 0)


func _exercise(id: String, group := 0) -> void:
	var party := BattleSession.Party.new("exercise.1")
	party.team = [id]
	party.group = group
	session.train(party)
	b = session.battle
	_until(id)




func test_attack_and_move_once_each_turn_and_persist() -> void:
	var rogue: Dictionary = b.actor()
	var foe: Dictionary = b.units["enemy.short_blade.1"]
	rogue.pos = Vector2i(4, 6)
	foe.pos = Vector2i(5, 6)
	foe.hp = foe.max_hp
	assert_true(b.execute(b.preview("attack",foe.pos)).ok)
	assert_true(rogue.attacked)
	assert_false(b.preview("attack",foe.pos).ok)
	assert_true(session.save_slot(1).ok)
	assert_true(session.load_slot(1).ok)
	b = session.battle
	rogue = b.actor()
	foe = b.units["enemy.short_blade.1"]
	assert_true(rogue.attacked)
	assert_false(b.preview("attack",foe.pos).ok)
	assert_true(b.execute(b.preview("move",Vector2i(4,5))).ok)
	assert_true(rogue.moved)
	assert_false(b.preview("move",Vector2i(3,5)).ok)
	assert_true(b.execute(b.preview("end")).ok)
	for step in 8:
		if b.actor().id == "char.rogue": break
		assert_true(b.execute(b.preview("end"),b.actor().enemy).ok)
	assert_eq(b.actor().id,"char.rogue")
	assert_false(b.actor().attacked)
	assert_false(b.actor().moved)


func test_attack_skill_then_move_auto_ends_at_zero_ap() -> void:
	_reserve_battle("char.mage")
	var mage: Dictionary = b.actor()
	var foe: Dictionary = b.units["enemy.short_blade.1"]
	foe.pos = mage.pos + Vector2i.RIGHT
	foe.hp = 100
	var blast := b.preview("skill",foe.pos,[],"char.mage.1")
	assert_eq(blast.cost,2)
	assert_true(b.execute(blast).ok)
	assert_eq(b.ap,1)
	assert_true(mage.attacked)
	assert_false(b.preview("attack",foe.pos).ok)
	assert_true(b.execute(b.preview("move",mage.pos + Vector2i.UP)).ok)
	assert_ne(b.actor().id,"char.mage")
	assert_eq(b.ap,b.turn_ap(b.actor()))

func test_all_twenty_five_abilities_execute() -> void:
	for id in CharacterProgression.CATALOG.heroes:
		for n in range(1,6):
			_exercise(id)
			var k: String = id + "." + str(n)
			var u := b.actor()
			u.equipped = [k]
			u.hp -= 4
			var foe: Dictionary = b.living(true)[0]
			foe.pos = u.pos + Vector2i.RIGHT
			foe.hp = 100
			var pos: Vector2i = foe.pos
			if k in ["char.guard.2","char.priest.1","char.priest.2","char.priest.4"]: pos = u.pos
			if k == "char.rogue.2": pos = u.pos + Vector2i.DOWN
			var skill: Dictionary = CharacterProgression.CATALOG.skills[k]
			var old_mp: int = u.mp
			var plan := b.preview("skill",pos,[],k)
			assert_true(plan.ok,k + str(plan))
			var attack_skill: bool = skill.base > 0 or k in BattleService.Skills.MARKS
			assert_eq(plan.cost,2 if attack_skill else skill.ap,k + " AP cost")
			assert_eq(plan,b.preview("skill",pos,[],k))
			assert_true(b.campaign.random_streams.get(BattleService.STREAM,{}).is_empty())
			var result := b.execute(plan)
			assert_true(result.ok,k)
			assert_eq(u.mp, old_mp-skill.mp)
			assert_false(b.execute(plan).ok)
			if skill.once:
				assert_true(k in u.spent)
				_until(id)
				assert_false(b.preview("skill",pos,[],k).ok)
			elif attack_skill:
				assert_eq(b.ap,1)
				assert_true(u.attacked)
			elif skill.ap == 1:
				assert_eq(b.ap,2)
				assert_true(k in u.casts)


func test_training_roundtrip_and_replay() -> void:
	for group in 4:
		var party := BattleSession.Party.new("replay-" + str(group))
		party.group = group
		session.train(party)
		b = session.battle
		for step in 360:
			if b.phase != "active": break
			var enemy: bool = b.actor().enemy
			var plan := b.enemy_intent() if enemy else b.approach()
			if not enemy:
				for k in b.actor().equipped:
					for target in b.units.values():
						var skill := b.preview("skill",target.pos,[],k)
						if skill.ok:
							plan = skill
							break
					if plan.action == "skill": break
			assert_true(b.execute(plan,enemy).ok,str(plan))
			if step == 9:
				assert_true(session.save_slot(2).ok)
				assert_true(session.load_slot(2).ok)
				assert_eq(session.battle.units,b.units)
				assert_eq(session.battle.campaign.random_streams,b.campaign.random_streams)
				b = session.battle
		assert_true(b.phase in ["victory","defeat"], str(b.history.slice(-6)))
		assert_true(session.save_slot(3).ok)
		assert_true(session.load_slot(3).ok)
		assert_eq(session.battle.history,b.history)
		assert_eq(session.battle.phase,b.phase)
		assert_true(session.battle.campaign.applied_settlement_ids.is_empty())


func test_shield_bash_and_damage_absorption() -> void:
	_exercise("char.guard")
	var u := b.actor()
	var t: Dictionary = b.living(true)[0]
	t.pos = u.pos+Vector2i.RIGHT
	assert_true(b.execute(b.preview("skill",u.pos,[],"char.guard.2")).ok)
	assert_eq(b.Skills.shield(u),14)
	var bash := b.preview("skill",t.pos,[],"char.guard.4")
	assert_eq(bash.hits[0].bonus,4)
	b.Skills.apply_status(b,u,t,"char.priest.2",99)
	assert_false(b.execute(bash).ok)
	var result := b.execute(b.preview("skill",t.pos,[],"char.guard.4"))
	assert_eq(result.loss,0)
	assert_eq(b.Skills.shield(u),14)
	assert_eq(t.hp,t.max_hp)


func test_fire_friendly_fire_and_ice_combo() -> void:
	_exercise("char.mage")
	var u := b.actor()
	var t: Dictionary = b.living(true)[0]
	t.pos = u.pos+Vector2i.RIGHT
	b.Skills.apply_status(b,u,t,"char.mage.3")
	var fire := b.preview("skill",t.pos,[],"char.mage.5")
	assert_eq(fire.hits.size(),2)
	assert_eq(fire.hits[0].bonus,5)
	assert_eq(fire.hits[1].bonus,0)
	b.Skills.apply_status(b,u,t,"char.mage.2")
	b.Skills.apply_status(b,u,t,"char.ranger.3")
	assert_eq(b.budget(t),t.stride-2)
	var ice := b.preview("skill",t.pos,[],"char.mage.4")
	assert_eq(ice.hits[0].bonus,5)
	assert_true(b.execute(ice).ok)


func test_piercing_and_rogue_exit() -> void:
	_exercise("char.ranger")
	var foes := b.living(true)
	for i in 3: foes[i].pos = Vector2i(i+4,2)
	var ray := b.preview("skill",Vector2i(4,2),[],"char.ranger.4")
	assert_eq(ray.hits.size(),3)
	_exercise("char.rogue")
	var u := b.actor()
	var target: Dictionary = b.living(true)[0]
	target.pos = u.pos + Vector2i.RIGHT
	var exit_cell: Vector2i = u.pos + Vector2i.DOWN
	var plan := b.preview("skill",target.pos,[exit_cell],"char.rogue.4")
	assert_true(plan.ok)
	assert_true(b.execute(plan).ok)
	assert_eq(u.pos,exit_cell)
	assert_true(b.Skills.shield(u)>0)


func test_enemy_specials_and_boss_warning() -> void:
	for group in 4:
		var party := BattleSession.Party.new("special")
		party.group = group
		session.train(party)
		b = session.battle
		for enemy in b.living(true):
			if enemy.template in ["enemy.short_blade","enemy.slinger"]: continue
			_until(enemy.id)
			var pos := Vector2i(3,2)
			b.units["char.guard"].pos = pos
			enemy.pos = Vector2i(5,2)
			match enemy.template:
				"enemy.shaman": pos = Vector2i(4,2)
				"enemy.screech_bat":
					enemy.pos = Vector2i(3,3)
					pos = enemy.pos
				"enemy.ruin_devourer":
					assert_false(b.preview("special",pos).ok)
					b.Enemies.telegraph(b,enemy)
					pos = b.warning
			var plan := b.preview("special",pos)
			assert_true(plan.ok,enemy.id)
			assert_true(b.execute(plan,true).ok,enemy.id)
			if enemy.template=="enemy.shaman": assert_true(pos in b.mud.area)
			if enemy.template=="enemy.ruin_devourer": assert_eq(enemy.mp,25)
			enemy.pos = Vector2i(11,enemy.index)


func test_boss_summon_clock_and_roundtrip() -> void:
	var party := BattleSession.Party.new("boss.timing")
	party.group = 3
	session.train(party)
	b = session.battle
	while b.round_number <= 3:
		assert_eq(b.summons,0)
		assert_true(b.execute(b.preview("end"),b.actor().enemy).ok)
	assert_eq(b.summons,2)
	assert_eq(b.order.size(),9)
	assert_true(session.save_slot(1).ok)
	assert_true(session.load_slot(1).ok)
	assert_eq(session.battle.units,b.units)
	assert_eq(session.battle.warning,b.warning)
	b.units[b.Enemies.BOSS].hp = 64
	while b.round_number < 6:
		assert_true(b.execute(b.preview("end"),b.actor().enemy).ok)
	assert_eq(b.summons,5)
	assert_eq(b.occupied().size(),12)


func test_marked_judgment_and_different_turn_skills() -> void:
	_exercise("char.priest")
	var u := b.actor()
	var t: Dictionary = b.living(true)[0]
	u.hp -= 12
	var mark := b.preview("skill",t.pos,[],"char.priest.3")
	assert_true(b.execute(mark).ok)
	assert_true(t.effects.has("char.priest.3"))
	assert_true(b.execute(b.preview("end")).ok)
	for step in 8:
		if b.actor().id == u.id: break
		assert_true(b.execute(b.preview("end"),b.actor().enemy).ok)
	assert_eq(b.actor().id,u.id)
	var judgment := b.preview("skill",t.pos,[u.pos],"char.priest.5")
	assert_true(judgment.ok,str(judgment))
	assert_eq(judgment.hits[0].bonus,4)
	assert_eq(judgment.recipient,u.id)
	var result := b.execute(judgment)
	assert_true(result.ok)
	assert_eq(u.hp,u.max_hp-12+(9 if result.hit else 0))
	assert_eq(u.mp,u.max_mp-11)


func test_training_can_cancel_load_without_replacing_state() -> void:
	_exercise("char.mage")
	assert_true(session.save_slot(1).ok)
	var path := session.saves.get_slot_path(1)
	var raw: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(path))
	raw.state.quest_states[BattleSession.KEY].config.team = ["char.mage","char.mage"]
	var file := FileAccess.open(path,FileAccess.WRITE)
	file.store_string(JSON.stringify(raw))
	file.close()
	assert_false(session.load_slot(1).ok)
	assert_true(b==session.battle)


func test_spell_ward_and_screech_cost_rejection() -> void:
	_exercise("char.mage")
	var mage := b.actor()
	var enemy: Dictionary = b.living(true)[0]
	b.Skills.apply_status(b,enemy,mage,"screech")
	var mp: int = mage.mp
	b.ap = 2
	assert_false(b.preview("skill",enemy.pos,[],"char.mage.5").ok)
	assert_eq(mage.mp,mp)
	assert_true(mage.effects.has("screech"))
	assert_false(b.preview("skill",enemy.pos,[],"char.mage.2").ok)
	b.ap = 3
	var frost := b.preview("skill",enemy.pos,[],"char.mage.2")
	assert_eq(frost.cost,3)
	assert_true(b.execute(frost).ok)
	assert_false(mage.effects.has("screech"))
	assert_eq(mage.mp,mp-7)


func test_prayer_bonus_only_from_own_blessing() -> void:
	var party := BattleSession.Party.new("prayer")
	session.train(party)
	b = session.battle
	_until("char.priest")
	var priest := b.actor()
	var guard: Dictionary = b.units["char.guard"]
	var ranger: Dictionary = b.units["char.ranger"]
	guard.pos = Vector2i(3,7)
	ranger.pos = Vector2i(2,6)
	guard.hp -= 35
	ranger.hp -= 35
	b.Skills.apply_status(b,priest,guard,"char.priest.2",8)
	b.Skills.apply_status(b,ranger,ranger,"char.rogue.4",8)
	var before: Dictionary = guard.effects.duplicate(true)
	var plan := b.preview("skill",priest.pos,[],"char.priest.4")
	assert_eq(plan.heals[guard.id],22,"blessing gives 12 base healing before level scaling")
	assert_eq(plan.heals[ranger.id],16)
	assert_true(b.execute(plan).ok)
	assert_eq(guard.hp,guard.max_hp-13)
	assert_eq(guard.effects,before)


func test_priest_first_rescue_only_once_per_battle() -> void:
	_reserve_battle("char.priest")
	var priest := b.actor()
	priest.hp -= 4
	var guard: Dictionary = b.units["char.guard"]
	guard.pos = priest.pos + Vector2i.RIGHT
	for attempt in 2:
		b._hurt(guard,guard.hp)
		var plan := b.preview("aid",guard.pos)
		assert_eq(priest.hp,priest.max_hp-(4 if attempt==0 else 2))
		assert_true(b.execute(plan).ok)
		assert_eq(guard.hp,3 if attempt==0 else 1)
		assert_eq(priest.hp,priest.max_hp-2)
		assert_true(b.execute(b.preview("end")).ok)
		_until(priest.id)


func test_arcane_boss_kill_preview_excludes_explosion() -> void:
	_exercise("char.mage",3)
	var mage := b.actor()
	mage.equipped = ["char.mage.1"]
	var boss: Dictionary = b.units[b.Enemies.BOSS]
	boss.pos = mage.pos + Vector2i.RIGHT
	boss.hp = 1
	var plan := b.preview("skill",boss.pos)
	assert_true(plan.ok)
	assert_false(plan.has("splash"),"boss death cancels secondary damage")
	assert_true(b.execute(plan).ok)
	assert_eq(mage.hp,mage.max_hp)


func test_mud_does_not_hide_equal_length_dry_path() -> void:
	# The first BFS branch goes north through mud. East then north stays dry.
	b.mud = {"area":[Vector2i(2,5)],"source":"test","until":2}
	var target := Vector2i(4,3)
	var plan := b.preview("move",target)
	assert_true(plan.ok,"legal five-step detour remains selectable")
	assert_true(b.reachable().has(target))
	if plan.ok:
		assert_false(plan.route.has(Vector2i(2,5)))
		assert_eq(plan.route,b.reachable()[target])
		assert_true(b.execute(plan).ok)


func test_training_rejects_truncated_action_history() -> void:
	_exercise("char.guard")
	assert_true(b.execute(b.preview("end")).ok)
	assert_true(session.save_slot(2).ok)
	var path := session.saves.get_slot_path(2)
	var raw: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(path))
	raw.state.quest_states[BattleSession.KEY].journal.pop_back()
	var file := FileAccess.open(path,FileAccess.WRITE)
	file.store_string(JSON.stringify(raw))
	file.close()
	assert_false(session.load_slot(2).ok,"truncated replay should not silently rewind one unit")
	assert_true(session.battle==b)


func test_refresh_shield_only_previews_actual_gain() -> void:
	_exercise("char.guard")
	var guard := b.actor()
	b.Skills.apply_status(b,guard,guard,"char.guard.2",8)
	var plan := b.preview("skill",guard.pos,[],"char.guard.2")
	assert_eq(plan.shield_gain,6)
	assert_true(b.execute(plan).ok)
	assert_eq(b.Skills.shield(guard),14)
	assert_eq(guard.effects["char.guard.2"].until,b.round_number+1)


func test_expired_shock_does_not_retarget() -> void:
	_exercise("char.guard",3)
	_until("enemy.ruin_devourer")
	var guard: Dictionary = b.units["char.guard"]
	b.Enemies.telegraph(b,b.actor())
	var original := b.warning
	assert_eq(original,guard.pos)
	guard.pos += Vector2i.LEFT * 2
	assert_false(b.preview("special",original).ok)
	assert_false(b.preview("special",guard.pos).ok)
	assert_eq(b.actor().mp,30)
	assert_eq(b.warning,original)


func test_normal_victory_removes_tactical_buffs_only() -> void:
	_exercise("char.mage")
	var mage := b.actor()
	mage.mp -= 5
	var remaining: int = mage.mp
	mage.weak = 2
	b.Skills.apply_status(b,mage,mage,"char.priest.2",7)
	var foes := b.living(true)
	for i in [1,2]: b._hurt(foes[i],foes[i].hp)
	foes[0].pos = mage.pos + Vector2i.RIGHT
	foes[0].hp = 1
	for step in 3:
		if b.phase != "active": break
		assert_true(b.execute(b.preview("attack",foes[0].pos)).ok)
	assert_eq(b.phase,"victory")
	assert_true(mage.effects.is_empty())
	assert_eq(mage.mp,remaining)
	assert_eq(mage.weak,2)


func test_legacy_exercise_can_be_upgraded_on_save() -> void:
	_exercise("char.ranger")
	assert_true(session.save_slot(2).ok)
	var path := session.saves.get_slot_path(2)
	var raw: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(path))
	var data: Dictionary = raw.state.quest_states[BattleSession.KEY]
	data.erase("digest")
	data.exercise = 1
	var file := FileAccess.open(path,FileAccess.WRITE)
	file.store_string(JSON.stringify(raw))
	file.close()
	assert_true(session.load_slot(2).ok)
	assert_eq(session.battle.units,b.units)
	assert_true(session.save_slot(2).ok)
	var saved: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(path))
	assert_true(saved.state.quest_states[BattleSession.KEY].has("digest"))
