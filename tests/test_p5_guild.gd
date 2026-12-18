@tool
extends McpTestSuite

const Session = preload("res://scripts/application/rescue_session.gd")
const Guild = Session.Guild
const Market = Guild.Economy
const Trip = Guild.Departure
const GUARD := "char.guard"
const MAGE := "char.mage"
const RANGER := "char.ranger"
var session: Session
var s: CampaignState:
	get: return session.state
var root: String


func suite_name() -> String:
	return "p5_guild"


func setup() -> void:
	root = "user://p5_tests/" + str(Time.get_ticks_usec())
	session = Session.new(root)
	session.state.campaign_id = "p5.tests"
	assert_true(session.abandon())


func teardown() -> void:
	for folder in [root+"/manual",root+"/auto",root]:
		var path := ProjectSettings.globalize_path(folder)
		if not DirAccess.dir_exists_absolute(path): continue
		for file in DirAccess.get_files_at(path): DirAccess.remove_absolute(path.path_join(file))
		DirAccess.remove_absolute(path)


func _act(action: String, args := {}) -> void:
	var quote := Guild.plan(s,action,args)
	assert_true(quote.ok)
	if not quote.ok: return
	assert_true(session.commit_guild(quote).ok)
	assert_false(session.commit_guild(quote).ok)


func _day() -> void:
	_act("rest")
	if Guild.phase(s)=="recruit": _act("recruit")
	_act("witch")
	assert_eq(Guild.phase(s),"day")


func _roundtrip() -> void:
	var before: Dictionary = JSON.parse_string(JSON.stringify(s.to_dictionary()))
	assert_true(session.save_slot(1).ok)
	assert_true(session.load_slot(1).ok)
	assert_eq(JSON.parse_string(JSON.stringify(s.to_dictionary())),before)


func _party(ids: Array, meal := "", supplies := {}) -> Dictionary:
	return {"team":ids,"leader":ids.front() if ids else "","meal":meal,"supplies":supplies}


func test_old_guild_save_and_required_story_order() -> void:
	assert_false(s.to_dictionary().has("guild"))
	_roundtrip()
	assert_false(Guild.plan(s,"build").ok)
	assert_false(Guild.plan(s,"witch").ok)
	assert_true(Guild.plan(s,"rest").ok)
	assert_eq(s.calendar_day,1)
	_act("rest")
	_roundtrip()
	assert_eq(Guild.phase(s),"recruit")
	assert_false(Guild.plan(s,"witch").ok)
	assert_false(Guild.plan(s,"rest").ok)
	_act("recruit")
	assert_eq(s.member_states[RANGER].experience,50)
	assert_false(Guild.plan(s,"depart",_party([RANGER])).ok)
	_roundtrip()
	_act("witch")
	assert_eq(s.calendar_day,2)
	assert_eq(s.inventory["item.herb"],1)
	assert_eq(s.gold,120)
	assert_false(Guild.plan(s,"witch").ok)
	assert_false(Guild.plan(s,"recruit").ok)


func test_zero_gold_full_injuries_no_meal_to_next_quest() -> void:
	assert_true(session.join_at_guild())
	s.gold = 0
	for m in s.member_states.values():
		m.injury = 2
		m.hp = 1
	s.member_states[MAGE].mp = 3
	for i in 3:
		var before := s.to_dictionary()
		var quote := Guild.plan(s,"rest")
		assert_true(quote.ok)
		assert_eq(s.to_dictionary(),before)
		assert_true(session.commit_guild(quote).ok)
		_roundtrip()
		assert_false(session.commit_guild(quote).ok)
		if i == 0: _act("witch")
		if i < 2:
			assert_false(Guild.plan(s,"dispatch",{"id":GUARD}).ok)
			assert_false(Guild.plan(s,"depart",_party([GUARD])).ok)
			assert_eq(s.member_states[GUARD].nights,i+1)
		assert_eq(s.gold,0)
	for id in s.member_states:
		var m: Dictionary = s.member_states[id]
		assert_eq(m.injury,0)
		assert_eq(m.hp,CharacterProgression.max_hp(id,m))
	assert_eq(s.member_states[MAGE].mp,3)
	assert_eq(s.calendar_day,4)
	_act("depart",_party([GUARD]))
	assert_eq(s.quest_states[Trip.RELIC].node,"border")
	assert_eq(s.calendar_day,4)
	assert_false(Guild.plan(s,"rest").ok)
	_roundtrip()


func test_personal_recovery_counters_and_no_free_heal() -> void:
	_day()
	for id in [GUARD,MAGE]:
		s.member_states[id].injury = 2
		s.member_states[id].hp = 1
	s.member_states[MAGE].nights = 2
	_act("rest")
	assert_eq(s.member_states[GUARD].nights,1)
	assert_eq(s.member_states[MAGE].hp,10)
	s.member_states[MAGE].hp = 4
	_roundtrip()
	_act("rest")
	assert_eq(s.member_states[MAGE].hp,4)
	assert_eq(s.member_states[GUARD].nights,2)
	assert_false(s.completed_tutorial_ids.has("tutorial.clinic"))


func test_dispatch_and_build_at_night_only() -> void:
	_day()
	s.member_states[GUARD].injury = 1
	s.member_states[GUARD].hp = 2
	s.member_states[MAGE].mp = 0
	_act("build")
	assert_eq(s.gold,60)
	assert_false(Guild.plan(s,"build").ok)
	_act("dispatch",{"id":GUARD})
	assert_eq(s.gold,60)
	assert_false(Guild.plan(s,"dispatch",{"id":MAGE}).ok)
	assert_false(Guild.plan(s,"depart",_party([GUARD])).ok)
	assert_true(Guild.plan(s,"depart",_party([MAGE])).ok)
	_roundtrip()
	assert_eq(s.guild.survey,"building")
	assert_eq(s.guild.dispatch.member,GUARD)
	_act("rest")
	_roundtrip()
	assert_eq(s.gold,80)
	assert_eq(s.member_states[GUARD].injury,1)
	assert_eq(s.member_states[GUARD].hp,10)
	assert_eq(s.member_states[MAGE].mp,30)
	assert_eq(s.guild.survey,"complete")
	assert_true(s.guild.dispatch.is_empty())
	assert_eq(s.guild.history.back().dispatch.reward,20)
	assert_false(Guild.plan(s,"build").ok)
	_act("rest")
	assert_eq(s.gold,80)
	_act("dispatch",{"id":GUARD})
	_act("rest")
	assert_eq(s.gold,100)
	assert_eq(s.member_states[GUARD].experience,0)


func test_dispatch_zero_balance_and_invalid_member() -> void:
	_day()
	s.gold = 0
	assert_false(Guild.plan(s,"dispatch").ok)
	assert_false(Guild.plan(s,"dispatch",{"id":"char.guest"}).ok)
	var request := Guild.plan(s,"dispatch",{"id":MAGE})
	s.member_states[MAGE].injury = 2
	assert_false(session.commit_guild(request).ok)
	_act("dispatch",{"id":GUARD})
	_act("rest")
	assert_eq(s.gold,20)
	assert_eq(s.guild.history.back().dispatch.member,GUARD)


func test_clinic_prices_healing_and_rejection() -> void:
	_day()
	s.member_states[MAGE].injury = 1
	s.member_states[MAGE].hp = 3
	s.member_states[MAGE].mp = 7
	_act("treat",{"id":MAGE})
	assert_eq(s.member_states[MAGE].hp,6)
	assert_eq(s.member_states[MAGE].mp,7)
	assert_true(s.completed_tutorial_ids.has("tutorial.clinic"))
	assert_false(Guild.plan(s,"treat",{"id":MAGE}).ok)
	s.member_states[GUARD].injury = 2
	s.member_states[GUARD].nights = 1
	_act("treat",{"id":GUARD})
	assert_eq(s.gold,40)
	assert_eq(s.member_states[GUARD].hp,13)
	assert_false(s.member_states[GUARD].has("nights"))
	s.member_states[GUARD].injury = 2
	assert_false(Guild.plan(s,"treat",{"id":GUARD}).ok)
	assert_eq(s.member_states[GUARD].injury,2)


func test_prices_stock_and_replenishment() -> void:
	_day()
	assert_eq(Market.price(5,10),6)
	assert_eq(Market.price(4,-200),1)
	assert_eq(Market.price(20,150),40)
	assert_false(Guild.plan(s,"buy",{"id":"item.root","count":11}).ok)
	assert_false(Guild.plan(s,"buy",{"id":"item.mana","count":0}).ok)
	_act("buy",{"id":"item.root","count":10})
	assert_eq(s.gold,80)
	assert_eq(s.guild.stock["item.root"],0)
	assert_false(Guild.plan(s,"buy",{"id":"item.root","count":1}).ok)
	for i in 5: _act("rest")
	assert_eq(s.guild.stock["item.root"],0)
	_act("rest")
	assert_eq(s.calendar_day,8)
	assert_eq(s.guild.stock["item.root"],10)
	_act("buy",{"id":"item.grain","count":2})
	for i in 7: _act("rest")
	assert_eq(s.guild.stock["item.grain"],10)
	assert_eq(s.inventory["item.root"],10)
	_roundtrip()


func test_workshop_and_known_recipes_have_separate_outputs() -> void:
	_day()
	assert_false(Guild.plan(s,"craft").ok)
	assert_eq(s.inventory["item.herb"],1)
	_act("buy",{"id":"item.root","count":2})
	_act("buy",{"id":"item.grain","count":1})
	_act("craft")
	_act("cook",{"items":["item.root","item.grain"]})
	assert_eq(s.gold,108)
	assert_eq(s.inventory["item.health"],1)
	assert_eq(s.inventory["meal.stew"],1)
	assert_false(s.guild.recipes.has("item.herb+item.root"))
	assert_false(s.random_streams.has(Market.STREAM))


func test_trial_cooking_failure_discovery_and_replay() -> void:
	_day()
	_act("buy",{"id":"item.root","count":4})
	_act("buy",{"id":"item.herb","count":3})
	var args := {"items":["item.root","item.herb"]}
	for success in [false,true]:
		var rng := RandomNumberGenerator.new()
		rng.seed = 13
		var previous := rng.state
		while (rng.randi_range(1,100)<=75) != success: previous = rng.state
		s.random_streams[Market.STREAM] = {"seed":"13","state":str(previous),"algorithm":CampaignState.RANDOM_ALGORITHM,"engine_version":"4.8"}
		var before := s.to_dictionary()
		assert_true(Guild.plan(s,"cook",args).ok)
		assert_eq(s.to_dictionary(),before)
		assert_true(session.save_slot(1).ok)
		_act("cook",args)
		var after := s.random_streams.duplicate(true)
		assert_true(session.load_slot(1).ok)
		_act("cook",args)
		assert_eq(s.random_streams,after)
		assert_eq(s.guild.recipes.has("item.herb+item.root"),success)
	assert_eq(s.inventory["item.root"],2)
	var stream := s.random_streams.duplicate(true)
	_act("cook",{"items":["item.herb","item.root"]})
	assert_eq(s.inventory["meal.hash"],2)
	assert_eq(s.random_streams,stream)
	assert_false(s.guild.recipes.has("item.root"))
	assert_false(Guild.plan(s,"cook",{"items":["item.root","item.root"]}).ok)


func test_growth_learning_equip_and_reset() -> void:
	_day()
	s.member_states[GUARD].experience = 100
	assert_false(Guild.plan(s,"reset",{"id":GUARD}).ok)
	assert_true(Guild.plan(s,"upgrade",{"id":GUARD}).ok)
	assert_true(s.random_streams.is_empty())
	_act("upgrade",{"id":GUARD})
	assert_eq(s.member_states[GUARD].level,2)
	_act("skill",{"id":GUARD,"node":2})
	_act("skill",{"id":GUARD,"node":2})
	assert_eq(s.member_states[GUARD].equipped.size(),2)
	_act("reset",{"id":GUARD})
	assert_eq(s.gold,80)
	assert_eq(s.member_states[GUARD].points,1)
	assert_eq(s.member_states[GUARD].equipped,["char.guard.1"])
	assert_eq(s.member_states[GUARD].learned,["char.guard.1"])
	_roundtrip()


func test_party_and_supplies_rechecked_after_save() -> void:
	_day()
	for ids in [[],[GUARD,GUARD],s.member_states.keys(),["char.guest"]]:
		assert_false(Guild.plan(s,"depart",_party(ids)).ok)
	for count in range(1,5):
		assert_true(Guild.plan(s,"depart",_party(s.member_states.keys().slice(0,count))).ok)
	var party := _party([GUARD])
	party.leader = MAGE
	assert_false(Guild.plan(s,"depart",party).ok)
	party.leader = GUARD
	var quote := Guild.plan(s,"depart",party)
	_act("dispatch",{"id":GUARD})
	assert_false(session.commit_guild(quote).ok)
	session.preparation = party
	_roundtrip()
	assert_false(Guild.plan(s,"depart",session.preparation).ok)
	assert_eq(session.preparation.team,[GUARD])
	assert_false(Guild.plan(s,"depart",_party([MAGE],"meal.stew")).ok)


func test_food_road_drink_and_return_supplies() -> void:
	_day()
	_act("buy",{"id":"item.grain","count":1})
	_act("cook",{"items":["item.grain","item.herb"]})
	_act("buy",{"id":"item.mana","count":4})
	assert_false(Guild.plan(s,"depart",_party([MAGE],"meal.cake",{"item.mana":4})).ok)
	var party := _party([RANGER,MAGE],"meal.cake",{"item.mana":3})
	assert_true(Guild.plan(s,"depart",party).ok)
	assert_eq(s.inventory["item.mana"],4)
	_act("depart",party)
	assert_false(s.inventory.has("meal.cake"))
	assert_eq(s.inventory["item.mana"],1)
	assert_eq(Trip.road_preview(s,RANGER).bonus,6)
	assert_false(Guild.plan(s,"drink",{"id":MAGE,"item":"item.mana"}).ok)
	s.member_states[MAGE].mp = 0
	_act("drink",{"id":MAGE,"item":"item.mana"})
	assert_eq(s.member_states[MAGE].mp,8)
	_roundtrip()
	_act("observe",{"id":RANGER})
	assert_eq(s.quest_states[Trip.RELIC].observation.food,2)
	assert_false(Guild.plan(s,"observe",{"id":RANGER}).ok)
	_roundtrip()
	_act("withdraw")
	assert_eq(s.inventory["item.mana"],3)
	assert_eq(Guild.phase(s),"night")
	assert_false(Guild.plan(s,"depart",party).ok)
	_act("rest")
	assert_eq(Guild.phase(s),"day")
	_act("depart",_party([MAGE]))
	assert_eq(s.quest_states[Trip.RUINS].node,"ruins")
	_roundtrip()


func test_combat_meal_lasts_three_battles_and_retries_restore() -> void:
	_day()
	s.inventory["meal.stew"] = 1
	_act("depart",_party([GUARD,MAGE,"char.rogue"],"meal.stew"))
	var checkpoint := s.to_dictionary()
	for i in 4:
		var b := BattleService.new(s)
		assert_true(b.start())
		assert_false(b.start())
		for unit in b.living(false): assert_eq(BattleService.Skills.shield(unit),2 if i<3 else 0)
		assert_eq(s.quest_states[Trip.RELIC].effect.battles,maxi(0,2-i))
	var retry := BattleService.new(CampaignState.from_dictionary(checkpoint))
	assert_true(retry.start())
	assert_eq(retry.trip.effect.battles,2)
	assert_eq(BattleService.Skills.shield(retry.actor()),2)
	assert_false(retry.campaign.inventory.has("meal.stew"))


func test_potion_range_repeated_use_ap_and_stock() -> void:
	_day()
	s.inventory["item.mana"] = 3
	_act("depart",_party([GUARD,MAGE,"char.rogue"],"",{"item.mana":3}))
	var b := BattleService.new(s)
	assert_true(b.start())
	var mage: Dictionary = b.units[MAGE]
	mage.mp = 0
	assert_false(b.preview("potion",mage.pos,[],"item.mana").ok)
	mage.pos = b.actor().pos + Vector2i.RIGHT
	mage.hp = 0
	mage.dying = 100
	assert_false(b.preview("potion",mage.pos,[],"item.mana").ok)
	mage.hp = 1
	mage.dying = 0
	for i in 3:
		var plan := b.preview("potion",mage.pos,[],"item.mana")
		assert_true(plan.ok)
		assert_eq(b.ap,3-i)
		assert_eq(b.trip.supplies["item.mana"],3-i)
		assert_true(b.execute(plan).ok)
		assert_false(b.execute(plan).ok)
	assert_eq(mage.mp,24)
	assert_eq(b.trip.supplies["item.mana"],0)
	assert_true(b.actor().enemy)
