@tool
extends RefCounted

const DATA = preload("res://data/definitions/guild_catalog.tres")
const INGREDIENTS := ["item.root", "item.grain", "item.herb"]
const POTIONS := ["item.health", "item.mana"]
const MEALS := ["meal.stew", "meal.cake", "meal.hash"]
const STREAM := "economy.kitchen"


static func price(base: int, change := 0, discount := 0) -> int:
	return maxi(1, floori(base * (100 + clampi(change - discount,-90,100)) / 100.0 + 0.5))


static func unit_price(g: Dictionary, item: String) -> int:
	return price(DATA.products[item].price,g.prices.get(item,0))


static func add(s: CampaignState, id: String, amount: int) -> void:
	var total := int(s.inventory.get(id,0)) + amount
	if total == 0: s.inventory.erase(id)
	else: s.inventory[id] = total


static func buy(s: CampaignState, item: String, count: int) -> String:
	if item not in DATA.products or count <= 0: return "请选择有效商品与数量"
	var g := s.guild
	var unit := unit_price(g,item)
	if count > s.gold / float(unit): return "金币不足"
	if item in INGREDIENTS:
		if g.stock[item] < count: return "商店库存不足，下次补货日再来"
		g.stock[item] -= count
	s.gold -= unit * count
	add(s,item,count)
	g.detail = "%s ×%d，单价 %d，共 %d 金币" % [DATA.products[item].label,count,unit,unit*count]
	g.receipt = {"item":item,"base":DATA.products[item].price,"unit":unit,"quantity":count}
	return ""


static func ingredients_label(items: Array) -> String:
	var labels := []
	for item in items: labels.append(DATA.products[item].label)
	return " + ".join(labels)


static func recipe_key(items: Array) -> String:
	var sorted := items.duplicate()
	sorted.sort()
	return "+".join(sorted)


static func make(s: CampaignState, items: Array, cooking: bool, preview: bool) -> String:
	var g := s.guild
	if items.size() < 1 or items.size() > 2: return "请选一至两种食材"
	for item in items:
		if item not in INGREDIENTS or items.count(item) != 1: return "每种食材限选一份"
		if s.inventory.get(item,0) < 1: return DATA.products[item].label + "不足"
	var key := recipe_key(items)
	var product: String = g.recipes.get(key,"")
	if not cooking:
		if key != recipe_key(DATA.workshop.inputs) or g.workshop < DATA.workshop.level: return "工坊配方不可用"
		product = DATA.workshop.product
	elif g.kitchen < 1: return "厨房不可用"
	for item in items: add(s,item,-1)
	g.detail = ingredients_label(items) + "  →  "
	if product.is_empty():
		if preview:
			g.detail += "75% 成功，失败也消耗食材"
			return ""
		var roll := s.roll_range(STREAM,1,100,(s.campaign_id + STREAM).hash())
		if not roll.ok: return "试配随机状态无效"
		if roll.value > 75:
			g.detail += "试配失败，材料已消耗"
			return ""
		product = "meal.hash"
		g.recipes[key] = product
		g.detail += "解锁配方 · "
	add(s,product,1)
	g.detail += (DATA.meals[product].label if cooking else DATA.products[product].label) + " ×1"
	return ""


static func replenish(g: Dictionary, day: int) -> bool:
	if day < 8 or (day-8)%7 != 0: return false
	for item in INGREDIENTS: g.stock[item] = DATA.products[item].stock
	return true
