@tool
extends McpTestSuite

const Session = preload("res://scripts/application/rescue_session.gd")
const Route = preload("res://tests/rescue_route.gd")
const Guild = Session.Guild
const Trip = Session.Trip
const TEAM := ["char.guard","char.mage","char.ranger","char.priest"]
const BOSS := BattleService.Enemies.BOSS
var root: String
var r: Session
var s: CampaignState:
	get: return r.state


func suite_name() -> String:
	return "p6_campaign"


func setup() -> void:
	root = "user://p6_tests/" + str(Time.get_ticks_usec())
	r = Session.new(root)
	s.campaign_id = "test.p4.0"


func teardown() -> void:
	for folder in [root+"/manual",root+"/auto",root]:
		var path := ProjectSettings.globalize_path(folder)
		if not DirAccess.dir_exists_absolute(path): continue
		for file in DirAccess.get_files_at(path): DirAccess.remove_absolute(path.path_join(file))
		DirAccess.remove_absolute(path)


func _act(action: String, args := {}) -> void:
	var plan := Guild.plan(s,action,args)
	assert_true(plan.ok,action+" "+plan.get("message",""))
	assert_true(r.commit_guild(plan).ok)


func _fight(node: String) -> bool:
	assert_true(r.deploy(node))
	var result := Route.play(r.battle)
	assert_eq(result,"victory",node)
	if result != "victory": return false
	assert_true(r.finish_victory())
	return true


func _rescue(with_clue := false) -> void:
	_fight("opening")
	assert_true(r.investigate("camp",TEAM[1],1))
	assert_true(r.investigate("valley",TEAM[0],0))
	_fight("shelter")
	assert_true(r.investigate("testimony",TEAM[1],1))
	assert_true(r.reinforce(TEAM[2]))
	_fight("ritual")
	if with_clue: _die(20,"explore.rescue_01")
	assert_true(r.investigate("site",TEAM[1],1))
	_act("rest")
	_act("witch")


func _depart() -> void:
	for id in TEAM:
		if s.member_states[id].injury: _act("treat",{"id":id})
		while Guild.plan(s,"upgrade",{"id":id}).ok: _act("upgrade",{"id":id})
	_act("depart",{"team":TEAM,"leader":TEAM[2],"meal":"","supplies":{}})


func test_campaign_success() -> void:
	_rescue()
	_depart()
	_act("observe",{"id":TEAM[2]})
	_act("explore",{"id":TEAM[1]})
	if not _fight("outpost"): return
	_act("explore",{"id":TEAM[2],"node":1})
	if Guild.phase(s) == "away" and not _fight(r.current_node()): return
	_act("rest")
	_depart()
	if not _fight("ruins"): return
	if not _fight("elite"): return
	var before := s.gold
	if not _fight("final"): return
	assert_eq(s.inventory.get(Trip.BOX),1)
	assert_eq(s.gold,before + 80)
	_reload()
	assert_eq(s.gold,before + 80)
	assert_eq(Guild.phase(s),"ending")
	assert_eq(s.quest_states[Trip.RUINS].status,"success")


func _reload() -> void:
	assert_true(r.save_slot(1).ok,"save " + r.current_node())
	assert_true(r.load_slot(1).ok,"load " + r.current_node())


func test_no_box_clear() -> void:
	_rescue()
	_depart()
	_act("withdraw")
	_act("rest")
	_depart()
	assert_false(s.quest_states[Trip.RUINS].box)
	for node in ["ruins","elite","final"]:
		for id in TEAM:
			if Guild.plan(s,"upgrade",{"id":id}).ok: _act("upgrade",{"id":id})
		if not _fight(node): return
	assert_eq(Guild.phase(s),"ending")
	_reload()
	assert_eq(s.quest_states[Trip.RUINS].status,"success")


func test_bad_end_and_retry() -> void:
	assert_true(r.abandon())
	for action in ["rest","recruit","witch"]: _act(action)
	_depart()
	_act("withdraw")
	_act("rest")
	_depart()
	var before := s.gold
	assert_true(r.deploy("ruins"))
	assert_eq(Route.play(r.battle,true),"defeat")
	assert_eq(Guild.phase(s),"away")
	_reload()
	assert_true(r.retry())
	assert_eq(r.battle.phase,"deployment")
	assert_eq(Route.play(r.battle,true),"defeat")
	assert_true(r.abandon())
	assert_false(r.retry())
	_reload()
	assert_eq(s.gold,before)
	assert_eq(Guild.phase(s),"ending")
	assert_eq(s.quest_states[Trip.RUINS].status,"failure")
	assert_false(Guild.plan(s,"rest").ok)


func test_breakout() -> void:
	_rescue()
	_depart()
	_act("observe",{"id":TEAM[2]})
	if not _fight("outpost"): return
	_act("breakout")
	assert_true(r.deploy("breakout"))
	r.battle.start()
	var saved := false
	for i in 240:
		var b := r.battle
		if b.phase != "active": break
		var plan := Route.action(b)
		if not b.actor().enemy:
			var leave := b.preview("exit",b.actor().pos)
			if leave.ok: plan = leave
			elif b.living(true).is_empty():
				if b.actor().moved:
					plan = b.preview("end")
				else:
					var routes := b.grid.paths(b.actor().pos,b.occupied(),120)
					for pos in b.encounter.exits:
						if not routes.has(pos) or routes[pos].is_empty(): continue
						plan = b.preview("move",routes[pos][mini(routes[pos].size(),b.budget(b.actor()))-1])
						break
		assert_true(b.execute(plan,b.actor().enemy).ok)
		if b.escaped.size() == 1 and not saved:
			saved = true
			_reload()
	assert_eq(r.battle.phase,"victory")
	assert_eq(r.battle.escaped.size(),4)
	assert_true(saved)
	assert_true(r.finish_victory())
	assert_eq(s.inventory.get(Trip.BOX),1)


func _die(die: int, stream := "explore.relic_02") -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 144
	for i in 500:
		var before := rng.state
		if rng.randi_range(1,20) != die: continue
		s.random_streams[stream] = {"state":str(before),"seed":str(rng.seed),"algorithm":CampaignState.RANDOM_ALGORITHM,"engine_version":CampaignState.RANDOM_ENGINE_VERSION}
		return
	assert_true(false)


func test_detour_branches_and_clue_retention() -> void:
	_rescue()
	_depart()
	_act("observe",{"id":TEAM[2]})
	_die(20)
	_act("explore",{"id":TEAM[1]})
	assert_false(Guild.plan(s,"explore",{"id":TEAM[1]}).ok)
	if not _fight("outpost"): return
	_reload()
	var gold := s.gold
	_act("withdraw")
	assert_false(s.inventory.has(Trip.BOX))
	_act("rest")
	_act("archive",{"item":"story.sealed_archive"})
	assert_false(Trip.understood(s))
	for die in [1,2,19,20]:
		assert_true(r.load_slot(1).ok)
		_die(die)
		_act("explore",{"id":TEAM[2],"node":1})
		if die < 3:
			assert_false(Guild.plan(s,"explore",{"id":TEAM[2]}).ok)
			if not _fight("detour_critical" if die == 1 else "detour_normal"): return
		assert_eq(s.gold,gold+55)
		assert_eq(Guild.phase(s),"night")
		assert_false(r.finish_victory())
		assert_eq(s.inventory[Trip.BOX],1)


func _field(node: String) -> Session.Fight:
	assert_true(r.abandon())
	for action in ["rest","recruit","witch"]: _act(action)
	if node in ["ruins","elite","final"]:
		_depart()
		_act("withdraw")
		_act("rest")
	_depart()
	var t: Dictionary = s.quest_states[s.guild.next]
	t.node = node
	t.box = node in ["breakout","final"]
	assert_true(r.deploy(node))
	r.battle.start()
	return r.battle


func test_exit_rejects_downed_and_keeps_retired_injury() -> void:
	var b := _field("breakout")
	while b.actor().enemy: b.execute(b.preview("end"),true)
	var u := b.actor()
	assert_false(u.enemy)
	u.pos = Vector2i(3,4)
	assert_true(b.execute(b.preview("move",b.encounter.exits[0])).ok)
	assert_eq(b.living(true).size(),6)
	for other in b.living(false):
		if other.id != u.id: b._hurt(other,other.hp)
	var ap := b.ap
	assert_false(b.preview("exit",u.pos).ok)
	assert_eq(b.ap,ap)
	for other in b.units.values():
		if not other.dying: continue
		other.dying = 0
		other.retired = true
	assert_true(b.execute(b.preview("exit",u.pos)).ok)
	assert_eq(b.living(true).size(),6)
	assert_true(r.finish_victory())
	for id in TEAM:
		if id == u.id: continue
		assert_eq(s.member_states[id].injury,2)
		assert_eq(s.member_states[id].hp,CharacterProgression.max_hp(id,s.member_states[id]))


func test_elite_is_only_target_and_retired_stays_out() -> void:
	var b := _field("elite")
	var leader: Dictionary = b.units[TEAM[2]]
	leader.hp = 0
	leader.retired = true
	b.units[b.encounter.target_id].hp = 0
	assert_true(b.execute(b.preview("end"),b.actor().enemy).ok)
	assert_eq(b.living(true).size(),2)
	assert_true(r.finish_victory())
	_reload()
	assert_true(r.deploy("final"))
	assert_false(r.battle.units.has(TEAM[2]))
	assert_eq(r.battle.living(false).size(),3)


func test_forced_waves_clock_and_blocked_spawn() -> void:
	var b := _field("final")
	b.units[TEAM[0]].pos = Vector2i(9,4)
	for i in 5: b._next_round()
	assert_eq(b.round_number,6)
	assert_eq(b.wave,3)
	assert_eq(b.living(true).size(),10)
	assert_eq(b.units[BOSS].pos,Vector2i(8,4))
	assert_eq(b.summon_clock,0)
	b.units[BOSS].hp = 60
	for i in 2: b._next_round()
	assert_eq(b.summons,0)
	b._next_round()
	assert_eq(b.summons,3)
	b._next_round()
	b._next_round()
	assert_eq(b.summons,6)


func test_early_waves_and_device() -> void:
	var b := _field("final")
	for stage in [1,2]:
		for enemy in b.living(true): b._hurt(enemy,enemy.hp)
		assert_false(b._objective_met())
		assert_eq(b.wave,stage)
		b._next_round()
		assert_eq(b.wave,stage+1)
	assert_eq(b.round_number,3)
	var u := b.actor()
	var boss: Dictionary = b.units[BOSS]
	var at := b.encounter.device
	u.pos = at+Vector2i.LEFT
	for story in Trip.ARCHIVES:
		assert_false(b.preview("device",at).ok)
		b.campaign.applied_settlement_ids.append(story)
	u.pos += Vector2i.UP
	assert_false(b.preview("device",at).ok)
	u.pos -= Vector2i.UP
	var plan := b.preview("device",at)
	var ap := b.ap
	var hit := b.attack_stats(boss,u,12)
	assert_true(b.execute(plan).ok)
	assert_eq(b.ap,ap-1)
	assert_false(b.trip.box)
	assert_false(b.preview("device",at).ok)
	assert_eq(b.budget(boss),0)
	assert_eq(b.damage(boss,u,12),floori(hit.damage*0.5))
	assert_eq(b.damage(u,boss,8),6)
	assert_eq(boss.hp,130)
	b._next_round()
	assert_true(boss.bound)
	b._next_round()
	assert_false(boss.has("bound"))
	assert_eq(b.summon_clock,2)
	assert_eq(b.attack_stats(boss,u,12),hit)


func test_seven_maps_valid() -> void:
	assert_eq(Trip.MAPS.size(),7)
	for map in Trip.MAPS.values():
		var grid := BattleGrid.new(map)
		var paths := grid.paths(map.starts[0],{},120)
		var taken := []
		for pos in map.starts:
			assert_true(paths.has(pos) and pos not in taken)
			taken.append(pos)
		for group in [map.deployment] + map.waves:
			for entry in group:
				assert_true(entry.template in CharacterProgression.CATALOG.enemies)
				assert_true(paths.has(entry.pos) and entry.pos not in taken)
				taken.append(entry.pos)
		for pos in map.exits: assert_true(paths.has(pos))
		if map.device.x >= 0:
			assert_false(grid.open(map.device))
			for d in BattleGrid.DIRECTIONS: assert_true(paths.has(map.device+d))


func test_archive_device_replay_and_retry() -> void:
	_rescue(true)
	_act("archive",{"item":"story.rescue_archive","id":"char.rogue"})
	assert_false(Guild.plan(s,"archive",{"item":"story.rescue_archive","id":"char.mage"}).ok)
	_depart()
	_act("observe",{"id":TEAM[2]})
	_die(20)
	_act("explore",{"id":TEAM[1]})
	if not _fight("outpost"): return
	_die(20)
	_act("explore",{"id":TEAM[2],"node":1})
	_act("rest")
	_act("archive",{"item":"story.sealed_archive"})
	assert_true(Trip.understood(s))
	_depart()
	assert_false(s.inventory.has(Trip.BOX))
	if not _fight("ruins"): return
	if not _fight("elite"): return
	assert_true(r.deploy("final"))
	r.battle.start()
	for step in 300:
		var b := r.battle
		if b.phase != "active" or b.bound_until: break
		var plan := Route.action(b)
		if not b.actor().enemy and b.wave == 3:
			var cast := b.preview("device",b.encounter.device)
			if cast.ok: plan = cast
			elif b.ap > 1:
				for d in BattleGrid.DIRECTIONS:
					var move := b.preview("move",b.encounter.device+d)
					if move.ok:
						plan = move
						break
		assert_true(b.execute(plan,b.actor().enemy).ok)
	assert_true(r.battle.bound_until > 0)
	_reload()
	assert_false(r.battle.trip.box)
	assert_true(r.battle.units[BOSS].bound)
	assert_eq(Route.play(r.battle,true),"defeat")
	assert_true(r.retry())
	assert_true(r.battle.start())
	assert_eq(r.battle.wave,1)
	assert_eq(r.battle.bound_until,0)
	assert_true(r.battle.trip.box)
	assert_eq(r.battle.living(true).size(),6)
