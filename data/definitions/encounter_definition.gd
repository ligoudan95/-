@tool
extends Resource
class_name EncounterDefinition

@export var encounter_id: String
@export var board_size: Vector2i
@export var walls: Array[Vector2i]
@export var experience: int
# Array order is the stable initiative tie-breaker. Stats are level-one combat panels.
@export var deployment: Array[Dictionary]
@export var ambush: Dictionary = {}
@export var cage := Vector2i(-1, -1)
@export var safe_point := Vector2i(-1, -1)
@export var boss_id := ""
@export var title := ""
@export var starts: Array[Vector2i]
@export var exits: Array[Vector2i]
@export var waves: Array[Array]
@export var device := Vector2i(-1,-1)
@export var target_id := ""
