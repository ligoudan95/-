extends Control
class_name ForestBoard

const GOLD := Color("ffd681")
const MINT := Color("77e4cc")
const RED := Color("ff9986")
const INK := Color("0f1d26")
const ORIGIN := Vector2(426, 160)
const TILE := [Vector2(0,-20), Vector2(40,0), Vector2(0,20), Vector2(-40,0)]
var game := BattleSession.new()
var b: BattleService:
	get: return game.battle
var cursor: Vector2i
var points := []
var pending := {}
var manual := false
var font := SystemFont.new()


func center(cell: Vector2i) -> Vector2:
	return ORIGIN + Vector2((cell.x - cell.y) * 40, (cell.x + cell.y) * 20)


func cell_at(p: Vector2) -> Vector2i:
	var d := p - ORIGIN
	return Vector2i(roundi(d.x / 80 + d.y / 40), roundi(d.y / 40 - d.x / 80))


func text(x: float, y: float, s: String, size_px: int, color: Color, width := -1) -> void:
	var align := HORIZONTAL_ALIGNMENT_CENTER if width > 0 else HORIZONTAL_ALIGNMENT_LEFT
	draw_string(font, Vector2(x,y), s, align, width, size_px, color)


func poly(coords: Array, color: Color) -> void:
	var vertices := PackedVector2Array()
	for i in range(0, coords.size(), 2):
		vertices.append(Vector2(coords[i], coords[i+1]))
	draw_colored_polygon(vertices, color)


func diamond(p: Vector2, color: Color, scale_factor := 1.0, line := 0.0) -> void:
	var vertices := PackedVector2Array()
	for vertex in TILE:
		vertices.append(p + vertex * scale_factor)
	if line == 0:
		draw_colored_polygon(vertices, color)
	else:
		vertices.append(vertices[0])
		draw_polyline(vertices, color, line, true)


func _forest(rng: RandomNumberGenerator) -> void:
	draw_rect(Rect2(-2000,-2000,5200,4800), Color("101f26"))
	for row in 16:
		for x in 21:
			var p := Vector2(x*48 + rng.randi_range(-24,24), 66 + row*40 + rng.randi_range(-10,10))
			var distance := absf(p.x - 466) + absf(p.y - 360)*2
			if distance < 475:
				continue
			var light := rng.randf_range(0.02,0.28)
			var shade := Color("14292e").lerp(Color("39856c"), light)
			var s := rng.randf_range(0.65,1.5)
			draw_set_transform(p, 0, Vector2(s, s))
			for tier in 3:
				var w := 28 - tier*6
				var h := -tier*15
				poly([-w,h,0,h-42,w,h,0,h+6],shade)
				poly([-w,h,0,h-42,-3,h-8,5,h+4],shade.lightened(0.045))
			draw_set_transform(Vector2.ZERO)
	for i in 110:
		var p := Vector2(rng.randi_range(8,920), rng.randi_range(80,620))
		draw_circle(p,rng.randf_range(0.6,1.7),Color("cae89c88"))


func _stone(p: Vector2) -> void:
	draw_set_transform(p)
	poly([-38,0,0,19,0,-10,-38,-29],Color("536267"))
	poly([0,19,38,0,38,-29,0,-10],Color("344449"))
	for y in [-20,-10]:
		draw_polyline(PackedVector2Array([Vector2(-38,y),Vector2(0,y+19),Vector2(38,y)]),INK,1)
	diamond(Vector2(0,-29),Color("94a399"),0.95)
	diamond(Vector2(0,-29),Color("b6c0a6"),0.88,1.2)
	poly([-33,-29,-4,-43,14,-37,-5,-36,-11,-30],Color("728558"))
	draw_set_transform(Vector2.ZERO)


func _piece(u: Dictionary) -> void:
	var p := center(u.pos)
	var accent := RED if u.enemy else MINT
	if u.hp <= 0:
		text(p.x-25,p.y+6,"倒地",15,Color.WHITE,50)
		return
	var active: bool = b.phase == "active" and u.id == b.actor().id
	var color: Color = [Color("5288bd"),Color("9776bd"),Color("269789"),Color("b95345"),Color("d58541"),Color("b95345")][u.index]
	draw_set_transform(p,0,Vector2(u.facing,1))
	diamond(Vector2.ZERO, INK,0.64)
	diamond(Vector2.ZERO, GOLD if active else accent,0.62,2)
	for x in [-6,6]:
		draw_circle(Vector2(x,-3),5,Color("332b28"))
	poly([-14,-6,-9,-26,8,-26,13,-6,0,-3],color)
	poly([-13,-6,-9,-25,-5,-21,-2,-5],color.darkened(0.25))
	draw_line(Vector2(-7,-13),Vector2(8,-13),Color("543d37"),4)
	draw_circle(Vector2(2,-13),2,GOLD)
	draw_circle(Vector2(0,-31),16,INK)
	draw_circle(Vector2(0,-31),14,color)
	var skin := Color("b2cb78") if u.enemy else Color("ffcf98")
	draw_circle(Vector2(3,-29),11,skin)
	if u.enemy:
		poly([-8,-35,-24,-41,-17,-29,-9,-26],skin)
		poly([10,-34,22,-39,14,-27],skin)
		poly([-13,-35,-5,-43,4,-45,13,-36,5,-38,-1,-34],Color("687e49"))
		draw_line(Vector2(-3,-34),Vector2(5,-31),INK,2.6)
		poly([3,-21,4,-26,7,-23],Color.WHITE)
	elif u.role == "法师":
		poly([-23,-34,-10,-44,-17,-57,1,-52,14,-38,22,-34,-5,-31],Color("574a85"))
		draw_line(Vector2(-12,-41),Vector2(11,-39),GOLD,3)
	elif u.role == "战士":
		poly([-16,-24,-16,-40,-7,-48,7,-48,16,-39,16,-34,-6,-34,-9,-24],Color("b2cddd"))
		poly([-1,-48,3,-56,-8,-56,-13,-50],RED)
		draw_line(Vector2(4,-47),Vector2(5,-32),Color("7595a8"),4)
	else:
		poly([-15,-27,-17,-46,-10,-50,6,-45,15,-35,1,-37,-8,-30],color)
		poly([-13,-25,13,-25,6,-18,-19,-16],Color("184652"))
		poly([-9,-24,-25,-27,-32,-22,-15,-18],GOLD)
	for x in [2,10]:
		draw_line(Vector2(x,-31),Vector2(x,-27),INK,2.8)
	if u.role == "法师" or u.reach > 1:
		draw_line(Vector2(16,-4),Vector2(19,-35),Color("734533"),4)
		if u.enemy:
			draw_line(Vector2(19,-31),Vector2(25,-38),Color("e8b372"),3)
		else:
			draw_circle(Vector2(19,-37),6,GOLD)
			draw_circle(Vector2(19,-38),4,Color("a5ffff"))
	else:
		poly([12,-13,18,-11,29,-34,21,-29],Color("e3f2ed"))
		draw_line(Vector2(11,-18),Vector2(22,-13),GOLD,3)
	if u.role == "战士":
		poly([-21,-22,-5,-22,-5,-10,-13,-4,-21,-10],GOLD)
		poly([-19,-20,-7,-20,-7,-12,-13,-7,-19,-12],color)
	draw_set_transform(Vector2.ZERO)
	draw_rect(Rect2(p.x-20,p.y+8,40,6),INK)
	draw_rect(Rect2(p.x-18,p.y+10,36.0*u.hp/u.max_hp,2.5),accent)
	if active:
		draw_colored_polygon(PackedVector2Array([p+Vector2(-7,-68),p+Vector2(7,-68),p+Vector2(0,-60)]),GOLD)


func draw_board() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 139
	_forest(rng)
	var playable: bool = b.phase == "active" and not b.actor().enemy
	var options := b.reachable(points) if playable else {}
	var rows := []
	for i in 120:
		var cell := Vector2i(i % 12, floori(i/12.0))
		rows.append(cell)
		var p := center(cell)
		if cell.x == 11 or cell.y == 9:
			diamond(p+Vector2(0,16),Color("223337"))
			diamond(p+Vector2(0,8),Color("394840"))
	for cell: Vector2i in rows:
		var p := center(cell)
		var trail := cell.y in [2,6,7] or (cell.x in [3,7] and cell.y in [3,4,5])
		var base := Color("927c58") if trail else Color("547357")
		diamond(p,base.lightened(rng.randf_range(0,0.095)))
		for i in 7:
			var dot := p + Vector2(rng.randf_range(-19,19),rng.randf_range(-8,8))
			draw_line(dot,dot+Vector2(3,0 if trail else -3),Color("efe49a50"),1.7)
		diamond(p,Color("233931b0"),1,1.3)
		if options.has(cell):
			diamond(p,Color("39ccbe66"),0.98)
			diamond(p,Color("87f6dcaa"),0.9,1.4)
	if playable:
		for target in b.living(true):
			if b.preview("attack",target.pos).ok:
				diamond(center(target.pos),RED,0.94,3)
		var route: Array = b.grid.via(b.actor().pos,points,b.occupied(),b.actor().stride)
		if pending.has("route"):
			route = pending.route
		elif options.has(cursor):
			route += options[cursor]
		var prev := center(b.actor().pos)
		for step in route:
			draw_line(prev,center(step),GOLD,3,true)
			draw_circle(center(step),5 if points.has(step) else 3,GOLD)
			prev = center(step)
	diamond(center(cursor),GOLD,0.96,3)
	var occupied := b.occupied()
	rows.sort_custom(func(a,c): return a.x+a.y < c.x+c.y)
	for cell in rows:
		if b.grid.walls.has(cell):
			_stone(center(cell))
		elif occupied.has(cell):
			_piece(b.units[occupied[cell]])
