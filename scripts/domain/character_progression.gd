@tool
extends RefCounted
class_name CharacterProgression

const CATALOG := preload("res://data/definitions/combat_catalog.tres")
const XP := [100, 120, 140, 160]


static func create(id: String) -> Dictionary:
	var hero: Dictionary = CATALOG.heroes[id]
	var skill := id + ".1"
	return {"level": 1, "experience": 50 if id in ["char.ranger", "char.priest"] else 0,
		"attrs": hero.attrs.duplicate(), "points": 0, "learned": [skill], "equipped": [skill],
		"hp": hero.base_hp + hero.attrs[5], "mp": max_mp(id, 1), "injury": 0}


static func max_mp(id: String, level: int) -> int:
	match id:
		"char.mage": return 30 + 6 * (level - 1)
		"char.priest": return 36 + 7 * (level - 1)
	return 0


static func max_hp(id: String, member: Dictionary) -> int:
	var base: int = CATALOG.heroes[id].base_hp + int(member.attrs[5])
	return maxi(1, floori(base * int(member.level) * [1.0, 0.8, 0.5][int(member.injury)]))


static func panel(entry: Dictionary, state: CampaignState) -> Dictionary:
	var u := entry.duplicate(true)
	var id: String = entry.template
	u.enemy = CATALOG.enemies.has(id)
	var data: Dictionary = CATALOG.enemies[id] if u.enemy else CATALOG.heroes[id]
	var member := data
	if not u.enemy:
		member = state.member_states[id] if state.member_states.has(id) else create(id)
	u.level = int(member.level)
	u.role = data.get("role", "哥布林")
	u.primary = int(member.attrs[data.primary_index])
	u.base_primary = data.attrs[data.primary_index]
	u.agility = int(member.attrs[2])
	u.max_hp = data.max_hp if u.enemy else max_hp(id, member)
	u.hp = int(member.get("hp", u.max_hp))
	u.mp = int(member.mp)
	u.max_mp = data.mp if u.enemy else max_mp(id, u.level)
	u.stride = data.stride
	u.reach = data.reach
	u.defense = data.defense
	u.max_ap = data.get("ap", 3)
	u.equipped = member.get("equipped", []).duplicate()
	u.learned = member.get("learned", []).duplicate()
	return u


static func growth(probability: int, roll: int) -> int:
	var p := maxi(10, probability)
	return floori(p / 100.0) + int(roll <= p % 100)


static func preview(state: CampaignState, id: String) -> Dictionary:
	if not CATALOG.heroes.has(id) or not state.member_states.has(id):
		return {}
	var member: Dictionary = state.member_states[id]
	var level := int(member.level)
	if level >= 5 or member.experience < XP[level - 1]:
		return {}
	var trial := CampaignState.from_dictionary(state.to_dictionary())
	var next: Dictionary = trial.member_states[id]
	var stream := "growth." + id
	var rates := []
	for i in 6:
		var p := maxi(10, 80 + CATALOG.heroes[id].modifiers[i])
		rates.append(p)
		var roll := trial.roll_range(stream, 1, 100, (state.campaign_id + id).hash())
		if not roll.ok:
			return {}
		next.attrs[i] += growth(p, roll.value)
	next.level += 1
	next.experience -= XP[level - 1]
	next.points += 1
	next.hp = max_hp(id, next)
	return {"id": id, "before": member.duplicate(true), "after": next, "rates": rates,
		"stream": stream, "random": trial.random_streams[stream], "instance": state.get_instance_id()}


static func confirm(state: CampaignState, plan: Dictionary) -> bool:
	if plan.is_empty() or not plan.get("id") is String:
		return false
	var current := preview(state, plan.id)
	if not current.recursive_equal(plan, 12):
		return false
	state.member_states[current.id] = current.after
	state.random_streams[current.stream] = current.random
	return true


static func learn(member: Dictionary, id: String, node: int) -> bool:
	var key := id + "." + str(node)
	if not CATALOG.skills.has(key) or member.points < 1 or member.learned.has(key):
		return false
	var skill: Dictionary = CATALOG.skills[key]
	if member.level < skill.level or not member.learned.has(id + "." + str(skill.requires)):
		return false
	member.points -= 1
	member.learned.append(key)
	return true


static func equip(member: Dictionary, skills: Array) -> bool:
	if skills.size() > 4:
		return false
	for skill in skills:
		if skills.count(skill) != 1 or not member.learned.has(skill):
			return false
	member.equipped = skills.duplicate()
	return true
