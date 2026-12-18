@tool
extends Resource
class_name QuestDefinition

const CURRENT_SCHEMA_VERSION := 1

@export_range(1, 99) var schema_version: int = CURRENT_SCHEMA_VERSION
@export var stable_id: StringName = &""
@export var title_key: StringName = &""
@export var start_node_id: StringName = &""
@export var node_ids: PackedStringArray = PackedStringArray()
@export var transitions: Array[Dictionary] = []
@export var required_character_ids: PackedStringArray = PackedStringArray()
@export var events: Dictionary = {}
@export var completion: Dictionary = {}


func validate_definition() -> Array[String]:
	var errors: Array[String] = []
	if schema_version != CURRENT_SCHEMA_VERSION:
		errors.append("unsupported quest schema_version: %d" % schema_version)
	if not CampaignState.is_stable_id(String(stable_id)):
		errors.append("invalid quest stable_id: %s" % String(stable_id))
	if String(title_key).is_empty():
		errors.append("title_key is required: %s" % String(stable_id))
	if node_ids.is_empty():
		errors.append("quest must contain at least one node: %s" % String(stable_id))
	var seen := {}
	for node_id in node_ids:
		if not CampaignState.is_stable_id(node_id):
			errors.append("invalid node ID %s in %s" % [node_id, String(stable_id)])
		if seen.has(node_id):
			errors.append("duplicate node ID %s in %s" % [node_id, String(stable_id)])
		seen[node_id] = true
	if not seen.has(String(start_node_id)):
		errors.append("start_node_id must reference a declared node: %s" % String(stable_id))
	for character_id in required_character_ids:
		if not CampaignState.is_stable_id(character_id):
			errors.append("invalid required character ID %s in %s" % [character_id, String(stable_id)])
	for transition in transitions:
		var from_id := str(transition.get("from", ""))
		var to_id := str(transition.get("to", ""))
		if not seen.has(from_id):
			errors.append("transition source %s is not declared in %s" % [from_id, String(stable_id)])
		if not seen.has(to_id):
			errors.append("transition target %s is not declared in %s" % [to_id, String(stable_id)])
	var event_ids := {}
	for node in events:
		var event: Dictionary = events[node]
		var id := str(event.get("id",""))
		if not seen.has(node) or not CampaignState.is_stable_id(id) or event_ids.has(id):
			errors.append("invalid event identity: %s" % id)
		event_ids[id] = true
		if event.get("dc",0) <= 0 or event.get("xp",-1) < 0 or event.get("methods",[]).is_empty():
			errors.append("missing check or reward: %s" % id)
		for outcome in ["critical","success","failure","fumble"]:
			var exits := transitions.filter(func(edge): return edge.get("from") == node and outcome in edge.get("on",[]))
			if exits.size() != 1: errors.append("expected one exit: %s / %s" % [node,outcome])
	return errors
