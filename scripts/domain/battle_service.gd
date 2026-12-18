@tool
extends RefCounted
class_name BattleService

const OPENING := preload("res://data/encounters/forest_opening.tres")
const STREAM := "battle.opening.hit"
const REWARD := "encounter.rescue_01.opening.victory"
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


func _init(state: CampaignState) -> void:
	campaign = state
	for panel in OPENING.deployment:
		var unit := panel.duplicate(true)
		unit.index = units.size()
		unit.hp = unit.max_hp
		unit.facing = -1 if unit.enemy else 1
		units[unit.id] = unit
	order = initiative()


func actor() -> Dictionary:
	return units[order[turn]]


func initiative() -> Array:
	var ids := units.keys().filter(func(id): return units[id].hp > 0)
	ids.sort_custom(func(a, b):
		if units[a].agility == units[b].agility:
			return units[a].index < units[b].index
		return units[a].agility > units[b].agility)
	return ids


func occupied() -> Dictionary:
	var cells := {}
	for unit in units.values():
		if unit.hp > 0 or not unit.enemy:
			cells[unit.pos] = unit.id
	return cells


func living(enemy: bool) -> Array:
	return units.values().filter(func(u): return u.hp > 0 and u.enemy == enemy)


func start() -> bool:
	if phase != "deployment":
		return false
	phase = "active"
	revision += 1
	_next_round()
	return true


func _next_round() -> void:
	round_number += 1
	order = initiative()
	turn = 0
	ap = 2 if actor().enemy else 3


func _advance() -> void:
	ap = 0
	while turn + 1 < order.size():
		turn += 1
		if actor().hp > 0:
			ap = 2 if actor().enemy else 3
			return
	_next_round()


func reachable(points: Array = []) -> Dictionary:
	var u := actor()
	var cells := occupied()
	var route := grid.via(u.pos, points, cells, u.stride)
	if route.is_empty() and not points.is_empty():
		return {}
	var options := grid.paths(u.pos if points.is_empty() else points.back(), cells, u.stride - route.size())
	options.erase(u.pos if points.is_empty() else points.back())
	return options


static func attack_stats(source: Dictionary, target: Dictionary) -> Dictionary:
	var aim := (80 if source.enemy else 85) + 2 * floori((source.primary - 10) / 2.0)
	var dodge := maxi(0, 2 * floori((target.agility - 10) / 2.0))
	# Opening panels are level 1, with primary attributes at creation values.
	return {"chance": clampi(aim - dodge, 5, 95), "damage": maxi(1, 4 - target.defense)}


func preview(action: String, cell: Vector2i = Vector2i.ZERO, via: Array = []) -> Dictionary:
	if phase != "active" or ap <= 0:
		return _reject("当前不能行动")
	var u := actor()
	var plan := {"ok": true, "action": action, "cell": cell, "via": via.duplicate(),
		"actor": u.id, "revision": revision, "battle_instance": get_instance_id(), "cost": 1}
	match action:
		"end":
			plan.cost = ap
		"move":
			var route := grid.via(u.pos, via + [cell], occupied(), u.stride)
			if route.is_empty():
				return _reject("无法到达，请选择高亮空格")
			plan.route = route
		"attack":
			var id: String = occupied().get(cell, "")
			if id.is_empty() or units[id].enemy == u.enemy or units[id].hp <= 0:
				return _reject("请选择存活的敌人")
			if BattleGrid.distance(u.pos, cell) > u.reach:
				return _reject("超出普攻射程，请先靠近")
			if not grid.visible(u.pos, cell):
				return _reject("石墙阻挡了视线")
			plan.target = id
			plan.merge(attack_stats(u, units[id]))
		_:
			return _reject("未知行动")
	return plan


func execute(plan: Dictionary, enemy_turn: bool = false) -> Dictionary:
	if not plan.get("ok", false) or phase != "active" or actor().enemy != enemy_turn:
		return _reject("当前无法执行此行动")
	if not plan.get("action") is String or not plan.get("cell") is Vector2i or not plan.get("via") is Array:
		return _reject("行动信息不完整，请重新选择")
	var checked := preview(plan.action, plan.cell, plan.via)
	if not checked.recursive_equal(plan, 8):
		return _reject("战况已变化，请重新选择")
	var u := actor()
	var text: String = u.label + "  结束行动"
	if plan.action == "attack":
		var target: Dictionary = units[plan.target]
		var roll := campaign.roll_range(STREAM, 1, 100, campaign.campaign_id.hash())
		if not roll.ok:
			return _reject("命中随机流异常")
		checked.roll = roll.value
		checked.hit = roll.value <= plan.chance
		checked.loss = mini(target.hp, plan.damage) if checked.hit else 0
		target.hp -= checked.loss
		var effect := "−%d" % checked.loss if checked.hit else "未命中"
		text = "%s → %s  %s  (%d/%d)" % [u.label, target.label, effect, roll.value, plan.chance]
	if plan.action == "move":
		text = "%s  移至 (%d, %d)" % [u.label, plan.cell.x, plan.cell.y]
	if plan.action != "end":
		var delta: Vector2i = plan.cell - u.pos
		if delta.x != delta.y:
			u.facing = signi(delta.x - delta.y)
	if plan.action == "move":
		u.pos = plan.cell
	ap -= checked.cost
	revision += 1
	checked.event_id = "%s.%d" % [OPENING.encounter_id, revision]
	history.append(text)
	if history.size() > 100:
		history.pop_front()
	if living(true).is_empty():
		phase = "victory"
		_award()
	elif living(false).is_empty():
		phase = "defeat"
	if phase != "active":
		ap = 0
	elif ap == 0:
		_advance()
	return checked


func _award() -> void:
	if campaign.applied_settlement_ids.has(REWARD):
		return
	for unit in units.values():
		if not unit.enemy:
			var member: Dictionary = campaign.member_states[unit.id]
			member.experience += OPENING.experience
	campaign.applied_settlement_ids.append(REWARD)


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
				return preview("attack", target.pos)
			var path: Array = paths[cell]
			return preview("move", path[mini(path.size(), u.stride) - 1])
	return preview("end")


static func _reject(message: String) -> Dictionary:
	return {"ok": false, "message": message}
