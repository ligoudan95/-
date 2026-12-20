@tool
extends RefCounted

const Skills = preload("res://scripts/domain/skill_rules.gd")
const BOSS := "enemy.ruin_devourer"
const NONE := Vector2i(-1,-1)


static func cross(b, center: Vector2i) -> Array:
	var cells := [center]
	for d in BattleGrid.DIRECTIONS:
		if b.grid.open(center+d): cells.append(center+d)
	return cells


static func prepare(b, p: Dictionary) -> Dictionary:
	var u: Dictionary = b.actor()
	var cell: Vector2i = p.cell
	var delta: Vector2i = cell-u.pos
	var distance := BattleGrid.distance(u.pos,cell)
	var cells: Dictionary = b.occupied()
	var invalid := Skills.invalid("专长目标、路径或资源无效")
	if not u.enemy or u.used or b.ap < 2 or not b.grid.open(cell): return invalid
	p.merge({"area":[cell],"hits":[],"mp":0,"cost":2},true)
	var base := 0
	match u.template:
		"enemy.raider":
			p.label = "猛扑"
			p.route = []
			var found := false
			for pos in b.grid.paths(u.pos,cells,2):
				if BattleGrid.distance(pos,cell)==1:
					if u.pos != pos: p.route = b.grid.via(u.pos,[pos],cells,2)
					p.push = cell + (cell-pos)
					found = true
					break
			if not found: return invalid
			base = 5
		"enemy.shaman":
			if cells.has(cell) or distance>4 or not b.grid.visible(u.pos,cell) or u.mp<4: return invalid
			p.label = "泥沼"
			p.area = cross(b,cell)
			p.mp = 4
			return p
		"enemy.crossbow_elite":
			if distance>6 or not b.grid.visible(u.pos,cell): return invalid
			p.label = "穿甲射击"
			base = 8
		"enemy.screech_bat":
			if distance!=0 or u.mp<3: return invalid
			p.label = "尖啸"
			p.area = cross(b,cell).slice(1)
			p.mp = 3
			base = 3
		"enemy.thornback":
			if distance not in [2,3] or (delta.x!=0 and delta.y!=0) or not b.grid.visible(u.pos,cell): return invalid
			for i in range(1,distance):
				if cells.has(u.pos + delta.sign()*i): return invalid
			p.label = "冲撞"
			p.push = cell + delta.sign()
			base = 7
		BOSS:
			if cell == b.warning and u.mp>=5 and distance<=5 and b.grid.visible(u.pos,cell):
				p.label = "震荡"
				p.mp = 5
				p.area = cross(b,cell)
				base = 6
			elif distance==1:
				p.label = "横扫"
				var side := Vector2i(delta.y,delta.x)
				for pos in [cell-side,cell+side]:
					if b.grid.visible(u.pos,pos): p.area.append(pos)
				base = 8
			else: return invalid
		_: return invalid
	for pos in p.area:
		if not cells.has(pos): continue
		var t: Dictionary = b.units[cells[pos]]
		if not t.enemy and t.hp>0: p.hits.append(Skills.strike(b,u,t,"",base))
	if p.hits.is_empty(): return invalid
	p.attack = true
	if u.attacked: return invalid
	if u.moved and not p.get("route",[]).is_empty(): return invalid
	p.target = p.hits[0].id
	p.damage = p.hits[0].damage
	p.chance = p.hits[0].chance
	return p


static func pick(b) -> Dictionary:
	var u: Dictionary = b.actor()
	if u.used or b.ap<2: return {}
	var candidates := []
	match u.template:
		"enemy.shaman":
			if not b.mud.is_empty(): return {}
			for t in b.living(false):
				for d in BattleGrid.DIRECTIONS: candidates.append(t.pos+d)
		"enemy.screech_bat": candidates.append(u.pos)
		BOSS:
			if b.warning!=NONE:
				var locked: Dictionary = b.preview("special",b.warning)
				if locked.ok and locked.mp==5: return locked
			for d in BattleGrid.DIRECTIONS: candidates.append(u.pos+d)
		"enemy.crossbow_elite","enemy.thornback","enemy.raider":
			for t in b.living(false): candidates.append(t.pos)
		_: return {}
	var high := -1
	var best := {}
	for pos in candidates:
		var p: Dictionary = b.preview("special",pos)
		if not p.ok: continue
		var score := 0
		for t in b.living(false):
			if t.pos not in p.area: continue
			score += 25
			for hit in p.hits:
				if hit.id == t.id and hit.loss >= t.hp: score += 100
			if t.role in ["法师","牧师"]: score += 25
			if t.hp < t.max_hp: score += 15
			if u.template == "enemy.raider" and b.allies_near(t.pos,t)==0: score += 25
			if p.has("push") and (b.occupied().has(p.push) or not b.grid.open(p.push)): score += 10
		if score>high or (score==high and p.get("target","") < best.get("target","")):
			high = score
			best = p
	return best


static func after(b, p: Dictionary) -> String:
	var u: Dictionary = b.actor()
	if p.action == "attack" and not u.enemy and p.hit:
		var beast: Dictionary = b.units[p.target]
		if beast.template=="enemy.thornback" and beast.hp>0 and b.counter_round != b.round_number and BattleGrid.distance(u.pos,beast.pos)==1:
			b.counter_round = b.round_number
			var stats: Dictionary = b.attack_stats(beast,u,3)
			var roll: Dictionary = b.campaign.roll_range(b.STREAM,1,100,b.campaign.campaign_id.hash())
			if roll.value<=stats.chance:
				beast.effects.erase("weaken")
				var loss := mini(u.hp,Skills.absorb(b,u,stats.damage))
				b._hurt(u,loss)
				return " 反击−%d" % loss
			return " 反击未中"
	if p.action!="special": return ""
	if u.template=="enemy.shaman":
		b.mud = {"area":p.area,"until":b.round_number+1,"source":u.id}
	if u.template==BOSS: b.warning = NONE
	for hit in p.hits:
		var t: Dictionary = b.units[hit.id]
		if not hit.hit or t.hp<=0: continue
		if p.has("push") and b.grid.open(p.push) and not b.occupied().has(p.push):
			t.pos = p.push
		if u.template=="enemy.crossbow_elite": Skills.apply_status(b,u,t,"pierced")
		if u.template=="enemy.screech_bat": Skills.apply_status(b,u,t,"screech")
	return ""


static func telegraph(b, u: Dictionary) -> void:
	b.warning = NONE
	if u.mp < 5: return
	var score := -1
	for t in b.living(false):
		if BattleGrid.distance(u.pos,t.pos)>5 or not b.grid.visible(u.pos,t.pos): continue
		var priority: int = 25 * b.allies_near(t.pos,t) + (25 if t.role in ["法师","牧师"] else 0)
		if priority>score:
			b.warning = t.pos
			score = priority
