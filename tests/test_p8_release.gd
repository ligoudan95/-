@tool
extends McpTestSuite

const Session = preload("res://scripts/application/rescue_session.gd")
const Catalog = CharacterProgression.CATALOG
const Market = Session.Guild.DATA
const Route = preload("res://tests/rescue_route.gd")
var root: String
var game: Session


func suite_name() -> String:
	return "p8_release"


func setup() -> void:
	root = "user://p8_tests/" + Crypto.new().generate_random_bytes(8).hex_encode()
	game = Session.new(root)
	game.state.campaign_id = "test.p4.0"


func test_user_data_directory_is_project_specific() -> void:
	assert_true(OS.get_user_data_dir().ends_with("gonghui-0.8-demo"))

func teardown() -> void:
	for folder in [root+"/manual",root+"/auto",root]:
		var path := ProjectSettings.globalize_path(folder)
		if not DirAccess.dir_exists_absolute(path): continue
		for file in DirAccess.get_files_at(path): DirAccess.remove_absolute(path.path_join(file))
		DirAccess.remove_absolute(path)


func _write(path: String, content: String) -> void:
	var file := FileAccess.open(path,FileAccess.WRITE)
	file.store_string(content)
	file.close()


func _edit(path: String, change: Callable, refresh := false) -> void:
	var data: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(path))
	change.call(data)
	if refresh:
		var state := CampaignState.from_dictionary(data.state)
		data.state.quest_states[Session.SAVE_KEY].digest = Session._digest(state)
	_write(path,JSON.stringify(data))


func test_three_campaigns_and_two_generations() -> void:
	for slot in range(1,4):
		var fresh := Session.new(root)
		fresh.state.campaign_id = "campaign."+str(slot)
		fresh.active_slot = slot
		assert_true(fresh.save_slot(slot).ok)
		for i in 3:
			fresh.state.gold = 100*slot+i
			assert_true(fresh.save_slot(0).ok)
	for slot in range(1,4):
		assert_true(game.load_slot(slot).ok)
		assert_eq(game.active_slot,slot)
		assert_eq(game.state.gold,120)
		var path := game.automatic.get_slot_path(slot)
		for i in 3:
			var loaded := game.load_auto(slot)
			assert_true(loaded.ok)
			assert_eq(loaded.recovered,i>0)
			assert_eq(game.state.gold,slot*100+2-i)
			assert_eq(game.state.campaign_id,"campaign."+str(slot))
			_write(loaded.recovery_source,"{")
		assert_false(game.load_slot(0).ok)
		assert_eq(FileAccess.get_file_as_string(path),"{")
		assert_eq(game.state.gold,100*slot)


func test_rejected_slot_cannot_overwrite_first() -> void:
	assert_true(game.save_slot(1).ok)
	var path := game.saves.get_slot_path(1)
	var before := FileAccess.get_sha256(path)
	game.state.gold = 10
	for index in [-1,4]:
		assert_false(game.save_slot(index).ok)
		assert_false(game.load_slot(index).ok)
		assert_false(game.load_auto(index).ok)
	assert_eq(game.state.gold,10)
	assert_eq(FileAccess.get_sha256(path),before)


func test_interrupted_write_keeps_primary_and_recovery() -> void:
	assert_true(game.save_slot(1).ok)
	var path := game.saves.get_slot_path(1)
	var original := FileAccess.get_sha256(path)
	_write(path+".writing","{incomplete")
	assert_true(game.load_slot(1).ok)
	assert_eq(FileAccess.get_sha256(path),original)
	assert_eq(DirAccess.rename_absolute(path,path+".tmp"),OK)
	assert_true(game.load_slot(1).recovered)
	game.state.member_states["char.mage"].equipped = ["char.unknown.1"]
	assert_false(game.save_slot(1).ok)
	assert_eq(FileAccess.get_sha256(path+".tmp"),original)
	assert_true(game.load_slot(1).recovered)
	assert_eq(DirAccess.rename_absolute(path+".tmp",path+".previous"),OK)
	assert_true(game.load_slot(1).recovered)


func test_unsupported_version_never_silently_downgrades() -> void:
	var path := game.saves.get_slot_path(1)
	assert_true(game.save_slot(1).ok)
	assert_true(game.save_slot(1).ok)
	_edit(path,func(d): d.content_version = 99)
	var sum := FileAccess.get_sha256(path)
	game.state.gold = 9
	assert_eq(game.load_slot(1).error_code,"unsupported_content_version")
	assert_eq(game.state.gold,9)
	assert_eq(FileAccess.get_sha256(path),sum)


func test_legacy_build_without_notes() -> void:
	assert_true(game.save_slot(1).ok)
	var path := game.saves.get_slot_path(1)
	_edit(path,func(d):
		d.build_version = "0.1.0-dev"
		d.state.quest_states[Session.SAVE_KEY].erase("notes")
	,true)
	assert_true(game.load_slot(1).ok)
	assert_true(game.notes.seen.is_empty())
	assert_eq(game.current_node(),"opening")


func test_checkpoint_identity_checked_after_digest() -> void:
	assert_true(game.deploy("opening"))
	assert_true(game.battle.start())
	assert_true(game.save_slot(1).ok)
	var path := game.saves.get_slot_path(1)
	_edit(path,func(d): d.state.member_states["char.guard"].learned = ["char.invalid.9"],true)
	var live := game.battle
	assert_false(game.load_slot(1).ok)
	assert_true(live==game.battle)


func test_unreplayable_command_and_broken_notes() -> void:
	assert_true(game.deploy("opening"))
	assert_true(game.battle.start())
	assert_true(game.battle.execute(game.battle.preview("end")).ok)
	var path := game.saves.get_slot_path(1)
	assert_true(game.save_slot(1).ok)
	_edit(path,func(d): d.state.quest_states[Session.SAVE_KEY].actions[0][1]=100,true)
	assert_false(game.load_slot(1).ok)
	assert_true(game.save_slot(1).ok)
	_edit(path,func(d): d.state.quest_states[Session.SAVE_KEY].notes.seen=["invalid"],true)
	assert_false(game.load_slot(1).ok)


func test_enemy_intent_rng_and_retry() -> void:
	assert_true(game.deploy("opening"))
	assert_true(game.battle.start())
	assert_true(game.battle.execute(game.battle.preview("end")).ok)
	assert_true(game.battle.actor().enemy)
	var intent := game.battle.enemy_intent()
	intent.erase("battle_instance")
	var streams := game.battle.campaign.random_streams.duplicate(true)
	assert_true(game.save_slot(1).ok)
	assert_true(game.load_slot(1).ok)
	var restored := game.battle.enemy_intent()
	restored.erase("battle_instance")
	assert_eq(restored,intent)
	assert_eq(game.battle.campaign.random_streams,streams)
	assert_eq(Route.play(game.battle,true),"defeat")
	game.notes.complete("opening")
	assert_true(game.save_slot(1).ok)
	assert_true(game.load_slot(1).ok)
	assert_eq(game.battle.phase,"defeat")
	assert_true(game.retry())
	assert_eq(game.battle.phase,"deployment")
	assert_true("opening" in game.notes.done)
	assert_eq(game.state.gold,120)


func test_real_content_links() -> void:
	assert_true(Session.Definition.validate_definition().is_empty())
	assert_eq(Catalog.heroes.size(),5)
	assert_eq(Catalog.skills.size(),25)
	assert_eq(Catalog.enemies.size(),8)
	for id in Session.Definition.required_character_ids: assert_true(id in Catalog.heroes)
	for hero in Catalog.heroes:
		for n in range(1,6):
			var id: String = hero+"."+str(n)
			assert_true(id in Catalog.skills and id in BattleService.Skills.TIPS)
			assert_true(Catalog.skills[id].ap>=1)
	for recipe in Market.recipes:
		for item in recipe.split("+"): assert_true(item in Market.products)
		assert_true(Market.recipes[recipe] in Market.meals)
	for item in Market.workshop.inputs: assert_true(item in Market.products)
	assert_true(Market.workshop.product in Market.products)
	var maps := Session.MAPS.values()+Session.Trip.MAPS.values()
	assert_eq(maps.size(),10)
	var ids := []
	for map in maps:
		assert_true(map.encounter_id not in ids and CampaignState.is_stable_id(map.encounter_id))
		ids.append(map.encounter_id)
		var grid := BattleGrid.new(map)
		var groups: Array = [map.deployment]+map.waves
		if map.ambush: groups.append([map.ambush])
		for group in groups:
			for u in group:
				assert_true(grid.open(u.pos))
				if u.id != "reinforcement": assert_true(u.template in Catalog.enemies or u.template in Catalog.heroes)


func test_media_and_version() -> void:
	assert_eq(CampaignSaveService.BUILD_VERSION,ProjectSettings.get_setting("application/config/version"))
	for name in ["guild","trail","battle","ritual"]:
		var stream := load("res://data/audio/"+name+".ogg") as AudioStreamOggVorbis
		assert_true(stream and stream.get_length() >= 60 and stream.get_length() <= 120)
	for name in ["nav","accept","cancel","save","error","move","attack","skill","aid","potion","end","alert","victory","defeat","buy","rest","upgrade","depart","device","page"]:
		var stream := load("res://data/audio/"+name+".wav") as AudioStreamWAV
		assert_true(stream and stream.mix_rate == 44100 and stream.get_length() > 0)
	assert_eq(preload("res://scripts/presentation/symbols.gd").NAMES.size(),40)
	assert_eq(ForestBoard.PIECES.get_width(),ForestBoard.PIECE_IDS.size()*80*ForestBoard.PIECE_SCALE)
	assert_eq(ForestBoard.PIECES.get_height(),72*ForestBoard.PIECE_SCALE)
	for id in Catalog.heroes.keys()+Catalog.enemies.keys(): assert_true(id in ForestBoard.PIECE_IDS)


func _mage_trip() -> void:
	assert_true(game.abandon())
	for action in ["rest","recruit","witch"]:
		assert_true(game.commit_guild(Session.Guild.plan(game.state,action)).ok)
	var mage: Dictionary = game.state.member_states["char.mage"]
	mage.level = 4
	mage.injury = 1
	game.state.inventory = {"item.health":3,"item.mana":3}
	var args := {"team":["char.mage"],"leader":"char.mage","meal":"","supplies":game.state.inventory.duplicate()}
	assert_true(game.commit_guild(Session.Guild.plan(game.state,"depart",args)).ok)
	assert_true(game.commit_guild(Session.Guild.plan(game.state,"observe",{"id":"char.mage"})).ok)
	# 在旧路检定完成后固定战前恢复点，检定本身可能扣除 4 生命。
	game.state.member_states["char.mage"].hp = 7
	game.state.member_states["char.mage"].mp = 3
	assert_true(game.deploy("outpost"))
	assert_true(game.battle.start())
	assert_eq(game.battle.actor().id,"char.mage")
	assert_eq(game.battle.actor().max_hp,32)


func test_mixed_potions_reload_rejects_original_plan() -> void:
	_mage_trip()
	var pos: Vector2i = game.battle.actor().pos
	var first := game.battle.preview("potion",pos,[],"item.health")
	assert_true(game.battle.execute(first).ok)
	assert_true(game.save_slot(1).ok)
	assert_true(game.load_slot(1).ok)
	var fight := game.battle
	assert_false(fight.execute(first).ok)
	assert_eq(fight.ap,2)
	assert_eq(fight.trip.supplies["item.health"],2)
	for item in ["item.mana","item.health"]:
		assert_true(fight.execute(fight.preview("potion",pos,[],item)).ok)
	var mage: Dictionary = fight.units["char.mage"]
	assert_eq(mage.hp,31)
	assert_eq(mage.mp,11)
	assert_eq(fight.trip.supplies["item.health"],1)
	assert_eq(fight.trip.supplies["item.mana"],2)
	assert_true(fight.actor().enemy)


func test_two_health_potions_and_retry_checkpoint() -> void:
	_mage_trip()
	var fight := game.battle
	for i in 2:
		assert_true(fight.execute(fight.preview("potion",fight.actor().pos,[],"item.health")).ok)
	assert_eq(fight.actor().hp,31)
	assert_eq(fight.ap,1)
	assert_eq(fight.trip.supplies["item.health"],1)
	assert_eq(Route.play(fight,true),"defeat")
	assert_true(game.save_slot(0).ok)
	assert_true(game.load_auto(1).ok)
	assert_true(game.retry())
	var mage: Dictionary = game.battle.units["char.mage"]
	assert_eq(mage.hp,7)
	assert_eq(mage.mp,3)
	assert_true(game.battle.start())
	assert_eq(game.battle.trip.supplies["item.health"],3)


func test_settlement_restores_injured_once() -> void:
	for injury in 3:
		var r := Session.new(root)
		var mage: Dictionary = r.state.member_states["char.mage"]
		mage.level = 4
		mage.injury = injury
		mage.hp = 1
		mage.mp = 0
		assert_true(r.abandon())
		assert_eq(mage.hp,[40,32,20][injury])
		assert_eq(mage.mp,CharacterProgression.max_mp("char.mage",4))
		assert_eq(mage.injury,injury)
		mage.hp = 5
		assert_true(r.save_slot(1).ok)
		assert_true(r.load_slot(1).ok)
		assert_false(r.abandon())
		assert_eq(r.state.member_states["char.mage"].hp,5)


func test_growth_order_and_reload() -> void:
	var heroes := ["char.guard","char.mage"]
	for hero in heroes: game.state.member_states[hero].experience = 100
	assert_true(game.save_slot(1).ok)
	var other := Session.new(root)
	assert_true(other.load_slot(1).ok)
	for run in [game,other]:
		for hero in heroes:
			var plan := CharacterProgression.preview(run.state,hero)
			assert_true(CharacterProgression.confirm(run.state,plan))
			assert_false(CharacterProgression.confirm(run.state,plan))
		heroes.reverse()
	assert_eq(game.state.member_states,other.state.member_states)
	assert_eq(game.state.random_streams,other.state.random_streams)


func test_ritual_last_party_down_settles_once() -> void:
	# 构造同批伤害结算后的边界，领取前全员倒地且仪式首领已死亡。
	game.q.node = "ritual"
	game.q.route.append("ritual")
	game.q.party.append("char.ranger")
	for id in Session.RECRUITS: game.state.member_states[id] = CharacterProgression.create(id)
	assert_true(game.deploy("ritual"))
	var fight := game.battle
	assert_true(fight.start())
	for unit in fight.living(false): fight._hurt(unit,unit.hp)
	var boss: Dictionary = fight.units[fight.encounter.boss_id]
	fight._hurt(boss,boss.hp)
	assert_true(fight._objective_met())
	fight.phase = "victory"
	assert_true(game.finish_victory())
	assert_eq(game.current_node(),"site")
	for id in game.q.party:
		var m: Dictionary = game.state.member_states[id]
		assert_eq(m.injury,1)
		assert_eq(m.hp,CharacterProgression.max_hp(id,m))
		assert_eq(m.mp,CharacterProgression.max_mp(id,m.level))
	game.state.member_states["char.guard"].hp = 2
	assert_true(game.save_slot(1).ok)
	assert_true(game.load_slot(1).ok)
	assert_false(game.finish_victory())
	assert_true(game.investigate("site","char.mage",1))
	assert_eq(game.current_node(),"guild")
	assert_eq(game.state.member_states["char.guard"].hp,2)
	assert_eq(game.state.gold,155)
