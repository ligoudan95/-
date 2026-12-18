extends RefCounted
class_name CampaignSaveService

const CampaignState = preload("res://scripts/domain/campaign_state.gd")
const SCHEMA_VERSION := 1
const CONTENT_VERSION := 1
const BUILD_VERSION := "0.8.0-demo"
const SLOT_COUNT := 3
const BACKUP_COUNT := 2

var _root_path: String


func _init(root_path: String = "user://saves") -> void:
	_root_path = root_path.trim_suffix("/")


func get_slot_path(slot_id: int) -> String:
	if slot_id < 1 or slot_id > SLOT_COUNT:
		return ""
	return "%s/slot_%d.json" % [_root_path, slot_id]


func save_campaign(state: CampaignState, slot_id: int, validate_payload: Callable = Callable()) -> Dictionary:
	var path := get_slot_path(slot_id)
	if path.is_empty():
		return _failure("invalid_slot", "Save slot must be between 1 and %d." % SLOT_COUNT)
	if state == null:
		return _failure("invalid_state", "Campaign state is missing.")
	var state_errors := state.validate()
	if not state_errors.is_empty():
		return _failure("invalid_state", "; ".join(state_errors))
	var directory_path := ProjectSettings.globalize_path(_root_path)
	var make_directory_error := DirAccess.make_dir_recursive_absolute(directory_path)
	if make_directory_error != OK:
		return _failure("directory_error", "Could not create the save directory (error %d)." % make_directory_error)
	var envelope := {
		"schema_version": SCHEMA_VERSION,
		"content_version": CONTENT_VERSION,
		"build_version": BUILD_VERSION,
		"campaign_id": state.campaign_id,
		"saved_at_unix": int(Time.get_unix_time_from_system()),
		"state": state.to_dictionary(),
	}
	# .tmp 可能是旧版本断写后唯一的有效恢复档，验证新写入前不得截断它。
	var temporary_path := path + ".writing"
	var write_result := _write_json(temporary_path, envelope)
	if not write_result.ok:
		return write_result
	var verified := _decode_file(temporary_path)
	if not verified.ok:
		return _failure("temporary_validation_failed", "The written temporary save did not pass validation: %s" % verified.message)
	if validate_payload.is_valid() and not validate_payload.call(verified.state):
		_remove_if_exists(temporary_path)
		return _failure("invalid_payload", "Saved game data failed validation.")
	var rotate_result := _rotate_backups(path, validate_payload)
	if not rotate_result.ok:
		return rotate_result
	var commit_result := _commit_temporary(path, temporary_path)
	if not commit_result.ok:
		return commit_result
	return {"ok": true, "slot_id": slot_id, "path": path, "campaign_id": state.campaign_id}


func _slot_candidates(primary_path: String) -> Array[String]:
	return [
		primary_path,
		primary_path + ".tmp",
		primary_path + ".previous",
		_backup_path(primary_path, 1),
		_backup_path(primary_path, 2),
	]


# 覆盖确认与读取使用相同的候选文件，保护中断写入后仅存的恢复点。
func has_slot_files(slot_id: int) -> bool:
	var primary_path := get_slot_path(slot_id)
	return not primary_path.is_empty() and _slot_candidates(primary_path).any(FileAccess.file_exists)


func load_campaign(slot_id: int, validate_payload: Callable = Callable()) -> Dictionary:
	var primary_path := get_slot_path(slot_id)
	if primary_path.is_empty():
		return _failure("invalid_slot", "Save slot must be between 1 and %d." % SLOT_COUNT)
	var last_error := _failure("save_not_found", "No save exists in slot %d." % slot_id)
	for candidate in _slot_candidates(primary_path):
		if not FileAccess.file_exists(candidate):
			continue
		var decoded := _decode_candidate(candidate, validate_payload)
		if decoded.ok:
			decoded["slot_id"] = slot_id
			decoded["recovered"] = candidate != primary_path
			decoded["recovery_source"] = candidate
			return decoded
		last_error = decoded
		if candidate == primary_path and decoded.error_code in ["unsupported_schema", "unsupported_content_version", "unsupported_state_schema"]:
			return decoded
	return last_error


func _decode_candidate(path: String, validate_payload: Callable) -> Dictionary:
	var decoded := _decode_file(path)
	if decoded.ok and validate_payload.is_valid() and not validate_payload.call(decoded.state):
		return _failure("invalid_payload", "Saved game data failed validation.")
	return decoded


func _decode_file(path: String) -> Dictionary:
	var file := FileAccess.open(path, FileAccess.READ)
	if file == null:
		return _failure("read_error", "Could not open save file (error %d)." % FileAccess.get_open_error())
	var raw := file.get_as_text()
	file.close()
	var parser := JSON.new()
	var parse_error := parser.parse(raw)
	if parse_error != OK:
		return _failure("corrupt_save", "Save JSON is invalid at line %d." % parser.get_error_line())
	if not parser.data is Dictionary:
		return _failure("corrupt_save", "Save root must be a JSON object.")
	var envelope: Dictionary = parser.data
	for required_key in ["schema_version", "content_version", "build_version", "campaign_id", "saved_at_unix", "state"]:
		if not envelope.has(required_key):
			return _failure("corrupt_save", "Required save field is missing: %s" % required_key)
	if not _is_integer_value(envelope.schema_version) or not _is_integer_value(envelope.content_version) or not _is_integer_value(envelope.saved_at_unix):
		return _failure("corrupt_save", "Save versions and saved_at_unix must be integers.")
	if typeof(envelope.build_version) != TYPE_STRING or typeof(envelope.campaign_id) != TYPE_STRING:
		return _failure("corrupt_save", "Build and campaign IDs must be strings.")
	if int(envelope.schema_version) != SCHEMA_VERSION:
		return _failure("unsupported_schema", "Save schema %s is not supported. Current schema is %d." % [str(envelope.schema_version), SCHEMA_VERSION])
	if int(envelope.content_version) != CONTENT_VERSION:
		return _failure("unsupported_content_version", "Content version %s is not supported. Current version is %d." % [str(envelope.content_version), CONTENT_VERSION])
	if not envelope.state is Dictionary:
		return _failure("corrupt_save", "Save state must be a JSON object.")
	var state_data: Dictionary = envelope.state
	for required_key in ["state_schema_version", "campaign_id", "calendar_day", "gold", "member_states", "quest_states", "permanent_clue_ids", "completed_tutorial_ids", "applied_settlement_ids", "random_streams"]:
		if not state_data.has(required_key):
			return _failure("corrupt_save", "Required state field is missing: %s" % required_key)
	if not _is_integer_value(state_data.state_schema_version) or typeof(state_data.campaign_id) != TYPE_STRING:
		return _failure("corrupt_save", "State schema version and campaign ID have invalid types.")
	if not _is_integer_value(state_data.calendar_day) or not _is_integer_value(state_data.gold):
		return _failure("corrupt_save", "Calendar day and gold must be integers.")
	if int(state_data.state_schema_version) != CampaignState.STATE_SCHEMA_VERSION:
		return _failure("unsupported_state_schema", "Campaign state schema is not supported.")
	if state_data.has("guild") and not state_data.guild is Dictionary:
		return _failure("corrupt_save", "Guild must be a JSON object.")
	if state_data.has("inventory") and not state_data.inventory is Dictionary:
		return _failure("corrupt_save", "Inventory must be a JSON object.")
	if not state_data.member_states is Dictionary or not state_data.quest_states is Dictionary or not state_data.random_streams is Dictionary:
		return _failure("corrupt_save", "Member, quest and random stream state fields must be JSON objects.")
	for array_key in ["permanent_clue_ids", "completed_tutorial_ids", "applied_settlement_ids"]:
		if not state_data[array_key] is Array:
			return _failure("corrupt_save", "%s must be a JSON array." % array_key)
	var state := CampaignState.from_dictionary(state_data)
	var state_errors := state.validate()
	if not state_errors.is_empty():
		return _failure("invalid_state", "; ".join(state_errors))
	if state.campaign_id != str(envelope.campaign_id):
		return _failure("invalid_state", "Envelope and campaign state IDs do not match.")
	return {"ok": true, "state": state, "build_version": str(envelope.build_version), "saved_at_unix": int(envelope.saved_at_unix)}


func _write_json(path: String, data: Dictionary) -> Dictionary:
	var file := FileAccess.open(path, FileAccess.WRITE)
	if file == null:
		return _failure("write_error", "Could not open temporary save file (error %d)." % FileAccess.get_open_error())
	file.store_string(JSON.stringify(data, "\t", true, true))
	file.flush()
	var write_error := file.get_error()
	file.close()
	if write_error != OK:
		return _failure("write_error", "Writing the temporary save failed (error %d)." % write_error)
	return {"ok": true}


func _rotate_backups(primary_path: String, validate_payload: Callable) -> Dictionary:
	# Never rotate corrupt data over a working recovery point.
	if not FileAccess.file_exists(primary_path) or not _decode_candidate(primary_path, validate_payload).ok:
		return {"ok": true}
	var backup_one := _backup_path(primary_path, 1)
	var backup_two := _backup_path(primary_path, 2)
	var pending_one := backup_one + ".pending"
	var pending_two := backup_two + ".pending"
	_remove_if_exists(pending_one)
	_remove_if_exists(pending_two)
	if FileAccess.file_exists(backup_one) and _decode_candidate(backup_one, validate_payload).ok:
		var copy_two_error := DirAccess.copy_absolute(ProjectSettings.globalize_path(backup_one), ProjectSettings.globalize_path(pending_two))
		if copy_two_error != OK:
			_remove_if_exists(pending_two)
			return _failure("backup_error", "Could not copy the second backup (error %d)." % copy_two_error)
		if FileAccess.get_sha256(pending_two) != FileAccess.get_sha256(backup_one):
			_remove_if_exists(pending_two)
			return _failure("backup_error", "The second backup copy failed its SHA-256 check.")
	if FileAccess.file_exists(primary_path):
		var copy_one_error := DirAccess.copy_absolute(ProjectSettings.globalize_path(primary_path), ProjectSettings.globalize_path(pending_one))
		if copy_one_error != OK:
			_remove_if_exists(pending_one)
			_remove_if_exists(pending_two)
			return _failure("backup_error", "Could not copy the first backup (error %d)." % copy_one_error)
		if FileAccess.get_sha256(pending_one) != FileAccess.get_sha256(primary_path):
			_remove_if_exists(pending_one)
			_remove_if_exists(pending_two)
			return _failure("backup_error", "The first backup copy failed its SHA-256 check.")
	if FileAccess.file_exists(pending_two):
		var replace_two_error := _replace_file(pending_two, backup_two)
		if replace_two_error != OK:
			_remove_if_exists(pending_one)
			return _failure("backup_error", "Could not rotate the second backup (error %d)." % replace_two_error)
	if FileAccess.file_exists(pending_one):
		var replace_one_error := _replace_file(pending_one, backup_one)
		if replace_one_error != OK:
			return _failure("backup_error", "Could not rotate the first backup (error %d)." % replace_one_error)
	return {"ok": true}


func _commit_temporary(primary_path: String, temporary_path: String) -> Dictionary:
	var commit_error := DirAccess.rename_absolute(ProjectSettings.globalize_path(temporary_path), ProjectSettings.globalize_path(primary_path))
	if commit_error != OK:
		return _failure("commit_error", "Could not atomically replace the current save (error %d)." % commit_error)
	return {"ok": true}


func _replace_file(source: String, destination: String) -> int:
	_remove_if_exists(destination)
	return DirAccess.rename_absolute(ProjectSettings.globalize_path(source), ProjectSettings.globalize_path(destination))


func _backup_path(primary_path: String, index: int) -> String:
	return "%s.backup_%d" % [primary_path, index]


func _remove_if_exists(path: String) -> void:
	var absolute := ProjectSettings.globalize_path(path)
	if FileAccess.file_exists(path):
		DirAccess.remove_absolute(absolute)


func _failure(code: String, message: String) -> Dictionary:
	return {"ok": false, "error_code": code, "message": message}


static func _is_integer_value(value: Variant) -> bool:
	if typeof(value) == TYPE_INT:
		return true
	if typeof(value) == TYPE_FLOAT:
		return float(value) == floor(float(value))
	return false