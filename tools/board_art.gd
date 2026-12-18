extends ForestBoard

var layer := "forest"


func _draw() -> void:
	if layer == "forest":
		var rng := RandomNumberGenerator.new()
		rng.seed = 139
		_paint_forest(rng)
	elif layer == "terrain": _terrain()
	else:
		var catalog := CharacterProgression.CATALOG
		for i in PIECE_IDS.size():
			var id: String = PIECE_IDS[i]
			var enemy := catalog.enemies.has(id)
			var panel: Dictionary = catalog.enemies[id] if enemy else catalog.heroes[id]
			_silhouette(Vector2(40+i*80,60),{"template":id,"enemy":enemy,"role":panel.get("role",""),"reach":panel.reach})


func _paint_forest(rng: RandomNumberGenerator) -> void:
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


func _terrain() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 140
	drawing_grid = true
	_grid_transform()
	var rows := []
	for i in 120:
		var cell := Vector2i(i % 12, floori(i/12.0))
		rows.append(cell)
		var p := center(cell)
		if cell.x == 0 or cell.y == 0:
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


func _silhouette(p: Vector2,u: Dictionary) -> void:
	var colors := {"char.guard":"5288bd","char.mage":"9776bd","char.rogue":"269789","char.priest":"dbc993","char.ranger":"69a55b",
		"enemy.slinger":"d58541","enemy.shaman":"926299","enemy.thornback":"846957","enemy.screech_bat":"694276","enemy.ruin_devourer":"862838"}
	var color := Color(colors.get(u.template,"b95345"))
	draw_set_transform(p)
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
	if u.role == "游侠":
		draw_arc(Vector2(10,-19),16,-1.4,1.4,12,GOLD,3,true)
		draw_line(Vector2(13,-35),Vector2(13,-3),Color.WHITE,1)
	elif u.role == "牧师":
		draw_line(Vector2(18,-42),Vector2(18,-3),GOLD,4)
		draw_line(Vector2(11,-35),Vector2(25,-35),GOLD,5)
	elif u.role == "法师" or u.reach > 1:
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
