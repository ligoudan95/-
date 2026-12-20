extends RefCounted

const CombatPanel := preload("res://scripts/presentation/combat_panel.gd")
const ATLAS := preload("res://data/ui/symbols.svg")
const NAMES := [
	"quest", "resume", "settings", "train", "single",
	"quit", "back", "save", "load", "home",
	"volume", "music", "effects", "mode", "size",
	"text", "animation", "reduce", "opening", "explore",
	"char.rogue.1", "char.guard.1", "char.mage.1", "aid", "settle",
	"clinic", "growth", "potion", "log", "party",
	"move", "attack", "end", "alert", "hp",
	"mp", "gold", "device", "exit", "guide",
]


static func draw(canvas: CanvasItem, id: String, point: Vector2, color: Color, side := 24) -> void:
	if id in CharacterProgression.CATALOG.skills or id in CombatPanel.COMMANDS:
		CombatPanel.icon(canvas,id,point+Vector2.ONE*side*0.5,side,color)
		return
	var i := NAMES.find(id)
	if i < 0: return
	var source := Rect2(i%8*128,floori(i/8.0)*128,128,128)
	canvas.draw_texture_rect_region(ATLAS,Rect2(point,Vector2(side,side)),source,color)
