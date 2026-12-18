@tool
extends RefCounted

const Catalog := CharacterProgression.CATALOG
const GROUPS := [
	["short_blade","slinger","raider"], ["shaman","crossbow_elite","screech_bat"],
	["thornback","raider","crossbow_elite"], ["ruin_devourer","screech_bat","shaman"]]
const NAMES := ["林道伏兵", "萨满与弩手", "棘背兽群", "遗迹首领"]
const POS := [Vector2i(3,2), Vector2i(2,4), Vector2i(4,6), Vector2i(2,7)]
const FOES := [Vector2i(6,2),Vector2i(8,4),Vector2i(7,6)]
var state: CampaignState
var team: Array = ["char.guard","char.mage","char.ranger","char.priest"]
var group := 0


func _init(seed_id := "") -> void:
	state = CampaignState.create_new()
	if not seed_id.is_empty(): state.campaign_id = seed_id
	for id in Catalog.heroes: reset(id,true)


func reset(id: String, mastered: bool) -> void:
	var m := CharacterProgression.create(id)
	state.member_states[id] = m
	state.random_streams.erase("growth." + id)
	m.experience = 520
	if mastered:
		for i in 4:
			level_up(CharacterProgression.preview(state,id))
		m = state.member_states[id]
		for i in range(2,6): CharacterProgression.learn(m,id,i)
		CharacterProgression.equip(m,m.learned.slice(1))


func level_up(plan: Dictionary) -> bool:
	if not CharacterProgression.confirm(state,plan): return false
	var member: Dictionary = state.member_states[plan.id]
	member.mp = CharacterProgression.max_mp(plan.id,member.level)
	return true


func roster() -> Array:
	var rows := []
	for i in team.size():
		var id: String = team[i]
		rows.append({"id":id,"template":id,"pos":POS[i],"label":Catalog.heroes[id].label})
	for i in 3:
		var id: String = "enemy." + GROUPS[group][i]
		rows.append({"id":id,"template":id,"pos":FOES[i],"label":[["短刃","投石","掠夺"],["萨满","弩猎","尖啸蝠"],["棘背兽","掠夺","弩猎"],["吞噬者","尖啸蝠","萨满"]][group][i]})
	return rows


func config() -> Dictionary:
	var choices := {}
	for id in Catalog.heroes:
		var m: Dictionary = state.member_states[id]
		choices[id] = [m.level,m.learned.duplicate(),m.equipped.duplicate()]
	return {"team":team.duplicate(),"group":group,"choices":choices}


# Recreate only the legal, reproducible progress selected in the training room.
func restore(data: Dictionary) -> bool:
	if not data.get("team") is Array or data.team.size() < 1 or data.team.size() > 4: return false
	if not data.get("choices") is Dictionary or not _index(data.get("group"),0,3): return false
	for id in data.team:
		if not Catalog.heroes.has(id) or data.team.count(id) != 1: return false
	for id in Catalog.heroes:
		var row: Variant = data.choices.get(id)
		if not row is Array or row.size() != 3 or not _index(row[0],1,5): return false
		if not row[1] is Array or not row[2] is Array or row[1].is_empty() or row[1][0] != id + ".1": return false
		reset(id,false)
		for i in int(row[0])-1:
			if not level_up(CharacterProgression.preview(state,id)): return false
		var m: Dictionary = state.member_states[id]
		for key in row[1].slice(1):
			if not key is String or not key.begins_with(id + ".") or not Catalog.skills.has(key): return false
			if not CharacterProgression.learn(m,id,int(key.right(1))): return false
		if not CharacterProgression.equip(m,row[2]): return false
	group = int(data.group)
	team = data.team.duplicate()
	return true


static func _index(v: Variant, first: int, last: int) -> bool:
	return (v is float or v is int) and v >= first and v <= last and v == int(v)
