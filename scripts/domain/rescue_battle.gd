@tool
extends BattleService

const Departure = preload("res://scripts/domain/guild_departure.gd")
const Check = preload("res://scripts/domain/attribute_check.gd")
const LESSONS := ["char.rogue.1", "char.guard.1", "char.mage.1"]
var freed := false
var delayed := false
var attempted := false
var checks := []
var wave := 1
var escaped := {}
var bound_until := 0


func _init(state: CampaignState, map: EncounterDefinition, party: Array) -> void:
	var deployment := []
	if not map.starts.is_empty():
		for i in party.size():
			var hero: String = party[i]
			deployment.append({"id":hero,"template":hero,"label":CharacterProgression.CATALOG.heroes[hero].label,"pos":map.starts[i]})
	for slot in map.deployment:
		if slot.id == "reinforcement":
			var id: String = party.back()
			deployment.append({"id":id, "template":id, "label":CharacterProgression.CATALOG.heroes[id].label, "pos":slot.pos})
		elif slot.id in party or slot.id.begins_with("enemy."):
			deployment.append(slot)
	super(state, deployment)
	expedition = true
	encounter = map
	grid = BattleGrid.new(map)
	for u in units.values():
		if u.enemy:
			u.merge(u.get("stats", {}), true)
		else:
			var m: Dictionary = state.member_states[u.id]
			u.weak = int(m.get("weak",0))
			u.fatigue = int(m.get("fatigue",0))
	_spawn_if_ready()
	order = initiative()


func lesson() -> String:
	if encounter.ambush.is_empty(): return ""
	for skill in LESSONS:
		if not campaign.completed_tutorial_ids.has("tutorial." + skill): return skill
	return ""


func needs_explanation() -> bool:
	var skill := lesson()
	if skill.is_empty() or phase != "active": return false
	var u: Dictionary = units.get(skill.left(-2), {})
	return u.is_empty() or u.hp == 0 or living(true).is_empty() or u.mp < CharacterProgression.CATALOG.skills[skill].mp


func _spawn_if_ready() -> void:
	var entry := encounter.ambush
	if entry.is_empty() or units.has(entry.id) or lesson() != "": return
	# Use the same nearest-free-cell rule as reinforcements in training.
	queued_bats.append(entry.duplicate(true))
	_deploy_bats()
	history.append("掠夺者从石棚后方袭来！")


func _after_action(plan: Dictionary) -> void:
	if not encounter.exits.is_empty() and wave == 1:
		var crossed: bool = not actor().enemy and plan.get("route",[]).any(func(pos): return pos.x <= 5)
		if crossed or living(false).any(func(u): return u.pos.x <= 5):
			_reinforce()
			_deploy_bats()
	var skill := lesson()
	if skill != "" and (plan.action == "lesson" or plan.get("skill", "") == skill):
		campaign.completed_tutorial_ids.append("tutorial." + skill)
		_spawn_if_ready()


func turn_ap(unit: Dictionary) -> int:
	if unit.id == encounter.boss_id and delayed:
		delayed = false
		return maxi(0, unit.max_ap - 1)
	return unit.max_ap


func _finish_turn(unit: Dictionary) -> void:
	attempted = false
	super(unit)


func preview(action: String, cell := Vector2i.ZERO, via: Array = [], skill_key := "") -> Dictionary:
	if action in ["device","exit"]: return _field_preview(action,cell)
	if action not in ["cage", "lesson"]: return super(action,cell,via,skill_key)
	var plan := super("end")
	if not plan.ok: return plan
	plan.action = action
	if action == "lesson":
		if not needs_explanation(): return _reject("当前无需说明")
		plan.cost = 0
		return plan
	if actor().enemy or encounter.boss_id.is_empty() or cell != encounter.cage or freed:
		return _reject("当前没有可解救的目标")
	if BattleGrid.distance(actor().pos,cell) != 1: return _reject("请站到囚笼上下左右相邻格")
	if attempted or ap < 2: return _reject("每回合可尝试一次，需要 2 AP")
	if skill_key not in ["0","1","2"]: return _reject("请选择解救方法")
	var method: Array = Check.CAGE[int(skill_key)]
	plan.cell = cell
	plan.cost = 2
	plan.skill = skill_key
	plan.check = Check.preview(campaign,actor().id,method,method[3],false)
	return plan


func _interact(plan: Dictionary) -> String:
	if plan.action == "exit":
		# 离场后不再参与占格、目标查找和行动队列。实际生命保存在离场记录。
		escaped[actor().id] = actor().hp
		actor().hp = 0
		return actor().label + " 已自行撤离"
	if plan.action == "device":
		trip.box = false
		bound_until = round_number + 1
		units[Enemies.BOSS].bound = true
		return "消耗密封匣 · 束缚与削弱至第 %d 轮末" % bound_until
	if plan.action == "lesson": return "已阅读说明 · " + CharacterProgression.CATALOG.skills[lesson()].label
	var result := Check.roll(campaign,plan.check,"battle.rescue_01.cage")
	if result.is_empty(): return ""
	checks.append(result)
	plan.result = result
	attempted = true
	var text := "%s %s %d/%d" % [actor().label,result.label,result.total,result.dc]
	if result.success:
		freed = true
		delayed = true
		return text + " 已救出，首领迟滞"
	if result.outcome == "fumble":
		var loss: int = Skills.absorb(self,actor(),4)
		_hurt(actor(),loss)
		return text + " 大失败，生命−%d" % loss
	return text + " 失败，可再试"


func _objective_met() -> bool:
	if not encounter.exits.is_empty():
		if not trip.get("box",false) or escaped.is_empty(): return false
		for u in units.values():
			if not u.enemy and not u.retired and not escaped.has(u.id): return false
		return true
	if encounter.target_id != "":
		return units.has(encounter.target_id) and units[encounter.target_id].hp <= 0
	return super()


func _reinforce() -> void:
	queued_bats.append_array(encounter.waves[wave-1].duplicate(true))
	wave += 1
	history.append("后方追兵赶到！" if not encounter.exits.is_empty() else "遗迹 · 第 %d 阶段" % wave)


func _round_start() -> void:
	if not encounter.exits.is_empty() and wave == 1 and round_number >= 3: _reinforce()
	if encounter.device.x < 0: return
	if wave < 3 and (round_number >= wave*3 or (living(true).is_empty() and queued_bats.is_empty())):
		_reinforce()
	if bound_until > 0 and round_number > bound_until: units[Enemies.BOSS].erase("bound")


func _field_preview(action: String, cell: Vector2i) -> Dictionary:
	var p := super.preview("end")
	if not p.ok or actor().enemy: return _reject("当前不能互动")
	p.action = action
	p.cell = cell
	if action == "exit":
		if cell != actor().pos or cell not in encounter.exits or not trip.get("box",false):
			return _reject("携匣到达左侧撤离区后方可离场")
		if living(false).size() == 1:
			for u in units.values():
				if u.dying > 0: return _reject("先救起%s，再逐人离场" % u.label)
		return p
	if cell != encounter.device or cell.x < 0 or not units.has(Enemies.BOSS): return _reject("首领尚未登场")
	if bound_until or not trip.get("box",false) or not Departure.understood(campaign): return _reject("当前无法启动装置")
	if BattleGrid.distance(actor().pos,cell) != 1: return _reject("请站在装置上下左右相邻格")
	p.cost = 1
	return p
