@tool
extends Resource
class_name EncounterDefinition

@export var encounter_id: String
@export var board_size: Vector2i
@export var walls: Array[Vector2i]
@export var experience: int
# Array order is the stable initiative tie-breaker. Stats are level-one combat panels.
@export var deployment: Array[Dictionary]
