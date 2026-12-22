extends Control
class_name ForestBoard

const GOLD := Color("ffd681")
const MINT := Color("77e4cc")
const RED := Color("ff9986")
const INK := Color("0f1d26")
# Logical +X runs from lower left to upper right. Only the projection changes.
const ORIGIN := Vector2(426, 560)
const TILE := [Vector2(0,-20), Vector2(40,0), Vector2(0,20), Vector2(-40,0)]
const Rescue = preload("res://scripts/application/rescue_session.gd")
var rescue: Rescue
var game := BattleSession.new()
var b: BattleService:
	get: return rescue.battle if rescue and rescue.battle else game.battle
var cursor: Vector2i
var points := []
var pending := {}
var manual := false
var mode := ""
var skill_key := ""
var secondary := {}
var intent := {}
var motion := {}
var drawing_grid := false
var zoom := 1.5
var board_offset := Vector2.ZERO
# 手动视野只属于当前战斗，行动条悬停时可临时查看远端角色。
var pan_offset := Vector2.ZERO
var pan_battle_id := 0
# 给角色头顶的行动指针、脚下光圈和两侧边界留出空间。
const SIDEBAR := Rect2(1016,92,240,606)
const FOOTER := Rect2(24,600,976,98)
const BOARD_AREA := Rect2(0,76,SIDEBAR.position.x,FOOTER.position.y-76)
const SAFE_FEET := Rect2(42,184,BOARD_AREA.size.x-84,FOOTER.position.y-214)
const PIVOT := Vector2(466,360)
const LOGICAL_SIZE := Vector2(1280,720)
var font := SystemFont.new()
var feedback_time := 0.0


func center(cell: Vector2i) -> Vector2:
	if drawing_grid: return project_cell(cell)
	return board_offset + PIVOT + (project_cell(cell) - PIVOT) * zoom


func _frame_units(positions: Dictionary, focus_point: Vector2, options: Dictionary, hovered: String, keyboard_cursor: bool) -> void:
	# 优先保留当前构图。能同时容纳全队时，平移到足以露出最边缘血条的位置。
	var focus_feet := PIVOT + (focus_point - PIVOT) * zoom
	var near := SAFE_FEET.position - focus_feet
	var far := SAFE_FEET.end - focus_feet
	if pan_battle_id == b.get_instance_id():
		if keyboard_cursor and not hovered and not motion:
			pan_offset = pan_offset.clamp(near,far)
		board_offset = pan_offset.clamp(near,far) if hovered else pan_offset
		return
	for point in positions.values():
		var feet: Vector2 = PIVOT + (point - PIVOT) * zoom
		near = near.max(Vector2(32,146) - feet)
		far = far.min(Vector2(BOARD_AREA.end.x-32,FOOTER.position.y-14) - feet)
	var candidate := Vector2.ZERO.clamp(near,far.max(near))
	# 先容纳整个移动范围，再保证键盘光标或行动条悬停对象可见。
	if options:
		var margin := Vector2(40,20)*zoom + Vector2(4,4)
		var bounds := Rect2(project_cell(b.actor().pos),Vector2.ZERO)
		for cell in options: bounds = bounds.expand(project_cell(cell))
		var first := PIVOT + (bounds.position-PIVOT)*zoom
		var last := PIVOT + (bounds.end-PIVOT)*zoom
		var lower := BOARD_AREA.position+margin-first
		var upper := BOARD_AREA.end-margin-last
		candidate = candidate.clamp(lower,upper.max(lower))
	# 播放动作时沿用确认前的视野，避免移动格消失的瞬间镜头跳回原点。
	if motion and not hovered: candidate = board_offset
	board_offset = candidate.clamp(SAFE_FEET.position-focus_feet,SAFE_FEET.end-focus_feet)


func project_cell(cell: Vector2i) -> Vector2:
	return ORIGIN + Vector2((cell.x - cell.y) * 40, -(cell.x + cell.y) * 20)


func cell_at(p: Vector2) -> Vector2i:
	var d := (p-board_offset-PIVOT)/zoom + PIVOT - ORIGIN
	return Vector2i(roundi(d.x / 80 - d.y / 40), roundi(-d.y / 40 - d.x / 80))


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


const Art := preload("res://scripts/presentation/series_one.gd")
const PIECES := Art.UNITS
const PIECE_IDS := Art.UNIT_IDS
const PIECE_SCALE := 3
const PIECE_RECT := Rect2(-40,-60,80,72)
# 每个角色一张 6 列 5 行的图集，动作连续排列，允许跨行。
const IDLE := 0
const ATTACK := 4
const HIT := 10
const WALK := 14
const SKILL := 20
const FALL := 26
const CONTACT := 0.5
var piece_textures := {}
var piece_masks := {}
const CombatCatalog := preload("res://scripts/domain/character_progression.gd").CATALOG


func _terrain_index() -> int:
	if b.encounter.boss_id != "": return 3
	if b.encounter.encounter_id.begins_with("encounter.ruin_03."): return 2
	if b.encounter.encounter_id.begins_with("encounter.relic_02."): return 1
	return 0


func _ground(index: int) -> void:
	# 把同一张手绘地表映到棋盘的四个外角，格线始终跟随逻辑格。
	var size := b.grid.bounds.size
	var corners := PackedVector2Array([project_cell(Vector2i(0,size.y-1))+Vector2(-40,0),
		project_cell(size-Vector2i.ONE)+Vector2(0,-20),
		project_cell(Vector2i(size.x-1,0))+Vector2(40,0),ORIGIN+Vector2(0,20)])
	var uv := PackedVector2Array()
	for point in corners:
		var local := (point-ORIGIN+Vector2(size.y*40,(size.x+size.y-1)*20))/Vector2(40,20)/(size.x+size.y)
		uv.append((Vector2(index%2,index>>1)+Vector2.ONE*0.01+local*0.98)*0.5)
	draw_polygon(corners,PackedColorArray([Color("dddfe5")]),uv,Art.TERRAIN)
	corners.append(corners[0])
	draw_polyline(corners,Color("192635"),4,true)
	draw_polyline(corners,Color("d6c18a"),1.5,true)
	for x in size.x:
		for y in size.y:
			diamond(project_cell(Vector2i(x,y)),Color("11213572"),1.0,0.8)


func _grid_transform(point := Vector2.ZERO, facing := 1, fixed_size := false) -> void:
	var factor := 1.0 if fixed_size else zoom
	draw_set_transform(board_offset + PIVOT + (point-PIVOT)*zoom,0,Vector2(facing*factor,factor))


func _stone(p: Vector2) -> void:
	_grid_transform(p)
	poly([-38,0,0,19,0,-10,-38,-29],Color("536267"))
	poly([0,19,38,0,38,-29,0,-10],Color("344449"))
	for y in [-20,-10]:
		draw_polyline(PackedVector2Array([Vector2(-38,y),Vector2(0,y+19),Vector2(38,y)]),INK,1)
	diamond(Vector2(0,-29),Color("94a399"),0.95)
	diamond(Vector2(0,-29),Color("b6c0a6"),0.88,1.2)
	poly([-33,-29,-4,-43,14,-37,-5,-36,-11,-30],Color("728558"))
	_grid_transform()


func _piece_position(u: Dictionary) -> Vector2:
	var p := center(u.pos)
	if motion:
		var t: float = motion.t
		if u.id == motion.actor:
			if motion.route:
				var path: Array = [motion.origin]+motion.route
				var f := t*(path.size()-1)
				p = center(path[floori(f)]).lerp(center(path[ceili(f)]),f-floor(f))
				p.y -= 4*absf(sin(f*PI))
			else: p += p.direction_to(center(motion.cell))*sin(t*PI)*13
		elif u.id in motion.struck and t >= CONTACT:
			p.x += 2*sin((t-CONTACT)*TAU*4)
	return p


func _acting(u: Dictionary) -> bool:
	return b.phase == "active" and u.id == motion.get("actor",b.actor().id)


func _piece_texture(template: String) -> Texture2D:
	if not piece_textures.has(template):
		var texture := PIECES
		var path := "res://data/ui/series1/motion/%s.png" % template.get_extension()
		if template in PIECE_IDS and ResourceLoader.exists(path):
			var atlas := load(path) as Texture2D
			if atlas and atlas.get_size() == PIECE_RECT.size * PIECE_SCALE * Vector2(6,6):
				texture = atlas
		piece_textures[template] = texture
	return piece_textures[template]


func _idle_enabled() -> bool:
	return b.phase == "active"


func _piece_frame(u: Dictionary) -> int:
	if motion:
		var t: float = motion.t
		if u.id in motion.struck and t >= CONTACT:
			var reaction := FALL if u.hp <= 0 else HIT
			return reaction + mini(3, int(4 * (t-CONTACT) / (1.0-CONTACT)))
		if u.id == motion.actor:
			var frame := mini(5,int(t*6))
			match motion.kind:
				"move": return WALK + frame
				"attack": return ATTACK + frame
				"skill", "alert": return SKILL + frame
		if u.id in motion.struck: return IDLE
	if u.hp <= 0: return FALL + 3
	if not _idle_enabled(): return IDLE
	return IDLE + (int(feedback_time * 3) + int(u.index)) % 4


func _piece_source(u: Dictionary) -> Rect2:
	var size := PIECE_RECT.size * PIECE_SCALE
	if _piece_texture(u.template) == PIECES:
		return Rect2(Vector2(maxi(0,PIECE_IDS.find(u.template))*size.x,0),size)
	var frame := _piece_frame(u)
	return Rect2(Vector2(frame % 6, floori(frame / 6.0))*size,size)


func _piece_facing(u: Dictionary) -> int:
	if motion and motion.actor == u.id and motion.kind == "move" and motion.route:
		var step := mini(int(motion.t * motion.route.size()),motion.route.size()-1)
		var start: Vector2i = motion.origin if step == 0 else motion.route[step-1]
		var direction: Vector2i = motion.route[step] - start
		return signi(direction.x - direction.y)
	return u.facing


func _on_piece(u: Dictionary, delta: Vector2) -> bool:
	# 与绘制共用贴图、朝向和固定大小，透明部分仍可点到后方地面。
	delta.x *= _piece_facing(u)
	if not PIECE_RECT.has_point(delta): return false
	var pixel := _piece_source(u).position + (delta - PIECE_RECT.position)*PIECE_SCALE
	var texture := _piece_texture(u.template)
	if not piece_masks.has(texture):
		var mask := BitMap.new()
		mask.create_from_image_alpha(texture.get_image())
		piece_masks[texture] = mask
	return piece_masks[texture].get_bit(int(pixel.x),int(pixel.y))


func _piece(u: Dictionary, p: Vector2, attackable: bool, hovered: bool) -> void:
	var accent := RED if u.enemy else MINT
	_grid_transform(p,1,true)
	if hovered:
		draw_circle(Vector2(0,-24),36,Color(GOLD,0.26))
		diamond(Vector2.ZERO,INK,0.97,6)
		diamond(Vector2.ZERO,GOLD,0.97,3)
	var showing_motion_frame: bool = not motion.is_empty() and u.id in motion.struck
	if u.hp <= 0 and not showing_motion_frame:
		diamond(Vector2.ZERO,Color("782e33"),0.9)
	else:
		var active := _acting(u)
		diamond(Vector2.ZERO,INK,0.64)
		diamond(Vector2.ZERO,GOLD if active else accent,0.62,2)
	var texture := _piece_texture(u.template)
	if u.hp > 0 or texture != PIECES or showing_motion_frame:
		# 朝向只翻转角色图像，血条、文字和指针保持正向。
		_grid_transform(p,_piece_facing(u),true)
		var tint := Color("ff7777") if attackable and u.enemy else Color.WHITE
		if hovered: tint *= Color(1.45,1.45,1.45)
		draw_texture_rect_region(texture,PIECE_RECT,_piece_source(u),tint)
	_grid_transform()


const HP_BAR := Rect2(-23,-67,46,7)


func _piece_info(u: Dictionary, p: Vector2, hovered: bool, hit: Dictionary) -> void:
	_grid_transform(p,1,true)
	var accent := RED if u.enemy else MINT
	if hovered: draw_rect(HP_BAR.grow(1.5),GOLD)
	draw_rect(HP_BAR,INK)
	var fill := HP_BAR.grow(-2)
	var per_hp: float = fill.size.x / u.max_hp
	fill.size.x = per_hp*u.hp
	draw_rect(fill,accent)
	if hit and hit.loss > 0:
		var width: float = per_hp*hit.loss
		var pulse := 0.5 + 0.5*sin(feedback_time*TAU*1.5)
		var loss := Rect2(fill.end.x-width,fill.position.y-1,width,fill.size.y+2)
		draw_rect(loss,Color("873639").lerp(Color("fff7bc"),pulse))
	if b.training or u.id == b.encounter.target_id:
		text(-32,25,u.label,12,Color.WHITE,64)
	if _acting(u):
		var pulse := 0.5 + 0.5 * sin(feedback_time * TAU * 1.5)
		var cursor_color := Color("ff746b") if u.enemy else GOLD
		draw_circle(Vector2(0,-88),16+2*pulse,Color(cursor_color,0.18+0.16*pulse))
		poly([-14,-98,14,-98,0,-69],INK)
		poly([-10,-96,10,-96,0,-74],cursor_color)
		draw_polyline(PackedVector2Array([Vector2(-10,-96),Vector2(0,-74),Vector2(10,-96)]),Color.WHITE,2.5,true)
	_grid_transform()


# 直接命中的目标各自判定。奥术弹击杀爆炸与主目标共用一次命中判定。
func _forecast_hits(plan: Dictionary) -> Dictionary:
	var hits := {}
	for hit in plan.get("hits",[]):
		if b.units[hit.id].enemy: hits[hit.id] = hit
	for id in plan.get("splash",{}):
		if b.units[id].enemy: hits[id] = {"chance":plan.chance,"loss":plan.splash[id]}
	return hits


func _draw_chances(hits: Dictionary) -> void:
	if not hits: return
	var reserved: Array[Rect2] = []
	for unit in b.units.values():
		var feet := center(unit.pos)
		if unit.hp > 0:
			reserved.append(Rect2(feet+HP_BAR.position,HP_BAR.size).grow(2))
			reserved.append(Rect2(feet-Vector2(14,48),Vector2(28,26)))
			if _acting(unit): reserved.append(Rect2(feet-Vector2(15,99),Vector2(30,30)))
		elif unit.dying > 0:
			reserved.append(Rect2(feet+_dying_rect().position,_dying_rect().size))
	for id in hits:
		var feet := center(b.units[id].pos)
		if not BOARD_AREA.intersects(Rect2(feet+HP_BAR.position,HP_BAR.size)): continue
		var tag := Rect2(Vector2.ZERO,Vector2(42,19))
		# 优先贴在血条右侧，贴边或密集站位时让开其他血条和行动箭头。
		var fewest := INF
		for offset in [Vector2(26,-73),Vector2(-68,-73),Vector2(-21,-90)]:
			var candidate := Rect2(feet+offset,tag.size)
			if candidate.position.x < 0 or candidate.end.x > BOARD_AREA.end.x: continue
			candidate.position.y = clampf(candidate.position.y,BOARD_AREA.position.y,BOARD_AREA.end.y-tag.size.y)
			var overlap := 0.0
			for rect in reserved: overlap += rect.intersection(candidate).get_area()
			if overlap < fewest:
				fewest = overlap
				tag = candidate
			if overlap == 0: break
		reserved.append(tag)
		draw_rect(tag,INK)
		text(tag.position.x,tag.position.y+15,"%d%%" % hits[id].chance,15,GOLD,tag.size.x)


func _dying_rect() -> Rect2:
	# 同列前排的血条始于 40 * zoom - 67，倒计时放在它的上沿。
	return Rect2(-22,40*zoom-93,44,20)


func _dying_info(u: Dictionary, p: Vector2, hovered: bool) -> void:
	_grid_transform(p,1,true)
	var rect := _dying_rect()
	var border := GOLD if hovered else RED
	poly([-5,rect.end.y,5,rect.end.y,0,rect.end.y+5],border)
	draw_rect(rect,Color("652735"))
	draw_rect(rect,border,false,1.5)
	text(rect.position.x,rect.position.y+15,"濒死%d" % u.dying,14,Color.WHITE,rect.size.x)
	_grid_transform()


func _badge(cell: Vector2i, caption: String, color: Color) -> void:
	var p := center(cell) + Vector2(26,-6)
	_grid_transform(p,1,true)
	draw_circle(Vector2.ZERO,11,INK)
	draw_arc(Vector2.ZERO,10,0,TAU,20,color,2,true)
	text(-11,5,caption,14,color,22)
	_grid_transform()


func _backstab_cells(options: Dictionary) -> Array:
	var cells := []
	if b.actor().id != "char.rogue" or b.actor().attacked: return cells
	if mode not in ["", "skill"] or not pending.is_empty() or skill_key not in ["", "char.rogue.1"]: return cells
	for target in b.living(true):
		var side: int = -target.facing
		for delta in [Vector2i(side,0),Vector2i(0,-side),Vector2i(side,-side)]:
			var at: Vector2i = target.pos + delta
			if (at == b.actor().pos or options.has(at)) and b.grid.visible(at,target.pos) and at not in cells:
				cells.append(at)
	return cells


func _tick_feedback(delta: float) -> void:
	if b.phase == "active":
		feedback_time += delta
		queue_redraw()


func _enemy_route() -> Array:
	# 行动结算后可能已切到下一人，动画仍属于原来的移动者。
	if motion: return motion.route if b.units[motion.actor].enemy else []
	return intent.get("route",[])


func _draw_enemy_intent() -> void:
	var route := _enemy_route()
	for pos in route:
		var last: bool = pos == route.back()
		var p := center(pos)
		diamond(p,Color("e24c42b5") if last else Color("de484075"),0.96)
		diamond(p,RED,0.93,2.6 if last else 1.5)
		if last: diamond(p,Color("ffe6cb"),0.68,1.5)
	if motion or intent.get("action","end") in ["move","end"]: return
	for pos in intent.get("area",[]): diamond(center(pos),RED,0.91,3)
	if not route: draw_dashed_line(center(b.actor().pos),center(intent.cell),RED,3,8)
	diamond(center(intent.cell),RED,0.96,3)


func draw_board(hovered: String, keyboard_cursor: bool) -> void:
	var terrain := _terrain_index()
	Art.backdrop(self,["opening","border","ruins","ritual"][terrain],Color("71798a"))
	drawing_grid = true
	var positions := {}
	for u in b.units.values():
		if u.hp > 0 or u.dying > 0 or (motion and u.id in motion.struck):
			positions[u.id] = _piece_position(u)
	var focus_id: String = motion.get("actor",b.actor().id)
	var focus_point: Vector2 = positions.get(focus_id,project_cell(cursor))
	if keyboard_cursor and not motion: focus_point = project_cell(cursor)
	if hovered: focus_point = positions[hovered]
	var playable: bool = b.phase == "active" and not b.actor().enemy and motion.is_empty()
	var options := b.reachable(points) if playable and not b.actor().moved and (mode.is_empty() or skill_key=="char.rogue.1") else {}
	_frame_units(positions,focus_point,options,hovered,keyboard_cursor)
	_grid_transform()
	_ground(terrain)
	var rows := []
	if mode in ["skill","attack"]:
		for y in b.grid.bounds.size.y:
			for x in b.grid.bounds.size.x: rows.append(Vector2i(x,y))
	elif mode.is_empty():
		for cell in options:
			var p := center(cell)
			diamond(p,Color("008e9991"),0.98)
			diamond(p,Color("90ffeddd"),0.9,1.4)
			draw_circle(p,3,MINT)
	for cell in b.encounter.exits:
		diamond(center(cell),GOLD,0.9,3)
		text(center(cell).x-30,center(cell).y+5,"撤离",15,GOLD,60)
	if b.encounter.device.x >= 0:
		for d in BattleGrid.DIRECTIONS: diamond(center(b.encounter.device+d),GOLD,0.85,2)
	for pos in b.mud.get("area",[]): diamond(center(pos),Color("492a20b0"),0.94)
	if b.warning.x>=0:
		for pos in b.Enemies.cross(b,b.warning): diamond(center(pos),Color("dc3832ba"),0.9)
	_draw_enemy_intent()
	var attackable := {}
	var selected_plan := {}
	if playable:
		selected_plan = pending if pending else secondary
		var action := "attack" if mode.is_empty() else mode
		if not secondary.is_empty():
			for pos in rows:
				var secondary_plan := b.preview("skill",secondary.cell,[pos],skill_key)
				if secondary_plan.ok:
					diamond(center(pos),MINT,0.9,2)
					for hit in secondary_plan.get("hits",[]):
						if b.units[hit.id].enemy: attackable[hit.id] = true
		elif mode in ["skill","attack"]:
			var reach: int = b.actor().reach if mode == "attack" else CombatCatalog.skills[skill_key].reach
			for pos in rows:
				var distance := BattleGrid.distance(b.actor().pos,pos)
				var in_skill_range: bool = distance <= reach and b.grid.visible(b.actor().pos,pos)
				if skill_key == "char.ranger.4":
					var delta: Vector2i = pos - b.actor().pos
					in_skill_range = in_skill_range and ((delta.x == 0) != (delta.y == 0))
				if skill_key == "char.rogue.2":
					in_skill_range = b.preview("skill",pos,[],skill_key).ok
				if in_skill_range:
					diamond(center(pos),Color("398bd03b"),0.96)
					diamond(center(pos),Color("68b9f4bb"),0.94,1.4)
				var skill_plan := b.preview(mode,pos,[],skill_key)
				if skill_plan.ok:
					if not pending and pos == cursor: selected_plan = skill_plan
					for hit in skill_plan.get("hits",[]):
						if b.units[hit.id].enemy: attackable[hit.id] = true
					if not skill_plan.hits.is_empty(): diamond(center(pos),Color("f36a67cc"),0.92,2.5)
		else:
			for target in b.units.values():
				var attack_plan := b.preview(action,target.pos,[],skill_key)
				if attack_plan.ok:
					diamond(center(target.pos),MINT if mode in ["aid","potion"] else RED,0.94,3)
					for hit in attack_plan.get("hits",[]):
						if b.units[hit.id].enemy: attackable[hit.id] = true
		for pos in pending.get("area",[]): diamond(center(pos),Color("ffbc5777"),0.9)
		if pending.has("splash"):
			for offset in BattleGrid.DIRECTIONS:
				var cell: Vector2i = pending.cell + offset
				if b.grid.open(cell):
					diamond(center(cell), Color("f2796388"))
					diamond(center(cell), RED, 0.94, 2)
		var pulse := 0.5 + 0.5 * sin(feedback_time * TAU * 1.5)
		for at in _backstab_cells(options):
			diamond(center(at),Color(0.12,0.46,1.0,0.16+0.3*pulse),0.98)
			diamond(center(at),Color(0.28,0.72,1.0,0.45+0.55*pulse),0.95,2.0+0.8*pulse)
		var route := b.move_route(points)
		if pending.has("exit_path"):
			route = pending.exit_path
		elif pending.has("route"):
			route = pending.route
		elif mode.is_empty() and options.has(cursor):
			route = b.move_route(points + [cursor])
		var prev := center(b.actor().pos)
		for step in route:
			draw_line(prev,center(step),GOLD,3,true)
			draw_circle(center(step),5 if points.has(step) else 3,GOLD)
			prev = center(step)
	# 所有地格、路径和选框都在立体物件之前，避免覆盖脚下或相邻角色。
	if not motion:
		diamond(center(cursor),GOLD,0.96,3)
		if playable: diamond(center(cursor),Color.WHITE,0.81,2)
	if motion and motion.reduce and not motion.missed and motion.kind != "move":
		diamond(center(motion.cell),GOLD,0.98,3)
	_draw_objects(positions,attackable,hovered)
	_draw_badges(playable)
	_draw_impact()
	var hits := _forecast_hits(selected_plan)
	for id in positions:
		if b.units[id].hp > 0: _piece_info(b.units[id],positions[id],id == hovered,hits.get(id,{}))
	for id in positions:
		if b.units[id].dying > 0: _dying_info(b.units[id],positions[id],id == hovered)
	drawing_grid = false
	draw_set_transform(Vector2.ZERO)
	_draw_chances(hits)


func _draw_objects(positions: Dictionary, attackable: Dictionary, hovered: String) -> void:
	# 动画按当前落脚点排序，不能提前按终点决定前后遮挡。
	var objects := []
	for wall in b.grid.walls: objects.append({"cell":wall,"point":center(wall)})
	for id in positions: objects.append({"id":id,"point":positions[id]})
	objects.sort_custom(func(a,c): return a.point.y < c.point.y)
	for obj in objects:
		if obj.has("id"):
			_piece(b.units[obj.id],obj.point,attackable.has(obj.id),obj.id == hovered)
			continue
		var cell: Vector2i = obj.cell
		if cell == b.encounter.device:
			var p := center(cell)
			diamond(p,INK,0.95)
			diamond(p,GOLD,0.95,2)
			text(p.x-34,p.y+5,"装置",15,GOLD,68)
		elif cell == b.encounter.cage:
			var p := center(cell)
			var color := MINT if rescue.battle.freed else GOLD
			diamond(p,color,0.92,2)
			for x in [-16,-8,0,8,16]: draw_line(p+Vector2(x,4),p+Vector2(x,-30),color,3)
			diamond(p-Vector2(0,30),INK,0.7)
			diamond(p-Vector2(0,30),color,0.7,2)
			text(p.x-34,p.y-26,"已救出" if rescue.battle.freed else "囚笼",14,color,68)
		else:
			_stone(obj.point)


func _draw_badges(playable: bool) -> void:
	# 同一格只绘制一个徽记，预览优先于危险，危险优先于泥沼。
	var badges := {}
	for pos in b.mud.get("area",[]): badges[pos] = "泥"
	if b.warning.x >= 0:
		for pos in b.Enemies.cross(b,b.warning): badges[pos] = "!"
	if not motion:
		for pos in intent.get("area",[]): badges[pos] = "!"
		if intent.has("target") and not intent.has("area"): badges[intent.cell] = "!"
	if playable:
		for hit in pending.get("hits",[]):
			var unit: Dictionary = b.units[hit.id]
			badges[unit.pos] = "敌" if unit.enemy else "误"
		for id in pending.get("splash",{}):
			badges[b.units[id].pos] = "爆" if b.units[id].enemy else "误"
	for pos in badges: _badge(pos,badges[pos],GOLD if badges[pos] == "泥" else RED)


func _draw_impact() -> void:
	if motion and motion.kind != "move":
		if not motion.reduce and motion.t < CONTACT: return
		var target := center(motion.cell)-Vector2(0,19)
		if motion.missed:
			draw_rect(Rect2(target-Vector2(35,15),Vector2(70,29)),INK)
			text(target.x-35,target.y+6,"未命中",18,Color.WHITE,70)
		elif not motion.reduce:
			var progress: float = (motion.t-CONTACT)/(1.0-CONTACT)
			var r := progress*33
			draw_arc(target,r+4,0,TAU,32,Color(GOLD,1-progress),3,true)
			var flash := Color(Color.WHITE,maxf(0.0,1.0-progress*1.8))
			draw_line(target-Vector2(r,-r),target+Vector2(r,-r),flash,3,true)
