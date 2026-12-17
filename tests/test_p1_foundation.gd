@tool
extends McpTestSuite

const CampaignState = preload("res://scripts/domain/campaign_state.gd")
const CampaignSaveService = preload("res://scripts/infrastructure/campaign_save_service.gd")
const CharacterDefinition = preload("res://data/definitions/character_definition.gd")
const QuestDefinition = preload("res://data/definitions/quest_definition.gd")
const ContentValidator = preload("res://scripts/infrastructure/content_validator.gd")
const CHARACTER_FIXTURE = preload("res://tests/fixtures/character_definition_example.tres")
const QUEST_FIXTURE = preload("res://tests/fixtures/quest_definition_example.tres")
const TEST_ROOT := "user://p1_foundation_tests"

var _save_service: CampaignSaveService


func suite_name() -> String:
	return "p1_foundation"


func setup() -> void:
	_remove_test_files()
	_save_service = CampaignSaveService.new(TEST_ROOT)


func suite_teardown() -> void:
	_remove_test_files()


func test_new_campaign_state_is_valid() -> void:
	var state := CampaignState.create_new()
	assert_true(state.campaign_id.length() == 32, "new campaign gets a 128-bit hex ID")
	assert_eq(state.calendar_day, 1)
	assert_eq(state.gold, 120)
	assert_true(state.validate().is_empty(), "new state passes validation")


func test_settlement_event_is_idempotent() -> void:
	var state := CampaignState.create_new()
	var first := state.apply_gold_change_once("quest.rescue.reward", 25)
	var second := state.apply_gold_change_once("quest.rescue.reward", 25)
	assert_true(bool(first.get("applied", false)))
	assert_false(bool(second.get("applied", true)))
	assert_eq(state.gold, 145)
	assert_eq(state.applied_settlement_ids.size(), 1)


func test_random_stream_continues_after_state_roundtrip() -> void:
	var state := CampaignState.create_new()
	var first_roll := state.roll_range("exploration.main", 1, 100, 481516)
	var restored := CampaignState.from_dictionary(state.to_dictionary())
	var expected_next := state.roll_range("exploration.main", 1, 100, 481516)
	var actual_next := restored.roll_range("exploration.main", 1, 100, 999999)
	assert_true(bool(first_roll.get("ok", false)))
	assert_eq(actual_next.get("value"), expected_next.get("value"), "saved stream state controls the next result")
	assert_true(typeof(restored.random_streams["exploration.main"].state) == TYPE_STRING)

	assert_eq(restored.random_streams["exploration.main"].algorithm, CampaignState.RANDOM_ALGORITHM)
	assert_eq(restored.random_streams["exploration.main"].engine_version, CampaignState.RANDOM_ENGINE_VERSION)


func test_save_roundtrip_and_two_backup_rotation() -> void:
	var state := CampaignState.create_new()
	for balance in [130, 140, 150]:
		state.gold = balance
		var saved := _save_service.save_campaign(state, 1)
		assert_true(bool(saved.get("ok", false)), str(saved.get("message", "save failed")))
	var loaded := _save_service.load_campaign(1)
	assert_true(bool(loaded.get("ok", false)), str(loaded.get("message", "load failed")))
	assert_eq(loaded.state.gold, 150)
	var primary_path: String = _save_service.get_slot_path(1)
	assert_true(FileAccess.file_exists(primary_path + ".backup_1"))
	assert_true(FileAccess.file_exists(primary_path + ".backup_2"))
	var backup_one := _decode_test_save(primary_path + ".backup_1")
	var backup_two := _decode_test_save(primary_path + ".backup_2")
	assert_eq(backup_one.gold, 140)
	assert_eq(backup_two.gold, 130)


func test_corrupt_primary_recovers_from_valid_backup() -> void:
	var state := CampaignState.create_new()
	state.gold = 175
	assert_true(bool(_save_service.save_campaign(state, 1).get("ok", false)))
	state.gold = 180
	assert_true(bool(_save_service.save_campaign(state, 1).get("ok", false)))
	var file := FileAccess.open(_save_service.get_slot_path(1), FileAccess.WRITE)
	file.store_string("{broken json")
	file.close()
	var loaded := _save_service.load_campaign(1)
	if not bool(loaded.get("ok", false)):
		var absolute_root := ProjectSettings.globalize_path(TEST_ROOT)
		var directory := DirAccess.open(absolute_root)
		var files := directory.get_files() if directory != null else PackedStringArray()
		assert_true(false, "recovery failed: %s, files=%s" % [JSON.stringify(loaded), str(files)])
		return
	assert_true(bool(loaded.get("recovered", false)))
	assert_eq(loaded.state.gold, 175)
	assert_eq(FileAccess.get_file_as_string(_save_service.get_slot_path(1)), "{broken json", "load never overwrites the damaged primary")


func test_unsupported_schema_is_rejected_and_file_is_preserved() -> void:
	var path: String = _save_service.get_slot_path(1)
	var directory := DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(TEST_ROOT))
	assert_eq(directory, OK)
	var original := JSON.stringify({
		"schema_version": 999,
		"content_version": 1,
		"build_version": "test",
		"campaign_id": "campaign.test",
		"saved_at_unix": 1,
		"state": {},
	})
	var file := FileAccess.open(path, FileAccess.WRITE)
	file.store_string(original)
	file.close()
	var current_state := CampaignState.create_new()
	current_state.gold = 222
	var loaded := _save_service.load_campaign(1)
	assert_false(bool(loaded.get("ok", true)))
	assert_eq(loaded.get("error_code"), "unsupported_schema")
	assert_eq(current_state.gold, 222, "loading returns a candidate and cannot mutate the active state")
	assert_eq(FileAccess.get_file_as_string(path), original)


func test_content_validator_checks_ids_and_references() -> void:
	var character := CHARACTER_FIXTURE.duplicate(true) as CharacterDefinition
	var quest := QUEST_FIXTURE.duplicate(true) as QuestDefinition
	assert_true(ContentValidator.validate_definitions([character], [quest]).is_empty())
	quest.required_character_ids.append("member.missing")
	quest.transitions.append({"from": "missing", "to": "finish"})
	var invalid := ContentValidator.validate_definitions([character, character.duplicate(true)], [quest])
	assert_contains(invalid, "duplicate character ID: member.guard")
	assert_contains(invalid, "transition source missing is not declared in quest.rescue_01")
	assert_contains(invalid, "quest quest.rescue_01 references missing character member.missing")

func test_non_integer_schema_version_is_rejected() -> void:
	var path: String = _save_service.get_slot_path(1)
	assert_eq(DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(TEST_ROOT)), OK)
	var raw := JSON.stringify({
		"schema_version": "1",
		"content_version": 1,
		"build_version": "test",
		"campaign_id": "campaign.test",
		"saved_at_unix": 1,
		"state": {},
	})
	var file := FileAccess.open(path, FileAccess.WRITE)
	file.store_string(raw)
	file.close()
	var loaded := _save_service.load_campaign(1)
	assert_eq(loaded.get("error_code"), "corrupt_save")
	assert_eq(FileAccess.get_file_as_string(path), raw)


func test_random_streams_are_independent() -> void:
	var first_order := CampaignState.create_new()
	var second_order := CampaignState.create_new()
	var explore_a := first_order.roll_range("exploration.main", 1, 100, 101)
	var battle_a := first_order.roll_range("combat.main", 1, 100, 202)
	var battle_b := second_order.roll_range("combat.main", 1, 100, 202)
	var explore_b := second_order.roll_range("exploration.main", 1, 100, 101)
	assert_eq(explore_a.value, explore_b.value)
	assert_eq(battle_a.value, battle_b.value)


func test_save_slots_are_isolated_and_invalid_slots_rejected() -> void:
	var slot_one := CampaignState.create_new()
	var slot_two := CampaignState.create_new()
	slot_one.gold = 131
	slot_two.gold = 87
	assert_true(bool(_save_service.save_campaign(slot_one, 1).get("ok", false)))
	assert_true(bool(_save_service.save_campaign(slot_two, 2).get("ok", false)))
	assert_eq(_save_service.load_campaign(1).state.gold, 131)
	assert_eq(_save_service.load_campaign(2).state.gold, 87)
	assert_eq(_save_service.get_slot_path(4), "")
	assert_eq(_save_service.save_campaign(slot_one, 0).get("error_code"), "invalid_slot")


func test_unsupported_content_version_is_rejected() -> void:
	var path: String = _save_service.get_slot_path(1)
	assert_eq(DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(TEST_ROOT)), OK)
	var raw := JSON.stringify({
		"schema_version": 1,
		"content_version": 999,
		"build_version": "test",
		"campaign_id": "campaign.test",
		"saved_at_unix": 1,
		"state": {},
	})
	var file := FileAccess.open(path, FileAccess.WRITE)
	file.store_string(raw)
	file.close()
	var loaded := _save_service.load_campaign(1)
	assert_eq(loaded.get("error_code"), "unsupported_content_version")
	assert_eq(FileAccess.get_file_as_string(path), raw)

func test_engine_rename_replaces_existing_file_atomically() -> void:
	var source_path := TEST_ROOT + "/rename_source.tmp"
	var target_path := TEST_ROOT + "/rename_target.tmp"
	assert_eq(DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(TEST_ROOT)), OK)
	var source := FileAccess.open(source_path, FileAccess.WRITE)
	source.store_string("new")
	source.close()
	var target := FileAccess.open(target_path, FileAccess.WRITE)
	target.store_string("old")
	target.close()
	var rename_error := DirAccess.rename_absolute(ProjectSettings.globalize_path(source_path), ProjectSettings.globalize_path(target_path))
	assert_eq(rename_error, OK, "Godot replacement must be atomic on the target platform")
	if rename_error == OK:
		assert_eq(FileAccess.get_file_as_string(target_path), "new")
		assert_false(FileAccess.file_exists(source_path))

func _decode_test_save(path: String) -> CampaignState:
	var parser := JSON.new()
	var error := parser.parse(FileAccess.get_file_as_string(path))
	assert_eq(error, OK)
	return CampaignState.from_dictionary(parser.data.state)


func _remove_test_files() -> void:
	var absolute_root := ProjectSettings.globalize_path(TEST_ROOT)
	if not DirAccess.dir_exists_absolute(absolute_root):
		return
	var directory := DirAccess.open(absolute_root)
	if directory == null:
		return
	for file_name in directory.get_files():
		DirAccess.remove_absolute(absolute_root.path_join(file_name))
	for directory_name in directory.get_directories():
		_remove_directory(absolute_root.path_join(directory_name))
	directory.list_dir_end()
	DirAccess.remove_absolute(absolute_root)


func _remove_directory(absolute_path: String) -> void:
	var directory := DirAccess.open(absolute_path)
	if directory == null:
		return
	for file_name in directory.get_files():
		DirAccess.remove_absolute(absolute_path.path_join(file_name))
	for directory_name in directory.get_directories():
		_remove_directory(absolute_path.path_join(directory_name))
	directory.list_dir_end()
	DirAccess.remove_absolute(absolute_path)