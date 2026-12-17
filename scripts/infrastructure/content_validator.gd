@tool
extends RefCounted
class_name ContentValidator


static func validate_definitions(characters: Array, quests: Array) -> Array[String]:
	var errors: Array[String] = []
	var character_ids := {}
	for definition in characters:
		if not definition is CharacterDefinition:
			errors.append("character entry is not a CharacterDefinition")
			continue
		var character := definition as CharacterDefinition
		var character_id := String(character.stable_id)
		if character_ids.has(character_id):
			errors.append("duplicate character ID: %s" % character_id)
		character_ids[character_id] = true
		errors.append_array(character.validate_definition())
	var quest_ids := {}
	var quest_definitions: Array[QuestDefinition] = []
	for definition in quests:
		if not definition is QuestDefinition:
			errors.append("quest entry is not a QuestDefinition")
			continue
		var quest := definition as QuestDefinition
		var quest_id := String(quest.stable_id)
		if quest_ids.has(quest_id):
			errors.append("duplicate quest ID: %s" % quest_id)
		quest_ids[quest_id] = true
		quest_definitions.append(quest)
		errors.append_array(quest.validate_definition())
	for quest in quest_definitions:
		for character_id in quest.required_character_ids:
			if not character_ids.has(character_id):
				errors.append("quest %s references missing character %s" % [String(quest.stable_id), character_id])
	return errors