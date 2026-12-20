@tool
extends RefCounted


static func action(b) -> Dictionary:
	if b.needs_explanation(): return b.preview("lesson")
	if b.actor().enemy: return b.enemy_intent()
	var u: Dictionary = b.actor()
	if u.id == "char.rogue" and b.round_number == 1 and b.encounter.encounter_id == BattleService.OPENING.encounter_id:
		return b.preview("end")
	if not b.encounter.boss_id.is_empty() and not b.freed and b.ap >= 2:
		var cage: Dictionary = b.preview("cage",b.encounter.cage,[],"0")
		if cage.ok: return cage
	if u.id == "char.priest":
		for other in b.units.values():
			if not other.enemy and (other.dying or other.hp < other.max_hp-4):
				var heal: Dictionary = b.preview("skill",other.pos)
				if heal.ok: return heal
	for enemy in b.living(true):
		var skill: Dictionary = b.preview("skill",enemy.pos)
		if skill.ok: return skill
	for other in b.units.values():
		if other.dying:
			var aid: Dictionary = b.preview("aid",other.pos)
			if aid.ok: return aid
	if u.id == "char.mage" and u.mp >= 5 and not u.moved:
		if u.used: return b.preview("end")
		for pos in b.reachable():
			for enemy in b.living(true):
				if BattleGrid.distance(pos,enemy.pos) <= 6 and b.grid.visible(pos,enemy.pos): return b.preview("move",pos)
	if u.id == "char.rogue" and b.ap < 2 and b.approach().action == "move": return b.preview("end")
	return b.approach()


static func play(b, wait_only := false) -> String:
	b.start()
	for step in 700:
		if b.phase != "active": return b.phase
		var plan: Dictionary = b.preview("end") if wait_only and not b.actor().enemy and not b.needs_explanation() else action(b)
		if not plan.ok or not b.execute(plan,b.actor().enemy).ok: return "invalid"
	return "timeout"
