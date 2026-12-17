@tool
extends Resource
class_name CharacterDefinition

const CURRENT_SCHEMA_VERSION := 1

@export_range(1, 99) var schema_version: int = CURRENT_SCHEMA_VERSION
@export var stable_id: StringName = &""
@export var display_name_key: StringName = &""
@export_range(1, 9999) var max_hp: int = 1
@export_range(0, 9999) var max_mp: int = 0
@export var attributes: Array[int] = [0, 0, 0, 0, 0, 0]


func validate_definition() -> Array[String]:
	var errors: Array[String] = []
	if schema_version != CURRENT_SCHEMA_VERSION:
		errors.append("unsupported character schema_version: %d" % schema_version)
	if not CampaignState.is_stable_id(String(stable_id)):
		errors.append("invalid character stable_id: %s" % String(stable_id))
	if String(display_name_key).is_empty():
		errors.append("display_name_key is required: %s" % String(stable_id))
	if max_hp < 1:
		errors.append("max_hp must be positive: %s" % String(stable_id))
	if max_mp < 0:
		errors.append("max_mp cannot be negative: %s" % String(stable_id))
	if attributes.size() != 6:
		errors.append("characters require exactly six attributes: %s" % String(stable_id))
	for attribute in attributes:
		if attribute < 0:
			errors.append("attributes cannot be negative: %s" % String(stable_id))
	return errors