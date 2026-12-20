@tool
extends RefCounted
class_name BattleService

const Supplies = preload("res://scripts/domain/guild_economy.gd")
const Enemies = preload("res://scripts/domain/enemy_rules.gd")
const Skills = preload("res://scripts/domain/skill_rules.gd")
const OPENING := preload("res://data/encounters/forest_opening.tres")
const STREAM := "battle.opening.hit"
const REWARD := "encounter.rescue_01.opening.victory"
var encounter: EncounterDefinition = OPENING
var campaign: CampaignState
var grid := BattleGrid.new(OPENING)
var units := {}
var order: Array = []
var turn := 0
var round_number := 0
var ap := 0
var phase := "deployment"
var revision := 0
var history: Array = []
var training := false
var expedition := false
var trip: Dictionary = {}
var journal := []
var mud := {}
var warning := Vector2i(-1,-1)
var counter_round := 0
var first_rescue_used := false
var summon_clock := 0
var summons := 0
var queued_bats := []


func _init(state: CampaignState, deployment: Array = OPENING.deployment) -> void:
	campaign = state
	for panel in deployment:
		_add_unit(panel)
	order = initiative()


func _add_unit(panel: Dictionary) -> void:
	var unit := CharacterProgression.panel(panel, campaign)
	unit.index = units.size()
	unit.effects = {}
	unit.casts = []
	unit.spent = []
	unit.used = false
	unit.moved = false
	unit.attacked = false
	unit.fatigue = 0
	unit.slow = false
	unit.weak = 0
	unit.downs = 0
	unit.dying = 0
	unit.down_round = 0
	unit.retired = false
	unit.facing = -1 if unit.enemy else 1
	units[unit.id] = unit


func actor() -> Dictionary:
	return units[order[turn]]


func initiative() -> Array:
	var ids := units.keys().filter(func(id): return units[id].hp > 0 or units[id].dying > 0)
	ids.sort_custom(func(a, b):
		if units[a].agility == units[b].agility:
			return units[a].index < units[b].index
		return units[a].agility > units[b].agility)
	return ids


func occupied() -> Dictionary:
	var cells := {}
	for unit in units.values():
		if unit.hp > 0 or unit.dying > 0:
			cells[unit.pos] = unit.id
	return cells


func living(enemy: bool) -> Array:
	return units.values().filter(func(u): return u.hp > 0 and u.enemy == enemy)


func start() -> bool:
	if phase != "deployment":
		return false
	if not training and campaign.guild.get("phase") == "away":
		trip = campaign.quest_states[campaign.guild.next]
		if trip.effect.get("battles",0) > 0:
			trip.effect.battles -= 1
			for u in living(false):
				if u.id in trip.team and not u.retired:
					u.effects["meal.shield"] = {"value":trip.effect.shield,"source":"meal","until":2147483647,"stamp":0}
	phase = "active"
	revision += 1
	_next_round()
	return true


func _next_round() -> void:
	if round_number > 0 and units.has(Enemies.BOSS):
		_queue_summons()
	round_number += 1
	_round_start()
	_deploy_bats()
	order = initiative()
	turn = 0
	while actor().hp == 0:
		_finish_turn(actor())
		turn += 1
	ap = turn_ap(actor())
	actor().effects.erase("char.rogue.4")


func _round_start() -> void:
	pass


func turn_ap(unit: Dictionary) -> int:
	return unit.max_ap


func _queue_summons() -> void:
	var boss: Dictionary = units[Enemies.BOSS]
	if boss.hp <= 0: return
	summon_clock += 1
	var low: bool = boss.hp * 2 < boss.max_hp
	if summon_clock < (2 if summons > 0 and low else 3): return
	summon_clock = 0
	var points := [Vector2i(11,2),Vector2i(11,7),Vector2i(10,9)]
	for i in (3 if low else 2):
		summons += 1
		queued_bats.append({"id":"enemy.bat.%d" % summons,"template":"enemy.screech_bat",
			"pos":points[i],"label":"蝠%d" % summons})


func _deploy_bats() -> void:
	var occupied_cells := occupied()
	while not queued_bats.is_empty():
		var panel: Dictionary = queued_bats.front()
		var chosen := Enemies.NONE
		var nearest := 999
		for y in grid.bounds.size.y:
			for x in grid.bounds.size.x:
				var pos := Vector2i(x,y)
				if not grid.open(pos) or occupied_cells.has(pos): continue
				if encounter.device.x >= 0 and BattleGrid.distance(pos,encounter.device) == 1: continue
				var distance := BattleGrid.distance(pos,panel.pos)
				if distance < nearest:
					nearest = distance
					chosen = pos
		if chosen == Enemies.NONE: return
		queued_bats.pop_front()
		panel.pos = chosen
		occupied_cells[chosen] = panel.id
		_add_unit(panel)


func is_boss(unit: Dictionary) -> bool:
	return unit.template == Enemies.BOSS or unit.id == encounter.boss_id


func boss_dead() -> bool:
	for unit in units.values():
		if is_boss(unit) and unit.hp <= 0: return true
	return false


func walk(unit: Dictionary, path: Array) -> void:
	for pos in path:
		var delta: Vector2i = pos - unit.pos
		if delta.x != delta.y: unit.facing = signi(delta.x - delta.y)
		unit.pos = pos
		unit.moved = true


func _finish_turn(unit: Dictionary) -> void:
	Skills.expire(self,unit)
	if unit.template == Enemies.BOSS: Enemies.telegraph(self,unit)
	unit.casts.clear()
	unit.effects.erase("pierced")
	if mud.get("source") == unit.id and mud.until <= round_number: mud.clear()
	unit.used = false
	unit.moved = false
	unit.attacked = false
	unit.slow = false
	unit.fatigue = maxi(0, unit.fatigue - 1)
	unit.weak = maxi(0, unit.weak - 1)


func _advance() -> void:
	_finish_turn(actor())
	ap = 0
	while turn + 1 < order.size():
		turn += 1
		if actor().hp > 0:
			ap = turn_ap(actor())
			actor().effects.erase("char.rogue.4")
			return
		_finish_turn(actor())
	for unit in units.values():
		if unit.dying > 0 and unit.down_round < round_number:
			unit.dying -= 20
			if unit.dying <= 0:
				unit.dying = 0
				unit.retired = true
				Skills.expire(self,unit,true)
	_next_round()


func _hurt(unit: Dictionary, amount: int) -> void:
	unit.hp = maxi(0, unit.hp - amount)
	if unit.hp == 0:
		unit.effects.clear()
		if unit.enemy: Skills.expire(self,unit,true)
		if mud.get("source") == unit.id: mud.clear()
	if unit.hp == 0 and not unit.enemy:
		unit.dying = [100, 70, 40, 20][mini(unit.downs, 3)]
		unit.downs += 1
		unit.down_round = round_number
		unit.slow = false


static func budget(unit: Dictionary) -> int:
	if unit.get("bound",false): return 0
	var slow := 2 if unit.effects.has("char.mage.2") or unit.effects.has("char.ranger.3") else int(unit.slow)
	return maxi(0, unit.stride - int(unit.weak > 0) - slow)


func _mud_allowed(u: Dictionary, path: Array) -> bool:
	if mud.is_empty() or path.size() <= budget(u)-2: return true
	if u.pos in mud.area: return false
	for pos in path:
		if pos in mud.area: return false
	return true


# Every path either pays the mud penalty once or avoids the area entirely.
# Try the normal shortest path first, then find the shortest dry alternative.
func move_route(points: Array) -> Array:
	var u := actor()
	var cells := occupied()
	var route := grid.via(u.pos,points,cells,budget(u))
	if route.is_empty() or _mud_allowed(u,route): return route
	if u.pos in mud.area: return []
	for cell in mud.area: cells[cell] = true
	return grid.via(u.pos,points,cells,budget(u))


func reachable(points: Array = []) -> Dictionary:
	var u := actor()
	var route := move_route(points)
	if route.is_empty() and not points.is_empty(): return {}
	var start: Vector2i = u.pos if points.is_empty() else points.back()
	var options := grid.paths(start,occupied(),budget(u)-route.size())
	options.erase(start)
	if not mud.is_empty():
		for pos in options.keys():
			if _mud_allowed(u,route + options[pos]): continue
			var alternate := move_route(points + [pos])
			if alternate.is_empty(): options.erase(pos)
			else: options[pos] = alternate.slice(alternate.find(start)+1)
	return options


static func damage(source: Dictionary, target: Dictionary, base: int) -> int:
	var growth := 100 if source.enemy else 100 + 5 * maxi(0, source.primary - source.base_primary)
	var level := 100 + 20 * (int(source.level) - 1)
	var fatigue := 75 if source.fatigue == 1 else 100
	var weakness := 75 if source.weak > 0 else 100
	var armor := maxi(0, target.defense - (2 if target.effects.has("char.guard.3") else int(target.effects.has("pierced"))))
	var reduction := 2 if source.effects.has("weaken") else 0
	var defense := armor * (0.5 if target.get("bound",false) else 1.0)
	var hit := floori(base * level * growth * fatigue * weakness / 100000000.0 - defense - reduction)
	return maxi(1, floori(hit * 0.5) if source.get("bound",false) else hit)


static func attack_stats(source: Dictionary, target: Dictionary, base := 4) -> Dictionary:
	var aim := (80 if source.enemy else 85) + 2 * floori((source.primary - 10) / 2.0)
	var dodge := maxi(0, 2 * floori((target.agility - 10) / 2.0))
	if source.get("bound",false): aim = floori(aim * 0.5)
	if target.get("bound",false): dodge = floori(dodge * 0.5)
	return {"chance": clampi(aim - dodge, 5, 95), "damage": damage(source, target, base)}


func preview(action: String, cell: Vector2i = Vector2i.ZERO, via: Array = [], skill_key: String = "") -> Dictionary:
	if phase != "active" or ap <= 0:
		return _reject("当前不能行动")
	var u := actor()
	var plan := {"ok": true, "action": action, "cell": cell, "via": via.duplicate(),
		"actor": u.id, "revision": revision, "battle_instance": get_instance_id(), "cost": 1}
	match action:
		"end":
			plan.cost = ap
		"move":
			if u.moved: return _reject("本回合已移动")
			var route := move_route(via + [cell])
			if route.is_empty():
				return _reject("无法到达，请选择高亮空格")
			plan.route = route
		"potion":
			var target: String = occupied().get(cell,"")
			if u.enemy or skill_key not in Supplies.POTIONS or trip.get("supplies",{}).get(skill_key,0) < 1:
				return _reject("没有可用药剂")
			if target not in trip.team or units[target].hp <= 0 or units[target].retired:
				return _reject("请选择可行动的队员")
			if BattleGrid.distance(u.pos,cell)>1 or not grid.visible(u.pos,cell): return _reject("只能对自己或相邻队员使用")
			var item: Dictionary = Supplies.DATA.products[skill_key]
			var t: Dictionary = units[target]
			var gain := mini(item.amount,t["max_"+item.field]-t[item.field])
			if gain<=0: return _reject("目标资源已满")
			plan.merge({"target":target,"skill":skill_key,"gain":gain,"remaining":trip.supplies[skill_key]-1})
		"aid":
			var id: String = occupied().get(cell, "")
			if u.enemy or ap < 2 or id.is_empty() or units[id].dying <= 0:
				return _reject("急救需要 2 AP，请选择倒地队友")
			if BattleGrid.distance(u.pos, cell) != 1 or not grid.visible(u.pos, cell):
				return _reject("请移动到倒地队友相邻的一格")
			plan.cost = 2
			plan.target = id
			Skills.rescue(self,plan,units[id],1)
		"special":
			return Enemies.prepare(self,plan)
		"skill":
			return Skills.prepare(self, plan, u.id + ".1" if skill_key.is_empty() else skill_key)
		"attack", "pin":
			if u.attacked: return _reject("本回合已攻击")
			var id: String = occupied().get(cell, "")
			if id.is_empty() or units[id].enemy == u.enemy or units[id].hp <= 0:
				return _reject("请选择存活的敌人")
			if BattleGrid.distance(u.pos,cell) > u.reach or not grid.visible(u.pos,cell):
				return _reject("超出射程或视线被阻挡")
			var base := 4
			if action == "pin":
				if u.template != "enemy.slinger" or u.used: return _reject("无法再次牵制")
				plan.label = "牵制"
			elif u.template == "enemy.short_blade" and allies_near(cell,u) >= 2:
				base += 2
			var hit := Skills.strike(self,u,units[id],"",base)
			plan.target = id
			plan.hits = [hit]
			plan.chance = hit.chance
			plan.damage = hit.damage
		_:
			return _reject("未知行动")
	return plan


func execute(plan: Dictionary, enemy_turn: bool = false) -> Dictionary:
	if not plan.get("ok", false) or phase != "active" or actor().enemy != enemy_turn:
		return _reject("当前无法执行此行动")
	if not plan.get("action") is String or not plan.get("cell") is Vector2i or not plan.get("via") is Array or not plan.get("skill","") is String:
		return _reject("行动信息不完整，请重新选择")
	var checked := preview(plan.action, plan.cell, plan.via, plan.get("skill",""))
	if not checked.recursive_equal(plan, 8):
		return _reject("战况已变化，请重新选择")
	var u := actor()
	var text: String = u.label + "  结束行动"
	if checked.action in ["attack", "pin"] or checked.get("attack", false):
		u.attacked = true
	if plan.action == "move":
		walk(u,plan.route)
		text = "%s  移至 (%d, %d)" % [u.label, plan.cell.x, plan.cell.y]
	elif plan.action == "potion":
		var item: Dictionary = Supplies.DATA.products[checked.skill]
		units[checked.target][item.field] += checked.gain
		trip.supplies[checked.skill] -= 1
		text = "%s 使用%s，%s +%d" % [u.label,item.label,units[checked.target].label,checked.gain]
	elif plan.action in ["cage", "lesson", "exit", "device"]:
		text = _interact(checked)
		if text.is_empty(): return _reject("互动已失效")
	elif plan.action != "end":
		var stream: Dictionary = campaign.random_streams.get(STREAM,{})
		if not stream.is_empty() and (not str(stream.get("state","")).is_valid_int() or not str(stream.get("seed","")).is_valid_int()):
			return _reject("命中随机流异常")
		if plan.action == "aid": checked.label = "急救"
		var delta: Vector2i = plan.cell - u.pos
		if delta.x != delta.y: u.facing = signi(delta.x - delta.y)
		text = Skills.resolve(self,checked)
		text += Enemies.after(self,checked)
	if training or expedition:
		var path := []
		for step in plan.via: path.append([step.x,step.y])
		journal.append([plan.action,plan.cell.x,plan.cell.y,path,plan.get("skill","")])
	ap -= checked.cost
	revision += 1
	checked.event_id = "%s.%d" % [encounter.encounter_id, revision]
	history.append(text)
	if not expedition and not training and history.size() > 100:
		history.pop_front()
	_after_action(checked)
	if _objective_met():
		phase = "victory"
		# Leave HP, MP, revival weakness and pending fatigue on the result.
		for unit in units.values():
			unit.effects.clear()
			unit.slow = false
		mud.clear()
		warning = Enemies.NONE
		queued_bats.clear()
		if not training and not expedition and trip.is_empty(): _award()
	elif living(false).is_empty():
		phase = "defeat"
	if phase != "active":
		ap = 0
	elif ap == 0 or u.hp <= 0:
		_advance()
	return checked


func _objective_met() -> bool:
	var pending := not encounter.ambush.is_empty() and not units.has(encounter.ambush.id)
	return boss_dead() or (not pending and living(true).is_empty() and not living(false).is_empty())


func _interact(_plan: Dictionary) -> String:
	return ""


func _after_action(_plan: Dictionary) -> void:
	pass


func _award() -> void:
	if campaign.applied_settlement_ids.has(REWARD):
		return
	for unit in units.values():
		if not unit.enemy:
			var member: Dictionary = campaign.member_states[unit.id]
			member.experience += OPENING.experience
	campaign.applied_settlement_ids.append(REWARD)


func allies_near(cell: Vector2i, source: Dictionary) -> int:
	var count := 0
	for unit in living(source.enemy):
		if source.template == "enemy.short_blade" and unit.template not in ["enemy.raider","enemy.shaman","enemy.slinger","enemy.short_blade"]:
			continue
		if unit.id != source.id and BattleGrid.distance(cell, unit.pos) == 1:
			count += 1
	return count


func enemy_intent() -> Dictionary:
	if phase != "active" or not actor().enemy:
		return _reject("当前没有敌方行动")
	var u := actor()
	var special := Enemies.pick(self)
	if not special.is_empty(): return special
	var best := {}
	var high := -1
	var ranged: bool = u.template == "enemy.slinger"
	var action := "pin" if ranged and not u.used else "attack"
	var nearest := 99
	for target in living(false):
		if grid.visible(u.pos, target.pos):
			nearest = mini(nearest, BattleGrid.distance(u.pos, target.pos))
	for target in living(false):
		var plan := preview(action, target.pos)
		if not plan.ok:
			continue
		var score := 100 if plan.hits[0].loss >= target.hp else 0
		if u.template == "enemy.short_blade":
			score += 30 if target.hp < target.max_hp else 0
			score += 20 if allies_near(target.pos, u) > 0 else 0
		if ranged:
			score += 20 if allies_near(target.pos, target) == 0 else 0
			score += 15 if target.role in ["法师", "牧师"] else 0
		if BattleGrid.distance(u.pos, target.pos) == nearest:
			score += 10
		if score > high or (score == high and target.id < best.target):
			best = plan
			high = score
	if ranged and nearest == 1 and ap > 1 and high < 100:
		var escape: Vector2i = u.pos
		var margin := 1
		for cell in reachable():
			var closest := 99
			for target in living(false):
				closest = mini(closest, BattleGrid.distance(cell, target.pos))
			var aim: Vector2i = units[best.target].pos
			if closest > margin and BattleGrid.distance(cell, aim) <= u.reach and grid.visible(cell, aim):
				margin = closest
				escape = cell
		if escape != u.pos:
			return preview("move", escape)
	return approach() if best.is_empty() else best


# The first firing position reached by BFS wins. If it is beyond the current
# movement allowance, walk the same path up to the allowance and re-evaluate.
func approach() -> Dictionary:
	var u := actor()
	var targets := living(not u.enemy)
	var paths := grid.paths(u.pos, occupied(), grid.bounds.get_area())
	for cell: Vector2i in paths:
		for target in targets:
			if BattleGrid.distance(cell, target.pos) > u.reach or not grid.visible(cell, target.pos):
				continue
			if cell == u.pos:
				if not u.attacked: return preview("attack", target.pos)
				continue
			if budget(u) == 0:
				return preview("end")
			var path: Array = paths[cell]
			for length in range(mini(path.size(), budget(u)),0,-1):
				var plan := preview("move",path[length-1])
				if plan.ok: return plan
	return preview("end")


static func _reject(message: String) -> Dictionary:
	return {"ok": false, "message": message}
