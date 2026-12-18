@tool
extends RefCounted

const ATTRIBUTES := ["力量", "感知", "敏捷", "智力", "意志", "体质"]
const SPECIALTIES := {
	"char.guard": ["endurance", "force"], "char.mage": ["symbol"],
	"char.rogue": ["lock"], "char.ranger": ["track", "observe"], "char.priest": ["comfort"]
}
const CAGE := [["开锁", 2, "lock", 10], ["破门", 0, "force", 12], ["破符", 3, "symbol", 12]]


static func preview(state: CampaignState, id: String, method: Array, dc: int, exploration := true) -> Dictionary:
	var m: Dictionary = state.member_states[id]
	var modifier := floori((int(m.attrs[method[1]]) - 10) / 2.0)
	var specialty := 2 if method[2] in SPECIALTIES[id] else 0
	var injury := -2 if exploration and m.injury == 1 else 0
	return {"actor":id, "action":method[2], "label":method[0], "attribute":ATTRIBUTES[method[1]],
		"dc":dc, "modifier":modifier, "specialty":specialty, "injury":injury,
		"bonus":modifier + specialty + injury}


static func outcome(die: int, bonus: int, dc: int) -> String:
	if die == 20: return "critical"
	if die == 1: return "fumble"
	return "success" if die + bonus >= dc else "failure"


static func roll(state: CampaignState, plan: Dictionary, stream := "explore.rescue_01") -> Dictionary:
	var draw := state.roll_range(stream, 1, 20, (state.campaign_id + stream).hash())
	if not draw.ok: return {}
	var result := plan.duplicate()
	result.die = draw.value
	result.total = result.die + result.bonus
	result.outcome = outcome(result.die, result.bonus, result.dc)
	result.success = result.outcome in ["critical", "success"]
	return result
