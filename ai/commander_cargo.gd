class_name CommanderCargo
extends RefCounted
## Server: a station commander choosing its cargo runs (NPC freighters, slice 2,
## #63), without nodes of its own (CargoDesk calls this).
##
## Of every good it could sell to, or fetch from, another station, in its system
## or one its shuttles can reach by the gates (slice 3),
## it takes the run that earns most an hour (owner, 2026-12-23: best profit, as
## in X4). Profit is the difference between the two stations' prices, home's own
## included: its goods cost it no money, but selling them for less than they are
## worth at home is a loss. A trip's time: NpcTravel.seconds_between.
##
## - Out at once: the cargo ships its station keeps (Ship.keep_in_stock), no
##   more. Counted from the orders, so it holds after a save.
## - Goods on the way: what its side's shuttles will still take and bring counts
##   as gone and arrived, so two of them don't fill one shortage.
## - Money: the whole operating fund (owner: no reserve), except between systems.
## - Between systems, the route new traders fly, it leaves room for players (owner,
##   2026-12-24, #73): leave_room.
## - Other markets: MarketMemory. What it thought may be wrong or out of date
##   by the time the shuttle arrives, so the run carries price limits.
## - Nothing worth MIN_PROFIT: nobody flies.

## The least a run must be worth, in credits (a placeholder).
const MIN_PROFIT := 500
## The longest a run may take, out and back (s). A Testbox run takes under half an
## hour; a Sandbox moon would take weeks, until slice 4's autopilot.
const MAX_TRIP := 7200.0
## A run's time besides the cruise (s): launching, lining up and docking, twice.
## Measured in the Testbox.
const DOCKING_TIME := 480.0
## Between systems, what a run leaves in the fund of the station that pays.
const KEPT_CREDITS := 20_000
## And the share of its target it fills a buyer to. Under the half it leaves a seller:
## at a half each, both prices meet in the middle and a player's load earns nothing.
const FILL_SHARE := 0.25


## Sends one of [param station]'s pilots on the best run there is, ordered by
## [param issuer_id]. Null when it has nobody or nothing to send, or nothing pays.
static func send_one(galaxy: Galaxy, issuer_id: int, station: Ship) -> Objective:
	if galaxy == null or station == null or not station.is_station or station.faction == null \
			or RespawnRules.unlimited_for(station) or runs_of(galaxy, station).size() >= fleet_limit(station):
		return null
	var pilot := CargoRun.free_pilot(galaxy, station)
	if pilot == null:
		return null
	var best := best_run(galaxy, station, pilot)
	if best.is_empty():
		return null
	var run := CargoRun.assign(galaxy, issuer_id, station, pilot, best.from, best.to, best.good, best.units, best.limits)
	if run:
		Log.log([station.name, " sends ", pilot.name, ": ", run.description, ", worth ", best.profit, " credits"],
				Log.MessageType.INFO)
	return run


## How many cargo ships [param station] may have out at once: those it keeps.
static func fleet_limit(station: Ship) -> int:
	var out := 0
	for id: StringName in station.keep_in_stock:
		if float(Content.registry.scene_property(id, &"capacity_m3", 0.0, ^"CargoHold")) >= StoredHold.MIN_LISTED_M3:
			out += station.keep_in_stock[id]
	return out


## The runs of [param station]'s own ships, from any issuer; not those of a company based there.
static func runs_of(galaxy: Galaxy, station: Ship) -> Array[Objective]:
	return galaxy.state.objectives.all().filter(func(o: Objective) -> bool:
			return o.type == Objective.Type.CARGO_RUN and o.params.anchor_ship_id == station.ship_id \
					and not CargoRun.is_companys(o))


## How long a run between them takes, out and back (s); INF when a shuttle can't
## get there and back.
static func trip_seconds(from: Ship, to: Ship) -> float:
	var galaxy := Galaxy.find_for(from)
	return DOCKING_TIME + NpcTravel.seconds_between(galaxy, from, to) + NpcTravel.seconds_between(galaxy, to, from)


## The run of [param station]'s that earns most an hour for [param pilot]:
## {"from", "to", "good", "units", "profit", "limits"}, or empty.
static func best_run(galaxy: Galaxy, station: Ship, pilot: Character) -> Dictionary:
	if System.find_for(station) == null or station.get_component(Market) == null:
		return {}
	var partners: Array[Ship] = []
	for system in galaxy.zones.systems():
		for ship in system.get_ships():
			if ship != station and ship.is_station and not ship.is_queued_for_deletion() \
					and ship.get_component(Market) != null and not Hostility.attacks(ship.faction, station.faction, ship) \
					and trip_seconds(station, ship) <= MAX_TRIP:
				partners.append(ship)
	if partners.is_empty():
		return {}
	var due := _on_the_way(galaxy, station.faction)
	var mine := _view(station.faction, station, due)
	var mine_apart := leave_room(mine)
	var room := {}  # Good ID -> units the best free shuttle takes.
	for good: StringName in mine.goods:
		room[good] = CargoRun.room_for(galaxy, station, pilot, good)
	var best := {}
	var best_rate := 0.0
	for other in partners:
		var theirs := _view(station.faction, other, due)
		var ours := mine
		if System.find_for(other) != System.find_for(station):
			theirs = leave_room(theirs)
			ours = mine_apart
		var hours := trip_seconds(station, other) / 3600.0
		for good: StringName in mine.goods:
			if room[good] < 1 or not theirs.goods.has(good):
				continue
			for selling: bool in [true, false]:
				var plan := _plan(ours if selling else theirs, theirs if selling else ours, good, room[good],
						theirs.fund if selling else ours.fund, selling)
				if plan.profit >= MIN_PROFIT and plan.profit / hours > best_rate:
					best_rate = plan.profit / hours
					best = {"from": station if selling else other, "to": other if selling else station,
							"good": good, "units": plan.units, "profit": plan.profit, "limits": plan.limits}
	return best


## The most units worth carrying of [param good] between two views (_view), at
## most [param most], and what that earns: {"units", "profit", "limits", "cost"}. The
## first unit earns most: each one costs more at `from` and fetches less at `to`.
## So the last that still pays is found by halving, not by counting to 1000.
## [param budget]: what the side that pays has, INF when unknown. [param purse]: what a trader
## who pays for the goods too has (CompanyTrade).
static func _plan(from: Dictionary, to: Dictionary, good_id: StringName, most: int, budget: float,
		selling: bool, purse := INF) -> Dictionary:
	var good := Content.registry.good(good_id)
	var a: Dictionary = from.goods[good_id]
	var b: Dictionary = to.goods[good_id]
	var cost := func(k: int) -> int: return good.price_at(a.stock - k + 1, a.target)  # Of the k-th unit.
	var worth := func(k: int) -> int: return good.price_at(b.stock + k, b.target)
	var total_cost := func(n: int) -> float: return _sum(cost, n, a.stock - a.target + 1)
	var total_worth := func(n: int) -> float: return _sum(worth, n, b.target - b.stock)
	var paid: Callable = total_worth if selling else total_cost
	var lo := 0
	var hi := mini(most, mini(a.sells, b.buys))
	while lo < hi:
		var mid := (lo + hi + 1) / 2
		if worth.call(mid) > cost.call(mid) and paid.call(mid) <= budget \
				and total_cost.call(mid) <= purse:
			lo = mid
		else:
			hi = mid - 1
	if lo == 0:
		return {"units": 0, "profit": 0, "limits": {}, "cost": 0}
	# Never for less than it is worth at home, nor for more.
	var limits := {"sell_floor": cost.call(lo)} if selling else {"buy_limit": worth.call(lo)}
	limits["due"] = roundi(paid.call(lo))
	if purse != INF:
		limits["buy_limit"] = worth.call(lo)
	return {"units": lo, "profit": roundi(total_worth.call(lo) - total_cost.call(lo)), "limits": limits,
			"cost": roundi(total_cost.call(lo))}


## The sum of [param price] (of the k-th unit) over units 1 to [param n]. Prices
## follow stock in a straight line and stop falling at the target, so it is two
## lines meeting at unit [param bend], each worth its ends' mean.
static func _sum(price: Callable, n: int, bend: int) -> float:
	bend = clampi(bend, 0, n)
	var out := 0.0
	if bend > 0:
		out += bend * (price.call(1) + price.call(bend)) / 2.0
	if bend < n:
		out += (n - bend) * (price.call(bend + 1) + price.call(n)) / 2.0
	return out


## What [param side] takes [param station]'s market to be once the shuttles on
## the way ([param due]) have been: {"fund": credits, INF when it can't know,
## "goods": {good ID: {"stock", "target", "buys", "sells"}}}.
static func _view(side: Faction, station: Ship, due: Dictionary) -> Dictionary:
	var fund := INF
	if MarketMemory.is_live(side, station):
		fund = (station.get_component(Market) as Market).fund().balance - due.money.get(station.ship_id, 0)
	var goods := {}
	var offers := MarketMemory.of(side, station)
	for id: StringName in offers:
		var offer: Array = offers[id]
		var key := [station.ship_id, id]
		var leaving: int = due.leaving.get(key, 0)
		var coming: int = due.coming.get(key, 0)
		goods[id] = {"stock": offer[1] - leaving + coming, "target": offer[3], "buys": offer[2] - coming,
				"sells": offer[4] - leaving}
	return {"fund": fund, "goods": goods}


## [param view] (_view) as a run between systems may use it: a seller is left half of
## its target, a buyer filled to FILL_SHARE of its own, and KEPT_CREDITS stay in the fund.
## A shuttle carries far more than a new trader can pay for, so without this
## it takes the whole difference in price before they are back.
static func leave_room(view: Dictionary) -> Dictionary:
	var goods := {}
	for id: StringName in view.goods:
		var g: Dictionary = view.goods[id].duplicate()
		g.sells = clampi(g.stock - g.target / 2, 0, maxi(g.sells, 0))
		g.buys = clampi(int(g.target * FILL_SHARE) - g.stock, 0, maxi(g.buys, 0))
		goods[id] = g
	return {"fund": view.fund - KEPT_CREDITS, "goods": goods}


## What the runs of [param side]'s shuttles will still move: "leaving" and
## "coming", units by [station ID, good ID], and "money", by the ID of the station
## that pays, as planned.
static func _on_the_way(galaxy: Galaxy, side: Faction) -> Dictionary:
	var out := {"leaving": {}, "coming": {}, "money": {}}
	for o in galaxy.state.objectives.all():
		if o.type != Objective.Type.CARGO_RUN or int(o.params.step) == CargoRun.Step.HOME:
			continue
		var owner := galaxy.factions.get_by_id(o.faction_id)
		if owner == null or owner.top_faction != side.top_faction:
			continue
		var p := o.params
		var good := StringName(p.good)
		var units := int(p.units)
		var home := int(p.anchor_ship_id)
		if int(p.step) == CargoRun.Step.BUY:
			_add(out.leaving, [int(p.from_id), good], units)
			if int(p.from_id) != home and not CargoRun.is_companys(o):
				_add(out.money, home, int(p.get("due", 0)))
		_add(out.coming, [int(p.to_id), good], units)
		if int(p.to_id) != home or CargoRun.is_companys(o):
			_add(out.money, int(p.to_id), int(p.get("due", 0)))
	return out


static func _add(to: Dictionary, key: Variant, count: int) -> void:
	to[key] = to.get(key, 0) + count
