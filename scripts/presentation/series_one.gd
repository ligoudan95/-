# 场景图不包含界面文字、格线、单位或判定信息。
extends RefCounted

const TITLE := preload("res://data/ui/series1/title.webp")
const HALL := preload("res://data/ui/series1/hall.webp")
const SHOP := preload("res://data/ui/series1/shop.webp")
const ROOMS := preload("res://data/ui/series1/rooms.webp")
const LAND := preload("res://data/ui/series1/land.webp")
const REGIONS := preload("res://data/ui/series1/regions.webp")
const TERRAIN := preload("res://data/ui/series1/terrain.webp")
const BADGE := preload("res://data/ui/series1/badge.png")
const ITEMS := preload("res://data/ui/series1/items.png")
const FACES := preload("res://data/ui/series1/faces.png")
const UNITS := preload("res://data/ui/series1/units.png")
const UNIT_IDS := ["char.guard","char.mage","char.rogue","char.ranger","char.priest",
	"enemy.short_blade","enemy.slinger","enemy.shaman","enemy.raider","enemy.crossbow_elite",
	"enemy.thornback","enemy.screech_bat","enemy.ruin_devourer"]
const ITEM_IDS := ["item.health","item.mana","item.root","item.grain","item.herb",
	"meal.stew","meal.cake","meal.hash","item.sealed_box"]
const SCENES := {
	"opening":[LAND,0], "camp":[LAND,1], "valley":[LAND,2], "shelter":[LAND,2],
	"testimony":[LAND,1], "reinforce":[LAND,0], "ritual":[LAND,3], "site":[LAND,3],
	"border":[REGIONS,0], "outpost":[REGIONS,0], "route":[REGIONS,1],
	"breakout":[REGIONS,1], "detour_normal":[REGIONS,1], "detour_critical":[REGIONS,1],
	"ruins":[REGIONS,2], "elite":[REGIONS,2], "final":[REGIONS,3],
	"clinic":[ROOMS,0], "forge":[ROOMS,1], "kitchen":[ROOMS,2], "desk":[ROOMS,3],
	"shop":[SHOP,-1], "guild":[TITLE,-1], "hall":[HALL,-1]
}


static func backdrop(ui: Control, place: String, tint := Color.WHITE) -> void:
	var area := Rect2(-ui.position/ui.scale,ui.get_viewport_rect().size/ui.scale)
	_landscape(ui,place,area,tint,0.5)


static func vista(ui: Control, place: String, area: Rect2) -> void:
	# 营火与祭坛在下半幅，封印略高于画面中心。
	var focus := 0.7 if place in ["camp","testimony","ritual","site"] else 0.46
	_landscape(ui,place,area,Color.WHITE,focus)
	ui.draw_rect(area,Color("bd9c69"),false,1)


static func _landscape(ui: Control, place: String, area: Rect2, tint: Color, focus: float) -> void:
	var scene: Array = SCENES.get(place,SCENES.hall)
	var texture: Texture2D = scene[0]
	var index: int = scene[1]
	var region := Rect2(Vector2.ZERO,texture.get_size())
	if index >= 0:
		region.size *= 0.5
		region.position = region.size * Vector2(index % 2,index >> 1)
		region = region.grow(-5)
	var factor := maxf(area.size.x/region.size.x,area.size.y/region.size.y)
	region.position += (region.size-area.size/factor)*Vector2(0.5,focus)
	region.size = area.size/factor
	ui.draw_texture_rect_region(texture,area,region,tint)


static func item(ui: CanvasItem, id: String, x: float, y: float, size := 32) -> void:
	var slot := ITEM_IDS.find(id)
	if slot >= 0:
		ui.draw_texture_rect_region(ITEMS,Rect2(x,y,size,size),Rect2(slot*160,0,160,160))


static func face(ui: CanvasItem, id: String, rect: Rect2) -> void:
	var slot := UNIT_IDS.find(id)
	if slot < 0: return
	ui.draw_rect(rect,Color("52303c") if id.begins_with("enemy.") else Color("235364"))
	ui.draw_texture_rect_region(FACES,rect,Rect2(slot*256,0,256,256))
	ui.draw_rect(rect,Color("c6a86e"),false,1)


static func panel(ui: CanvasItem, rect: Rect2, color := Color("102639ed")) -> void:
	ui.draw_rect(rect,color)
	ui.draw_rect(rect,Color("bd9c69"),false,1)
	ui.draw_rect(rect.grow(-4),Color("cba96947"),false,1)
