@tool
extends RefCounted

const Catalog = CharacterProgression.CATALOG


static func unavailable(s: CampaignState, id: String) -> String:
	if not s.member_states.has(id): return "成员未入会"
	var m: Dictionary = s.member_states[id]
	if m.injury == 2: return "重伤中，治疗或免费休息至康复"
	if m.hp <= 0: return "成员无法行动"
	if s.guild.dispatch.get("member") == id: return "该成员正在派遣中"
	return ""


static func recover(s: CampaignState) -> Array:
	var changes := []
	for id in s.member_states:
		var m: Dictionary = s.member_states[id]
		if m.injury != 2: continue
		m.nights = int(m.get("nights",0)) + 1
		if m.nights == 3:
			m.injury = 0
			m.erase("nights")
			m.hp = CharacterProgression.max_hp(id,m)
			changes.append(Catalog.heroes[id].label + "康复")
		else: changes.append("%s %d/3" % [Catalog.heroes[id].label,m.nights])
	return changes


static func refill(s: CampaignState) -> void:
	for id in s.member_states:
		var m: Dictionary = s.member_states[id]
		m.hp = CharacterProgression.max_hp(id,m)
		m.mp = CharacterProgression.max_mp(id,m.level)


static func service(s: CampaignState, action: String, id: String, node: int) -> String:
	if not s.member_states.has(id): return "成员未入会"
	if s.guild.dispatch.get("member") == id: return "派遣期间无法操作该成员"
	var m: Dictionary = s.member_states[id]
	var cost := 0
	var label: String = Catalog.heroes[id].label
	match action:
		"treat":
			if m.injury == 0: return "该成员没有伤病，无需治疗"
			var severe: bool = m.injury == 2
			cost = 60 if severe else 20
			m.injury = 0
			m.erase("nights")
			var cap := CharacterProgression.max_hp(id,m)
			m.hp = cap if severe else mini(cap,m.hp + ceili(cap*0.25))
			s.guild.detail = "%s 解除%s，生命恢复到 %d/%d" % [label,"重伤" if severe else "轻伤",m.hp,cap]
			if not severe and not s.completed_tutorial_ids.has("tutorial.clinic"):
				s.completed_tutorial_ids.append("tutorial.clinic")
		"upgrade":
			var p := CharacterProgression.preview(s,id)
			if p.is_empty(): return "经验不足或已达等级上限"
			if not CharacterProgression.confirm(s,p): return "成长预览失效"
			s.guild.detail = "%s 升至 %d 级，技能点 +1" % [label,p.after.level]
			s.guild.extra = "力 / 感 / 敏 / 智 / 意 / 体    " + str(p.after.attrs)
		"skill":
			if node not in range(1,6): return "请选择技能"
			var key := id + "." + str(node)
			var verb := "学习"
			if key not in m.learned:
				if not CharacterProgression.learn(m,id,node): return "请检查技能点、等级和前置技能"
			else:
				var slots: Array = m.equipped.duplicate()
				if key in slots:
					verb = "卸下"
					slots.erase(key)
				else:
					verb = "装配"
					slots.append(key)
				if not CharacterProgression.equip(m,slots): return "技能槽已满，请先卸下技能"
			s.guild.detail = "%s  %s%s" % [label,verb,Catalog.skills[key].label]
		"reset":
			var invested: int = m.learned.size()-1
			if invested <= 0: return "没有已投入的技能点"
			cost = m.level * 20
			m.points += invested
			m.learned = [id+".1"]
			m.equipped = m.equipped.filter(func(key): return key == id+".1")
			s.guild.detail = "%s · %d 级，卸下后续技能并返还 %d 点" % [label,m.level,invested]
		_: return "未知成员操作"
	if s.gold < cost: return "金币不足，需要 %d 金币" % cost
	s.gold -= cost
	return ""
