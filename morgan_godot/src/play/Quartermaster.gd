## Prepares the battles for Commander.gd: whom to hire, who carries what, which class a leader takes.
extends RefCounted

const Temper := preload("res://src/play/Temper.gd")

## An exchange has to be worth so many points of attack.
const WORTH_IT := 0.4
## What it costs that somebody else has to take an item afterwards.
const TROUBLE := 0.1
## How much more a shield is worth to the leader who had better wear it (Temper.shielded).
const COVER := 0.6
## The hands of a leader; what lies in his third slot does nothing.
const HANDS := 2
const POCKET := 2
## How much more men are worth to the leader who has to be promoted first (Temper.pupil).
const DOWRY := 2.5

const MOST_MEN := 8
## A promotion is nearly as good as the best one when its strongest man has less than so many points of attack and defence
## fewer: men who can beat nobody any more lose every mission after it.
const NEARLY := 10

var _eng: DogEngine
var _temper: Temper


func _init(engine: DogEngine, temper := Temper.new()) -> void:
	_eng = engine
	_temper = temper


## The next purchase as an action of AgentBridge.act(), {} when the squads are as good as the gold allows.
func recruit() -> Dictionary:
	var st := _eng.state
	var leaders: Array = st.recruiters.map(st.get_entity).filter(func(l: Dictionary) -> bool: return not l.is_empty())
	var order := _more_men(leaders)
	return order if not order.is_empty() else _better_men(leaders)


## The first of the purchases that bring the most for all of the gold.
func _more_men(leaders: Array) -> Dictionary:
	var offers: Array = leaders.map(_offer_of).filter(func(offer: Dictionary) -> bool: return not offer.is_empty())
	var gold := _purse()
	while true:
		var open := offers.filter(func(offer: Dictionary) -> bool: return offer["price"] <= gold and offer["men"] < MOST_MEN)
		if open.is_empty():
			break
		var best: Dictionary = open.reduce(func(a: Dictionary, b: Dictionary) -> Dictionary: return b if _value(b) > _value(a) else a)
		best["men"] += 1
		best["count"] += 1
		gold -= best["price"]
	for offer: Dictionary in offers:
		if offer["count"] > 0:
			return _purchase(offer["lead"], offer["type"], offer["count"])
	return {}


## The gold that may still be spent on this mission.
func _purse() -> int:
	var st := _eng.state
	if _temper.budget <= 0.0:
		return st.gold
	var spent := 0
	for lead: Dictionary in st.recruiters.map(st.get_entity):
		if not lead.is_empty() and not lead["unit_ids"].is_empty():
			spent += lead["unit_ids"].size() * _price(_eng.rules.squad_unit_type(lead))
	return clampi(int(_temper.budget) - spent, 0, st.gold)


## The men of a leader that are worth most for their price, with what he gives them; more of the same when he has some.
func _offer_of(lead: Dictionary) -> Dictionary:
	var men: int = lead["unit_ids"].size()
	var types: Array = [_eng.rules.squad_unit_type(lead)] if men > 0 else lead.get("recruit_types", [])
	var led := pow(_temper.quality, int(lead["a_plus"]) + int(lead["v_plus"]))
	var best := {}
	for type: Variant in types:
		var bargain := led * _worth(int(type)) / _price(int(type))
		if best.is_empty() or bargain > best["bargain"]:
			best = {"lead": lead, "type": int(type), "price": _price(int(type)), "bargain": bargain, "men": men, "count": 0}
	return best


## What the next man of an offer is worth for his price.
func _value(offer: Dictionary) -> float:
	return offer["bargain"] * pow(_temper.spread, offer["men"]) * (DOWRY if int(offer["lead"]["id"]) == int(_temper.pupil) else 1.0)


## Stronger men instead of those a leader has, for the gold that is left: first where the strongest can be hired.
func _better_men(leaders: Array) -> Dictionary:
	leaders.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return _best_man_of(a) > _best_man_of(b))
	for lead: Dictionary in leaders:
		var order := _exchange(lead)
		if not order.is_empty():
			return order
	return {}


func _best_man_of(lead: Dictionary) -> float:
	return lead.get("recruit_types", []).map(_worth).reduce(maxf, 0.0)


func _exchange(lead: Dictionary) -> Dictionary:
	var has: int = lead["unit_ids"].size()
	if has == 0:
		return {}
	var now := _eng.rules.squad_unit_type(lead)
	var best := {}
	var most := has * _worth(now) + 0.5
	for type: Variant in lead.get("recruit_types", []):
		var men := mini(MOST_MEN, (_purse() + has * _price(now)) / _price(int(type)))
		if int(type) != now and men * _worth(int(type)) > most:
			most = men * _worth(int(type))
			best = _purchase(lead, int(type), men)
	return best


static func _purchase(lead: Dictionary, type: int, count: int) -> Dictionary:
	return {"action": "recruit", "leader_id": int(lead["id"]), "unit_type_id": type, "count": count}


func _price(type: int) -> int:
	return maxi(1, int(_eng.data.get_recruit_unit(type)["gold_cost"]))


## Strength of one man: small differences in attack and defence decide the fights.
func _worth(type: int) -> float:
	var unit := _eng.data.get_recruit_unit(type)
	return 0.0 if unit.is_empty() else pow(_temper.quality, int(unit["ap"]) + int(unit["vp"])) * (0.8 + 0.04 * int(unit["bw"]))


## The next exchange with the bag, {} when everybody wears what is best. With an empty bag a leader lays down what somebody
## else takes with the next exchange. What nobody has a use for goes to a pocket: left in the bag it would be lost.
func equip() -> Dictionary:
	var bag := _eng.state.party_bag
	if bag.is_empty():
		return _to_lay_down()
	var best := {"gain": WORTH_IT}
	for i in bag.size():
		var taker := _taker(int(bag[i]))
		if taker["gain"] > best["gain"]:
			best = taker.merged({"bag_index": i})
	return _exchange_of(best if best.has("leader_id") else _to_a_pocket())


## What a leader has that another one has more use for, or that does him more harm than good.
func _to_lay_down() -> Dictionary:
	var best := {"gain": WORTH_IT}
	for id: int in _eng.state.recruiters:
		var lead := _eng.state.get_entity(id)
		for slot in [0, 1, POCKET]:
			var item := int(lead["equip_slots"][slot])
			var use := _use(item, lead) if slot < HANDS else 0.0
			var more := maxf(_taker(item, id if slot < HANDS else -1)["gain"] - TROUBLE, 0.0) - use
			if item > 0 and more > best["gain"]:
				best = {"gain": more, "leader_id": id, "slot": slot, "bag_index": 0}
	return _exchange_of(best)


func _to_a_pocket() -> Dictionary:
	for id: int in _eng.state.recruiters:
		if int(_eng.state.get_entity(id)["equip_slots"][POCKET]) == 0:
			return {"leader_id": id, "slot": POCKET, "bag_index": 0}
	return {}


## Who has the most use for an item, in which hand, and how much more than for what he wears there now; the weakest of
## several who have the same use for it.
func _taker(item: int, owner := -1) -> Dictionary:
	var best := {"gain": 0.0}
	for lead in _weakest_first():
		if int(lead["id"]) == owner:
			continue
		for slot in HANDS:
			var more := _use(item, lead) - _use(int(lead["equip_slots"][slot]), lead)
			if more > best["gain"]:
				best = {"gain": more, "leader_id": int(lead["id"]), "slot": slot}
	return best


static func _exchange_of(choice: Dictionary) -> Dictionary:
	if not choice.has("leader_id"):
		return {}
	return {"action": "equip", "leader_id": choice["leader_id"], "slot": choice["slot"], "bag_index": choice["bag_index"]}


## What an item is worth to somebody who wears it: attack and defence, and what else it does.
func _use(id: int, lead: Dictionary) -> float:
	if id <= 0:
		return 0.0
	var item := _eng.data.get_item(id)
	var attack := int(item.get("ap_bonus", 0))
	var defence := int(item.get("vp_bonus", 0))
	var cover := COVER if attack <= 0 and defence > 0 and int(lead["id"]) == int(_temper.shielded) else 0.0
	return attack + defence + cover + _gift(item, lead)


func _weakest_first() -> Array[Dictionary]:
	var leaders: Array[Dictionary] = []
	leaders.assign(_eng.state.recruiters.map(_eng.state.get_entity))
	leaders.sort_custom(func(one: Dictionary, other: Dictionary) -> bool: return _strength(one) < _strength(other))
	return leaders


static func _strength(lead: Dictionary) -> int:
	return int(lead["ap"]) + int(lead["vp"])


## What an item does for a leader beside attack and defence.
func _gift(item: Dictionary, lead: Dictionary) -> float:
	var special: Dictionary = item["special"] if item.get("special") is Dictionary else {}
	var out := 1.5 * int(special.get("command_radius_bonus", 0)) + 0.5 * int(special.get("bb_bonus", 0))
	if int(lead["max_mp"]) > 0:
		out += 0.6 * (int(special.get("mp_per_rank", 0)) * (int(lead["rank"]) & 3) + int(special.get("mp_delta", 0)))
		out += 2.0 * int(special.get("mv_bonus", 0)) + _temper.spring * int(lead["max_mp"]) * int(special.get("round_mp", 0))
	return out - 4.0 * absi(int(special.get("round_le", 0)))


## The branches of the promotion that are nearly as good as the best one.
func good_ways(leader_id: int) -> Array:
	var strongest := _classes_for(leader_id).map(func(c: Dictionary) -> int:
		return int(c["a_plus"]) + int(c["v_plus"]) + int(c.get("recruit_types", []).map(func(type: Dictionary) -> int:
			var man := _eng.data.get_recruit_unit(int(type["unit_id"]))
			return int(man.get("ap", 0)) + int(man.get("vp", 0))).reduce(maxi, 0)))
	return range(strongest.size()).filter(func(way: int) -> bool: return strongest[way] > strongest.max() - NEARLY)


func _classes_for(leader_id: int) -> Array:
	return _eng.rules.promotion_classes(_eng.state.get_entity(leader_id)).map(func(id: Variant) -> Dictionary: return _eng.data.get_promo_class(int(id)))


## The branch of the promotion: attack and defence, his own and what he gives his men, movement and magic.
func promote(leader_id: int) -> int:
	var worth: Array = _classes_for(leader_id).map(func(c: Dictionary) -> float:
		return int(c["ap"]) + 1.3 * int(c["vp"]) + 2.0 * int(c["a_plus"]) + 2.6 * int(c["v_plus"]) + 0.8 * int(c["bw"]) \
			+ int(c["bb"]) + 0.25 * int(c["max_mp"]) - (3.0 if bool(c.get("berserk", false)) else 0.0))
	return worth.find(worth.max())
