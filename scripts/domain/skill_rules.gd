@tool
extends RefCounted

# Skill keys also identify the source of a timed effect. Each hero is unique.
const SHIELDS := ["char.guard.2", "char.priest.2", "char.rogue.4", "meal.shield"]
const MARKS := ["char.ranger.2", "char.rogue.3", "char.priest.3"]
const CATALOG := CharacterProgression.CATALOG
const TIPS := {
	"char.guard.1":"重斩后，下个自身回合伤害降低 25%",
	"char.guard.2":"获得 8 点基础护盾，可供盾击使用",
	"char.guard.3":"命中后破甲，防御降低 2",
	"char.guard.4":"有铁壁时伤害 +4，扣血后消耗铁壁",
	"char.guard.5":"有碎甲时伤害 +4，命中使下次伤害 −2",
	"char.ranger.1":"本回合没移动时基础伤害 +3",
	"char.ranger.2":"标记猎物，自己下次攻击伤害 +4",
	"char.ranger.3":"命中后使移动力降低 2",
	"char.ranger.4":"沿直线贯穿至多三敌，友方阻挡射线",
	"char.ranger.5":"对牵制目标伤害 +3，削弱其下一击",
	"char.rogue.1":"从背向三格攻击时伤害 +4",
	"char.rogue.2":"移动 1–2 格，下次近战伤害 +4",
	"char.rogue.3":"标记目标，队伍下一击伤害 +4",
	"char.rogue.4":"攻击后可退 0–3 格并获得 7 点基础盾",
	"char.rogue.5":"领取拆招加伤时可退 0–2 格",
	"char.mage.1":"击杀时炸伤相邻单位，注意友军",
	"char.mage.2":"命中施加寒霜，移动力降低 2",
	"char.mage.3":"命中留下火种，可由烈焰引爆",
	"char.mage.4":"对寒霜目标伤害 +5，消耗寒霜",
	"char.mage.5":"十字范围含友军，对火种目标伤害 +5",
	"char.priest.1":"恢复 12 点基础生命，可救起倒地者",
	"char.priest.2":"为一名队友或自己提供 10 点基础盾",
	"char.priest.3":"下次攻击扣血时为攻击者恢复生命",
	"char.priest.4":"十字治疗 9，守护祝福额外 +3，不能救起",
	"char.priest.5":"有印记时伤害 +4，可指定治疗对象",
}


static func scaled(u: Dictionary, value: int) -> int:
	return roundi(value * (1.0 + 0.2 * (u.level - 1)))


static func apply_status(b, u: Dictionary, t: Dictionary, key: String, power := 1) -> void:
	if key in MARKS:
		for unit in b.units.values():
			unit.effects.erase(key)
	var expires: int = b.round_number + 1
	if key in SHIELDS and t.effects.has(key):
		power = maxi(power, t.effects[key].value)
	t.effects[key] = {"source":u.id, "until":expires, "value":power, "stamp":b.revision}


static func expire(b, source: Dictionary, remove_all := false) -> void:
	for unit in b.units.values():
		for key in unit.effects.keys():
			var status: Dictionary = unit.effects[key]
			if status.source == source.id and (remove_all or status.until <= b.round_number):
				unit.effects.erase(key)


static func shield(u: Dictionary) -> int:
	var amount := 0
	for key in SHIELDS:
		if u.effects.has(key): amount += int(u.effects[key].value)
	return amount


static func absorb(b, t: Dictionary, hit: int) -> int:
	var layers := SHIELDS.filter(func(k): return t.effects.has(k))
	layers.sort_custom(func(a, c):
		var x: Dictionary = t.effects[a]
		var y: Dictionary = t.effects[c]
		var ax: int = x.until * 100 + b.order.find(x.source) * 2 - int(a == "char.rogue.4")
		var ay: int = y.until * 100 + b.order.find(y.source) * 2 - int(c == "char.rogue.4")
		if ax != ay: return ax < ay
		return x.stamp < y.stamp if x.stamp != y.stamp else a < c)
	for key in layers:
		var amount := mini(hit, t.effects[key].value)
		t.effects[key].value -= amount
		hit -= amount
		if t.effects[key].value == 0: t.effects.erase(key)
	return hit


static func is_attack_skill(key: String) -> bool:
	return CATALOG.skills.has(key) and (CATALOG.skills[key].base > 0 or key in MARKS)


static func ap_cost(key: String, surcharge := 0) -> int:
	if not CATALOG.skills.has(key): return 0
	return (2 if is_attack_skill(key) else CATALOG.skills[key].ap) + surcharge


static func skill_error(b, u: Dictionary, key: String) -> String:
	if not CATALOG.skills.has(key) or not u.learned.has(key) or not u.equipped.has(key):
		return "未装配此技能"
	var s: Dictionary = CATALOG.skills[key]
	if key in u.spent: return "本场已经施放过此技能"
	if key in u.casts: return "本回合已施放过此技能"
	var attack_skill := is_attack_skill(key)
	if attack_skill and u.attacked: return "本回合已攻击"
	if b.ap < ap_cost(key,int(u.effects.has("screech"))): return "行动点不足"
	if u.mp < s.mp: return "魔力不足"
	return ""


static func strike(b, u: Dictionary, t: Dictionary, key: String, base: int) -> Dictionary:
	var consume := []
	var bonus := 0
	var mark := 0
	if not u.enemy and t.enemy:
		for rule in [["char.rogue.3",true,4], ["char.ranger.2",u.id == "char.ranger",4],
				["char.guard.3",key == "char.guard.5",4], ["char.mage.2",key == "char.mage.4",5],
				["char.mage.3",key == "char.mage.5",5], ["char.priest.3",true,4 if key == "char.priest.5" else 0]]:
			if rule[1] and t.effects.has(rule[0]):
				bonus += int(rule[2])
				consume.append(rule[0])
		if t.effects.has("char.priest.3"): mark = t.effects["char.priest.3"].value
		if key == "char.ranger.5" and t.effects.has("char.ranger.3"): bonus += 3
		if u.effects.has("char.guard.2") and key == "char.guard.4": bonus += 4
		if u.effects.has("char.rogue.2") and u.id == "char.rogue": bonus += 4
	var stats: Dictionary = b.attack_stats(u, t, base + bonus)
	stats.merge({"id":t.id, "bonus":bonus, "consume":consume, "mark":mark,
		"loss":mini(t.hp,maxi(0, stats.damage - shield(t))), "hp":t.hp, "shield":shield(t)})
	return stats


static func invalid(reason: String) -> Dictionary:
	return {"ok":false, "message":reason}


static func rescue(b, p: Dictionary, ally: Dictionary, amount: int) -> void:
	var u: Dictionary = b.actor()
	p.revive = ally.dying > 0
	p.heals = {}
	if p.revive and u.template == "char.priest" and not b.first_rescue_used:
		p.instinct = true
		amount += 2
		p.heals[u.id] = mini(2, u.max_hp - u.hp)
	p.heal = mini(ally.max_hp - ally.hp, amount)
	p.heals[ally.id] = p.heal


static func prepare(b, p: Dictionary, key: String) -> Dictionary:
	var u: Dictionary = b.actor()
	var error := skill_error(b, u, key)
	if not error.is_empty(): return invalid(error)
	var s: Dictionary = CATALOG.skills[key]
	var cell: Vector2i = p.cell
	var d: Vector2i = cell - u.pos
	var cells: Dictionary = b.occupied()
	var t: Dictionary = b.units.get(cells.get(cell,""), {})
	var distance := BattleGrid.distance(u.pos,cell)
	var attack_skill := is_attack_skill(key)
	p.merge({"skill":key,"label":s.label,"mp":s.mp,
		"cost":ap_cost(key,int(u.effects.has("screech"))),
		"attack":attack_skill,"area":[cell],"hits":[],"heals":{}},true)
	if key == "char.rogue.2":
		if u.moved: return invalid("本回合已移动")
		p.route = b.grid.via(u.pos, [cell], cells, 2)
		return p if not p.route.is_empty() else invalid("请选择两步内可达的空格")
	if not b.grid.visible(u.pos, cell): return invalid("目标在墙后或越界")
	var base: int = s.base
	if key == "char.rogue.1" and not t.is_empty():
		var side: int = -t.facing
		if -d == Vector2i(side,-side): distance = 1
		p.backstab = (d.y - d.x) * side > 0
		if p.backstab: base += s.bonus
	if distance > s.reach: return invalid("超出技能射程")
	if key == "char.ranger.1" and not u.moved: base += s.bonus
	if key == "char.ranger.4":
		if (d.x == 0) == (d.y == 0): return invalid("请选择同一行或列的方向")
		p.area.clear()
		for step in range(1, s.reach + 1):
			var pos: Vector2i = u.pos + d.sign() * step
			if not b.grid.open(pos): break
			p.area.append(pos)
			if not cells.has(pos): continue
			var unit: Dictionary = b.units[cells[pos]]
			if not unit.enemy: return invalid("射线上有队友，无法贯穿")
			if p.hits.size() < 3: p.hits.append(strike(b,u,unit,key,base))
		if p.hits.is_empty(): return invalid("射线上没有敌人")
	elif key in ["char.mage.5","char.priest.4"]:
		var hostile := false
		for offset in BattleGrid.DIRECTIONS:
			if b.grid.open(cell + offset): p.area.append(cell + offset)
		for pos in p.area:
			if not cells.has(pos): continue
			var unit: Dictionary = b.units[cells[pos]]
			if unit.hp <= 0: continue
			if key == "char.mage.5":
				hostile = hostile or unit.enemy
				p.hits.append(strike(b,u,unit,key,base))
			elif not unit.enemy and unit.hp < unit.max_hp:
				var blessing: Dictionary = unit.effects.get("char.priest.2", {})
				var extra := 3 if blessing.get("source") == u.id else 0
				p.heals[unit.id] = mini(unit.max_hp-unit.hp,scaled(u,s.bonus + extra))
		if not hostile and p.heals.is_empty(): return invalid("范围内没有有效目标")
	elif key in ["char.guard.2","char.priest.1","char.priest.2"]:
		if t.is_empty() or t.enemy: return invalid("请选择队友或自己")
		p.target = t.id
		if key == "char.priest.1":
			if t.hp >= t.max_hp: return invalid("生命已满")
			rescue(b,p,t,scaled(u,s.bonus))
		else:
			if t.hp <= 0: return invalid("倒地者不能获得护盾")
			var current: int = t.effects.get(key,{}).get("value",0)
			p.shield = maxi(current,scaled(u,s.bonus))
			p.shield_gain = p.shield - current
	else:
		if t.is_empty() or not t.enemy or t.hp <= 0: return invalid("请选择存活的敌人")
		p.target = t.id
		if key in MARKS: return p
		var hit := strike(b,u,t,key,base)
		p.hits.append(hit)
		p.damage = hit.damage
		p.chance = hit.chance
		if key == "char.mage.1" and hit.loss == t.hp and not b.is_boss(t):
			p.splash = {}
			for other in b.units.values():
				if other.hp > 0 and BattleGrid.distance(cell, other.pos) == 1 and b.grid.visible(cell, other.pos):
					p.splash[other.id] = mini(other.hp,maxi(0,b.damage(u,other,3)-shield(other)))
		if key in ["char.rogue.4","char.rogue.5"]:
			p.exit_limit = 3 if key == "char.rogue.4" else 2
			p.exit_path = []
			if not p.via.is_empty() and p.via.back() != u.pos:
				if hit.loss == t.hp: cells.erase(cell)
				p.exit_path = b.grid.via(u.pos,p.via,cells,p.exit_limit)
				if p.exit_path.is_empty(): return invalid("退出格不可达")
				if u.moved: return invalid("本回合已移动")
				p.kill_required = p.exit_path.has(cell)
		if key == "char.priest.5" and hit.mark:
			var pos: Vector2i = u.pos if p.via.is_empty() else p.via.back()
			var recipient: Dictionary = b.units.get(cells.get(pos,""),{})
			if recipient.is_empty() or recipient.enemy or recipient.hp <= 0 or BattleGrid.distance(u.pos,pos)>4 or not b.grid.visible(u.pos,pos):
				return invalid("请选择射程 4 内可见的存活队友")
			p.recipient = recipient.id
	return p


static func resolve(b, p: Dictionary) -> String:
	var u: Dictionary = b.actor()
	var key: String = p.get("skill", "")
	var text: String = u.label + " " + p.get("label", "→")
	if not key.is_empty():
		u.mp -= p.mp
		u.used = true
		u.casts.append(key)
		u.effects.erase("screech")
		if CATALOG.skills[key].once: u.spent.append(key)
	if p.action == "pin" or p.action == "special":
		u.used = true
		u.mp -= p.get("mp",0)
	if p.has("route"): b.walk(u,p.route)
	if key in MARKS:
		apply_status(b,u,b.units[p.target],key,scaled(u,5) if key == "char.priest.3" else 4)
		text += " " + b.units[p.target].label
	if p.has("shield"):
		apply_status(b,u,b.units[p.target],key,p.shield)
		text += " %s 盾+%d" % [b.units[p.target].label,p.shield_gain]
	if key == "char.rogue.2": apply_status(b,u,u,key,4)
	if p.get("instinct",false): b.first_rescue_used = true
	for id in p.get("heals",{}):
		var ally: Dictionary = b.units[id]
		if ally.dying:
			ally.dying = 0
			ally.down_round = 0
			ally.weak = 2
		ally.hp += p.heals[id]
		text += " %s+%d" % [ally.label,p.heals[id]]
	var any_hit := false
	var gained := false
	var hits: Array = p.get("hits",[])
	for hit in hits:
		var roll: Dictionary = b.campaign.roll_range(b.STREAM,1,100,b.campaign.campaign_id.hash())
		hit.roll = roll.value
		hit.hit = hit.roll <= hit.chance
		any_hit = any_hit or hit.hit
	for hit in hits:
		var t: Dictionary = b.units[hit.id]
		var loss := 0
		if hit.hit:
			loss = mini(t.hp,absorb(b,t,hit.damage))
			b._hurt(t,loss)
		text += " %s%s" % [t.label,"−%d" % loss if hit.hit else "未命中"]
		if hits.size() == 1:
			p.roll = hit.roll
			p.hit = hit.hit
			p.loss = loss
			text += " (%d/%d)" % [hit.roll,hit.chance]
	if any_hit: u.effects.erase("weaken")
	if key == "char.guard.1": u.fatigue = 2
	if b.living(false).is_empty() or b.boss_dead(): return text
	for hit in hits:
		if not hit.hit: continue
		var t: Dictionary = b.units[hit.id]
		if t.hp > 0:
			if p.action == "pin": t.slow = true
			if key in ["char.guard.3", "char.mage.2", "char.mage.3", "char.ranger.3"]:
				apply_status(b,u,t,key,2)
			if key == "char.guard.5" or (key == "char.ranger.5" and t.effects.has("char.ranger.3")):
				apply_status(b,u,t,"weaken",2)
		if hit.loss > 0 and t.enemy:
			for effect in hit.consume: t.effects.erase(effect)
			if key == "char.guard.4": u.effects.erase("char.guard.2")
			u.effects.erase("char.rogue.2")
			gained = "char.rogue.3" in hit.consume
			if hit.mark:
				var recipient: Dictionary = b.units[p.get("recipient",u.id)]
				if recipient.hp > 0:
					var amount := mini(recipient.max_hp-recipient.hp,hit.mark)
					recipient.hp += amount
					text += " %s+%d" % [recipient.label,amount]
	if any_hit and p.has("splash"):
		for id in p.splash:
			var victim: Dictionary = b.units[id]
			b._hurt(victim,absorb(b,victim,b.damage(u,victim,3)))
			text += " %s−%d" % [victim.label,p.splash[id]]
	if p.has("exit_path") and u.hp > 0:
		var possible: bool = key == "char.rogue.4" or gained
		for pos in p.exit_path:
			if b.occupied().has(pos): possible = false
		if possible: b.walk(u,p.exit_path)
		elif not p.exit_path.is_empty(): text += " 未退出"
		if key == "char.rogue.4": apply_status(b,u,u,key,scaled(u,7))
	return text
