@tool
extends McpTestSuite

const Rescue = preload("res://scripts/application/rescue_session.gd")
const Route = preload("res://tests/rescue_route.gd")
const Check = Rescue.Check
const GUARD := "char.guard"
const MAGE := "char.mage"
const ROGUE := "char.rogue"
var r: Rescue
var root: String


func suite_name() -> String:
	return "p4_rescue"


func setup() -> void:
	root = "user://p4_tests/" + str(Time.get_ticks_usec())
	r = Rescue.new(root)
	r.state.campaign_id = "test.p4.0"


func teardown() -> void:
	for folder in [root + "/manual",root + "/auto",root]:
		var path := ProjectSettings.globalize_path(folder)
		if not DirAccess.dir_exists_absolute(path): continue
		for file in DirAccess.get_files_at(path): DirAccess.remove_absolute(path.path_join(file))
		DirAccess.remove_absolute(path)


func _force_die(state: CampaignState, die: int, stream := "explore.rescue_01") -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 9123
	for i in 500:
		var before := rng.state
		if rng.randi_range(1,20) != die: continue
		state.random_streams[stream] = {"state":str(before),"seed":str(rng.seed),
			"algorithm":CampaignState.RANDOM_ALGORITHM, "engine_version":CampaignState.RANDOM_ENGINE_VERSION}
		return
	assert_true(false)


func _win(node: String) -> void:
	assert_true(r.deploy(node))
	assert_eq(Route.play(r.battle),"victory")
	assert_true(r.finish_victory())


func _to_shelter() -> void:
	_win("opening")
	assert_true(r.investigate("camp",MAGE,1))
	assert_true(r.investigate("valley",GUARD,0))


func _to_ritual(recruit := "char.ranger") -> void:
	_to_shelter()
	_win("shelter")
	assert_true(r.investigate("testimony",r.eligible()[0],1))
	assert_true(r.reinforce(recruit))


func test_definitions_and_routes() -> void:
	assert_true(Rescue.Definition.validate_definition().is_empty())
	for map in Rescue.MAPS.values():
		var grid := BattleGrid.new(map)
		var paths := grid.paths(Vector2i(1,2),{},120)
		for entry in map.deployment: assert_true(paths.has(entry.pos))
		if not map.ambush.is_empty(): assert_true(paths.has(map.ambush.pos))
		if not map.boss_id.is_empty():
			assert_false(grid.open(map.cage))
			for d in BattleGrid.DIRECTIONS: assert_true(paths.has(map.cage+d))
			assert_true(paths.has(map.safe_point))
	assert_false(r.deploy("ritual"))
	assert_false(r.investigate("camp",MAGE,0))
	assert_false(r.reinforce("char.priest"))
	assert_true(r.state.random_streams.is_empty())


func test_natural_rolls_and_unbounded_modifiers() -> void:
	assert_eq(Check.outcome(1,99,10),"fumble")
	assert_eq(Check.outcome(20,-99,10),"critical")
	assert_eq(Check.outcome(10,9,19),"success")
	assert_eq(Check.outcome(10,-7,4),"failure")
	var plan := Check.preview(r.state,GUARD,["过河",5,"endurance"],10)
	assert_eq(plan.modifier,-1)
	assert_eq(plan.specialty,2)
	r.state.member_states[GUARD].injury = 1
	assert_eq(Check.preview(r.state,GUARD,["过河",5,"endurance"],10).bonus,-1)


func test_all_mandatory_event_outcomes() -> void:
	for die in [1,2,18,20]:
		r = Rescue.new(root)
		r.state.campaign_id = "test.p4.0"
		_win("opening")
		for node in ["camp","valley","testimony"]:
			if node == "testimony": _win("shelter")
			var actor: String = r.eligible()[0]
			var m: Dictionary = r.state.member_states[actor]
			var before := m.duplicate(true)
			_force_die(r.state,die)
			var streams := r.state.random_streams.duplicate(true)
			assert_false(r.investigate(node,"char.priest",0))
			assert_false(r.preview_event(node,actor,0).is_empty())
			assert_eq(r.state.random_streams,streams)
			assert_true(r.investigate(node,actor,0))
			assert_false(r.investigate(node,actor,0))
			assert_eq(m.experience,before.experience + (5 if die>10 else 0))
			if node == "camp":
				assert_true(r.q.flags.first)
				assert_eq(r.q.loot,int(die>10))
			if node == "valley":
				assert_eq(m.injury,int(die==1))
				if die==2: assert_eq(m.hp,maxi(1,before.hp-4))
				assert_eq(r.q.node,"shelter")
		assert_true(r.q.flags.second and r.q.flags.trap)
		assert_true(r.reinforce("char.priest"))
		assert_true(r.deploy("ritual"))


func test_campaign_success_rewards_and_permanent_clue() -> void:
	_to_ritual()
	assert_false(r.reinforce("char.priest"))
	assert_eq(Rescue.new(root).q.party.size(),3)
	_win("ritual")
	assert_eq(r.q.node,"site")
	assert_true(r.q.flags.rescued and not r.q.flags.early)
	assert_eq(r.state.gold,155)
	assert_eq(r.state.member_states["char.priest"].experience,50)
	assert_eq(r.state.member_states["char.ranger"].experience,125)
	assert_false(r.finish_victory())
	assert_false(r.abandon())
	for id in r.state.member_states:
		var m: Dictionary = r.state.member_states[id]
		assert_eq(m.hp,CharacterProgression.max_hp(id,m))
		assert_eq(m.mp,CharacterProgression.max_mp(id,m.level))
	r.state.member_states[MAGE].mp = 2
	assert_true(r.save_slot(0).ok)
	assert_true(r.load_slot(0).ok)
	_force_die(r.state,20)
	assert_true(r.investigate("site","char.ranger",0))
	assert_eq(r.state.member_states[MAGE].mp,2)
	assert_eq(r.state.member_states["char.ranger"].experience,130)
	assert_false(r.investigate("site",MAGE,1))
	assert_true(r.state.permanent_clue_ids.has("clue.rescue_ritual"))
	assert_eq(r.q.node,"guild")
	assert_eq(r.state.gold,155)
	assert_false(r.return_home())
	assert_false(r.deploy("opening"))


func test_skip_or_fail_investigation() -> void:
	_to_ritual()
	_win("ritual")
	assert_true(r.save_slot(1).ok)
	assert_true(r.return_home())
	assert_true(r.state.permanent_clue_ids.is_empty())
	for die in [1,2]:
		assert_true(r.load_slot(1).ok)
		_force_die(r.state,die)
		var before := r.state.member_states.duplicate(true)
		assert_true(r.investigate("site","char.ranger",1))
		assert_true(r.state.permanent_clue_ids.is_empty())
		assert_eq(before,r.state.member_states)
		assert_eq(r.q.node,"guild")


func test_early_withdrawal_loot_and_recruitment() -> void:
	_win("opening")
	_force_die(r.state,20)
	assert_true(r.investigate("camp",MAGE,1))
	assert_true(r.abandon())
	assert_eq(r.q.lost,1)
	assert_eq(r.q.loot,0)
	assert_eq(r.state.member_states[MAGE].experience,35)
	assert_eq(r.state.member_states.size(),3)
	assert_true(r.join_at_guild())
	assert_false(r.join_at_guild())
	assert_eq(r.state.member_states["char.ranger"].experience,50)
	assert_eq(r.state.calendar_day,1)
	assert_eq(r.state.gold,120)
	assert_false(r.q.flags.has("trap"))
	assert_true(r.state.inventory.is_empty())
	assert_eq(r.state.quest_states["quest.relic_02"].status,"available")


func test_each_battle_wipe_retry_and_abandon() -> void:
	for node in ["opening","shelter","ritual"]:
		r = Rescue.new(root)
		r.state.campaign_id = "test.p4.0"
		if node == "shelter": _to_shelter()
		if node == "ritual": _to_ritual("char.priest")
		var members := r.state.member_states.duplicate(true)
		var rng := r.state.random_streams.duplicate(true)
		assert_true(r.deploy(node))
		assert_eq(Route.play(r.battle,true),"defeat")
		assert_eq(r.q.status,"active")
		assert_true(r.save_slot(2).ok)
		assert_true(r.load_slot(2).ok)
		assert_true(r.retry())
		assert_eq(r.battle.campaign.random_streams,rng)
		assert_eq(r.state.member_states,members)
		assert_eq(Route.play(r.battle,true),"defeat")
		assert_true(r.abandon())
		assert_eq(r.q.status,"failure")
		assert_eq(r.state.gold,120)
		assert_false(r.retry())
		assert_false(r.abandon())
		assert_eq(r.join_at_guild(),node != "ritual")
		assert_eq(r.state.member_states.size(),5)
		for id in r.q.party:
			var m: Dictionary = r.state.member_states[id]
			assert_true(m.injury > 0)
			assert_eq(m.hp,CharacterProgression.max_hp(id,m))


func test_active_save_restores_ambush_and_streams() -> void:
	_to_shelter()
	assert_true(r.deploy("shelter"))
	assert_true(r.battle.start())
	assert_eq(r.battle.living(true).size(),3)
	for i in 100:
		var b := r.battle
		if b.phase != "active": break
		assert_true(b.execute(Route.action(b),b.actor().enemy).ok)
		if b.phase != "active": break
		if b.units.has("enemy.raider"):
			var digest := Rescue._combat_hash(b)
			assert_true(r.save_slot(3).ok)
			assert_true(r.load_slot(3).ok)
			assert_eq(Rescue._combat_hash(r.battle),digest)
			assert_eq(r.battle.lesson(),"")
			return
	assert_true(false)


func test_cage_rolls_and_delayed_turn() -> void:
	_to_ritual()
	assert_true(r.deploy("ritual"))
	for die in [1,2,20]:
		var b := Rescue.Fight.new(CampaignState.from_dictionary(r.state.to_dictionary()),Rescue.MAPS.ritual,r.eligible())
		b.start()
		assert_eq(b.units["enemy.ritual"].hp,42)
		assert_false(b.preview("cage",b.encounter.cage,[],"0").ok)
		b.actor().pos = Vector2i(7,4)
		b.actor().hp = b.actor().max_hp
		var hp: int = b.actor().hp
		_force_die(b.campaign,die,"battle.rescue_01.cage")
		var plan := b.preview("cage",b.encounter.cage,[],"0")
		assert_true(plan.ok)
		assert_true(b.execute(plan).ok)
		assert_eq(b.ap,1)
		assert_eq(b.actor().hp,hp - (4 if die == 1 else 0))
		assert_eq(b.freed,die==20)
		assert_false(b.execute(plan).ok)
		var boss: Dictionary = b.units["enemy.ritual"]
		assert_eq(b.turn_ap(boss),2 if die==20 else 3)
		assert_eq(b.turn_ap(boss),3)
		if b.freed:
			boss.hp = 1
			boss.pos = Vector2i(7,5)
			for i in 10:
				if b.phase != "active": break
				assert_true(b.execute(b.preview("attack",boss.pos)).ok)
			assert_eq(b.phase,"victory")
			r.battle = b
			assert_true(r.finish_victory())
			assert_true(r.q.flags.early and r.q.flags.rescued)
			assert_eq(r.q.node,"site")


func test_backup_and_missing_slot_keep_live_run() -> void:
	assert_true(r.save_slot(1).ok)
	_win("opening")
	assert_true(r.save_slot(1).ok)
	var path := r.saves.get_slot_path(1)
	var payload: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(path))
	payload.state.gold = 1000
	var file := FileAccess.open(path, FileAccess.WRITE)
	file.store_string(JSON.stringify(payload))
	file.close()
	assert_false(r.load_slot(3).ok)
	assert_eq(r.q.node,"camp")
	var restored := r.load_slot(1)
	assert_true(restored.ok and restored.recovered)
	assert_eq(r.q.node,"opening")
	assert_eq(r.state.gold,120)


func test_reduced_roster_keeps_deployed_rewards_and_carries_magic() -> void:
	assert_true(r.deploy("opening"))
	assert_eq(Route.play(r.battle),"victory")
	var spent: int = r.battle.units[MAGE].mp
	r.battle.units[ROGUE].retired = true
	r.battle.units[ROGUE].hp = 0
	assert_true(r.finish_victory())
	assert_false(r.investigate("camp",ROGUE,0))
	assert_true(r.investigate("camp",MAGE,0))
	assert_true(r.investigate("valley",GUARD,0))
	assert_true(r.deploy("shelter"))
	assert_false(r.battle.units.has(ROGUE))
	assert_eq(r.battle.units[MAGE].mp,spent)
	assert_true(r.battle.start())
	assert_true(r.battle.needs_explanation())
	assert_true(r.battle.execute(r.battle.preview("lesson"),r.battle.actor().enemy).ok)
	assert_eq(r.battle.lesson(),"char.guard.1")
	assert_false(r.cancel_deployment())
	assert_eq(r.state.member_states[ROGUE].experience,30)


func test_early_clear_waits_for_all_lessons() -> void:
	_to_shelter()
	assert_true(r.deploy("shelter"))
	var b := r.battle
	b.start()
	for u in b.living(true): u.hp = 0
	for skill in Rescue.Fight.LESSONS:
		assert_eq(b.phase,"active")
		assert_eq(b.lesson(),skill)
		assert_true(b.needs_explanation())
		assert_false(b.units.has("enemy.raider"))
		assert_true(b.execute(b.preview("lesson"),b.actor().enemy).ok)
	assert_eq(b.living(true).size(),1)
	assert_eq(b.units["enemy.raider"].pos,Vector2i(10,7))
	assert_false(b.preview("lesson").ok)


func test_low_health_and_withdrawal_from_every_map_node() -> void:
	for node in ["opening","camp","valley","shelter","testimony","reinforce","ritual"]:
		var run := Rescue.new(root)
		run.state.campaign_id = "test.p4.0"
		for i in 7:
			if run.q.node == node: break
			match run.q.node:
				"opening","shelter":
					assert_true(run.deploy(run.q.node))
					assert_eq(Route.play(run.battle),"victory")
					assert_true(run.finish_victory())
				"camp": assert_true(run.investigate("camp",MAGE,1))
				"valley": assert_true(run.investigate("valley",GUARD,0))
				"testimony": assert_true(run.investigate("testimony",run.eligible()[0],1))
				"reinforce": assert_true(run.reinforce("char.priest"))
		assert_eq(run.q.node,node)
		assert_true(run.abandon())
		assert_false(run.abandon())
		assert_eq(run.q.status,"withdrawn")
		assert_eq(run.q.node,"guild")
		assert_eq(run.state.gold,120)
		assert_eq(run.join_at_guild(), node not in ["reinforce","ritual"])
	r = Rescue.new(root)
	r.state.campaign_id = "test.p4.0"
	_win("opening")
	assert_true(r.investigate("camp",MAGE,1))
	r.state.member_states[GUARD].hp = 2
	_force_die(r.state,2)
	assert_true(r.investigate("valley",GUARD,0))
	assert_eq(r.state.member_states[GUARD].hp,1)
	assert_true(r.deploy("shelter"))


func test_success_loot_survives_save_once() -> void:
	_win("opening")
	_force_die(r.state,20)
	assert_true(r.investigate("camp",MAGE,1))
	_force_die(r.state,20)
	assert_true(r.investigate("valley",GUARD,0))
	_win("shelter")
	assert_true(r.investigate("testimony",r.eligible()[0],1))
	assert_true(r.reinforce("char.ranger"))
	_win("ritual")
	assert_true(r.save_slot(1).ok)
	assert_true(r.load_slot(1).ok)
	assert_eq(r.state.inventory["item.root"],1)
	assert_true(r.return_home())
	assert_eq(r.state.inventory["item.root"],1)
	assert_eq(r.q.loot,0)
