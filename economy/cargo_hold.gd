class_name CargoHold
extends SpaceObjectComponent
## Cargo space on a ship or station (economy slice 2, #30): one pool in cubic
## metres shared by every good, no separate ore or liquid storage (owner,
## 2026-12-19). Goods are counted in whole units, by content ID (b5:water);
## a unit takes its Good.volume_m3. Adding stops at capacity.
##
## Cargo belongs to whoever paid for it (#97): units are listed in lots by payer
## (CargoLot), and those in none are the object's owner's, at the normal price
## (settle). add and remove are for a station's stock and a ship's own supplies;
## what somebody buys, sells or finds goes through put and take.
##
## Server only: clients don't get its contents yet (no state sent; a trade
## screen will ask for them), and only the server changes them.

## Space for cargo, in cubic metres. 0: no hold. Below 0: infinite (testing; also
## an asteroid that never runs out).
@export var capacity_m3 := 0.0

## Where goods are looked up. Null: the game's (Content). Tests set their own.
var content: ContentRegistry
## Filled from a save (restore): its scenario's stock doesn't go in on top.
var restored := false

## Floating point slack when fitting units: ten 0.1 m3 units fill 1 m3.
const _EPSILON_M3 := 1.0e-6

## Good ID -> units held (never 0: an emptied good is erased).
var _units: Dictionary[StringName, int] = {}
## Good ID -> volume per unit, read once.
var _volumes: Dictionary[StringName, float] = {}
## Good ID -> the stock wanted (slice 3 prices by stock against it).
var _targets: Dictionary[StringName, int] = {}
## Units a save had of goods no mod has now (restore), kept for the next save:
## they take no room, since nothing knows their volume, and nobody sees them.
var _unknown: Dictionary[StringName, int] = {}
## Who its unlisted units belong to, for a hold on no object (StoredHold). Null: the
## object's owner (CargoPayers.owner_of).
var payer: CargoLot
## Good ID -> its lots: never more units than it holds, and never an empty one.
var _lots: Dictionary[StringName, Array] = {}
## Lots of goods no mod has now, as _unknown.
var _unknown_lots: Array[CargoLot] = []
## The goods the save it was filled from had a row for, even of 0 (was_saved).
var _saved: Array[StringName] = []


## Adds up to [param count] units of [param good_id], as many whole units as
## fit. Returns the number added.
func add(good_id: StringName, count: int) -> int:
	if not _may_change("add") or not _count_ok(count):
		return 0
	var added := mini(count, units_that_fit(good_id))
	if added > 0:
		_units[good_id] = _units.get(good_id, 0) + added
	return added


## Removes up to [param count] units of [param good_id], used up or a station's: its
## owner's first, then anyone's (owner, 2026-12-27). Returns the number removed.
func remove(good_id: StringName, count: int) -> int:
	if not _may_change("remove") or not _count_ok(count):
		return 0
	var removed := mini(count, units(good_id))
	if removed <= 0:
		return 0
	var listed := removed - mini(removed, _unlisted(good_id))
	if listed > 0:
		_take_from(good_id, listed, _in_order(good_id))
	_drop_units(good_id, removed)
	return removed


## Puts [param lot] in, as many of its units as fit, with their part of what it cost;
## the rest stays in [param lot]. Joins what the same payer and buyer has here, so
## each has one average price per good. Returns the units added.
func put(lot: CargoLot) -> int:
	if not _may_change("load"):
		return 0
	var fits := mini(lot.units, units_that_fit(lot.good_id)) if lot.units > 0 else 0
	if fits < 1:
		return 0
	_units[lot.good_id] = _units.get(lot.good_id, 0) + fits
	_list(lot.split(fits))
	return fits


## Takes up to [param count] units of [param good_id] out, as lots: only from those
## [param whose] says yes to (func(lot) -> bool; unset: all), its owner's first, but before
## them what [param first_buyer] bought for their faction. Settles the hold (settle).
func take(good_id: StringName, count: int, whose := Callable(), first_buyer := 0) -> Array[CargoLot]:
	var out: Array[CargoLot] = []
	if not _may_change("unload") or not _count_ok(count):
		return out
	settle()
	var from := _in_order(good_id, first_buyer)
	if whose.is_valid():
		from.assign(from.filter(whose))
	out = _take_from(good_id, count, from)
	for lot in out:
		_drop_units(good_id, lot.units)
	return out


## Lists the units in no lot as the owner's, at the normal price (Good.base_price), so
## that they stay theirs and have a cost once sold or moved.
func settle() -> void:
	for id in _units:
		var count := _unlisted(id)
		if count > 0:
			_list(_unlisted_lot(id, count))


## The lots of [param good_id] that [param whose] says yes to become [param to]'s, at what they
## cost. In place, so a hold over its capacity (a changed scene) loses nothing.
func give(good_id: StringName, whose: Callable, to: CargoLot) -> void:
	if not _may_change("give"):
		return
	var going: Array[CargoLot] = []
	going.assign((_lots.get(good_id, []) as Array).filter(whose))
	for lot in going:
		_lots[good_id].erase(lot)
	for lot in going:
		_list(to.with(good_id, lot.units, lot.paid))


## The units of [param good_id] in lots [param whose] says yes to (func(lot) -> bool), with
## the unlisted ones as the owner's.
func units_of(good_id: StringName, whose: Callable) -> int:
	var out := 0
	for lot: CargoLot in _lots.get(good_id, []):
		if whose.call(lot):
			out += lot.units
	var rest := _unlisted(good_id)
	return out + (rest if rest > 0 and whose.call(_owner()) else 0)


## Its lots, for a record or a save: copies, in one order, so an unchanged hold compares
## equal. Units in none are the owner's.
func lots() -> Array[CargoLot]:
	var out: Array[CargoLot] = []
	for id in _lots:
		for lot: CargoLot in _lots[id]:
			out.append(lot.copy())
	for lot in _unknown_lots:
		out.append(lot.copy())
	out.sort_custom(func(a: CargoLot, b: CargoLot) -> bool:
		return [String(a.good_id), a.payer, a.payer_id, a.buyer_id] < [String(b.good_id), b.payer, b.payer_id, b.buyer_id])
	return out


## What take would take [param good_id] from, in its order, without taking any or settling:
## copies of the lots [param whose] says yes to, the unlisted units among the owner's.
func lots_to_take(good_id: StringName, whose: Callable, first_buyer := 0) -> Array[CargoLot]:
	var here: Array[CargoLot] = []
	for lot: CargoLot in _lots.get(good_id, []):
		here.append(lot.copy())
	var rest := _unlisted(good_id)
	if rest > 0:
		_join(here, _unlisted_lot(good_id, rest))
	var out: Array[CargoLot] = []
	out.assign(_ordered(here, first_buyer).filter(whose))
	return out


func _unlisted(good_id: StringName) -> int:
	var out: int = _units.get(good_id, 0)
	for lot: CargoLot in _lots.get(good_id, []):
		out -= lot.units
	return out


func _owner() -> CargoLot:
	return payer if payer else CargoPayers.owner_of(object)


## [param count] units in no lot, as the owner's lot.
func _unlisted_lot(good_id: StringName, count: int) -> CargoLot:
	var good := (content if content else Content.registry).good(good_id)
	return _owner().with(good_id, count, count * (good.base_price if good else 0))


func _list(lot: CargoLot) -> void:
	_join(_lots.get_or_add(lot.good_id, []), lot)


## Adds [param lot] to the same payer and buyer's in [param here], or as a new one.
static func _join(here: Array, lot: CargoLot) -> void:
	for had: CargoLot in here:
		if had.paid_by(lot) and had.buyer_id == lot.buyer_id:
			had.units += lot.units
			had.paid += lot.paid
			return
	here.append(lot)


## [param good_id]'s lots in the order they go: [param first_buyer]'s, the owner's, then by payer.
func _in_order(good_id: StringName, first_buyer := 0) -> Array[CargoLot]:
	var out: Array[CargoLot] = []
	out.assign(_lots.get(good_id, []))
	return _ordered(out, first_buyer)


func _ordered(out: Array[CargoLot], first_buyer: int) -> Array[CargoLot]:
	if out.size() > 1:
		var mine := _owner()
		var key := func(lot: CargoLot) -> Array:
			return [0 if first_buyer != 0 and lot.buyer_id == first_buyer else 1, 0 if lot.paid_by(mine) else 1,
					lot.payer, lot.payer_id, lot.buyer_id]
		out.sort_custom(func(a: CargoLot, b: CargoLot) -> bool: return key.call(a) < key.call(b))
	return out


## Takes [param count] units out of [param from], lots of [param good_id] here; its units
## are the caller's to count down.
func _take_from(good_id: StringName, count: int, from: Array[CargoLot]) -> Array[CargoLot]:
	var out: Array[CargoLot] = []
	for lot in from:
		if count < 1:
			break
		var part := lot.split(count)
		count -= part.units
		out.append(part)
		if lot.units == 0:
			_lots[good_id].erase(lot)
	if _lots.get(good_id, [0]).is_empty():
		_lots.erase(good_id)
	return out


func _drop_units(good_id: StringName, count: int) -> void:
	_units[good_id] -= count
	if _units[good_id] == 0:
		_units.erase(good_id)


func units(good_id: StringName) -> int:
	return _units.get(good_id, 0)


## The goods it holds (any units), in ID order.
func goods() -> Array[StringName]:
	var out: Array[StringName] = _units.keys()
	out.sort_custom(func(a: StringName, b: StringName) -> bool: return String(a) < String(b))
	return out


func used_m3() -> float:
	var used := 0.0
	for id in _units:
		used += _units[id] * _volumes[id]
	return used


## Whether it is a real hold: not capacity 0.
func exists() -> bool:
	return capacity_m3 != 0.0


func is_infinite() -> bool:
	return capacity_m3 < 0.0


func free_m3() -> float:
	if is_infinite():
		return INF
	return maxf(capacity_m3 - used_m3(), 0.0)


## How many more whole units of [param good_id] fit; 0 (with an error) for an
## ID that is not a good.
func units_that_fit(good_id: StringName) -> int:
	var volume := _volume_of(good_id)
	if volume <= 0.0:
		return 0
	if is_infinite():
		return 0x7fffffff
	return maxi(floori((free_m3() + _EPSILON_M3) / volume), 0)


## The stock of [param good_id] wanted here, or 0 for none. A wish, not a
## limit: it may be more than fits.
func target(good_id: StringName) -> int:
	return _targets.get(good_id, 0)


## Every target set: good ID -> units.
func targets() -> Dictionary[StringName, int]:
	return _targets.duplicate()


## Sets the stock of [param good_id] wanted here; 0 clears it.
func set_target(good_id: StringName, count: int) -> void:
	if not _may_change("set a target in") or not _count_ok(count):
		return
	if count == 0:
		_targets.erase(good_id)
	else:
		_targets[good_id] = count


## What a save keeps of it (ObjectRecord.Cargo): good ID -> units. A good it
## wants and has none of is there with 0, so a save tells a sold-out hold from
## one it never knew. Targets themselves come from the scenario.
func contents() -> Dictionary[StringName, int]:
	var out := _units.duplicate()
	out.merge(_unknown)
	for id in _targets:
		if not out.has(id):
			out[id] = 0
	return out


## Holds what a save kept (contents), in place of anything it has: all of it,
## even if its capacity is smaller now. A good no mod has is only kept for the
## next save. [param saved_lots] (lots): whose they are; more than its units are left out.
## [param quiet]: no warning about missing goods (a look at a stored ship, many times a minute).
func restore(saved: Dictionary[StringName, int], saved_lots: Array[CargoLot] = [], quiet := false) -> void:
	if not _may_change("restore"):
		return
	restored = true
	_units.clear()
	_unknown.clear()
	_lots.clear()
	_unknown_lots.clear()
	_saved.assign(saved.keys())
	for id in saved:
		if saved[id] <= 0:
			continue
		var goods_known := content if content else Content.registry
		if goods_known.get_kind(id) == &"good" and _volume_of(id) > 0.0:
			_units[id] = saved[id]
		else:
			_unknown[id] = saved[id]
			if quiet:
				continue
			Log.log(["Good ", id, " is missing (mod removed?): ", saved[id], " units on ",
					object.name if object else name, " kept in the save"], Log.MessageType.WARNING)
	for lot in saved_lots:
		if _unknown.has(lot.good_id):
			_unknown_lots.append(lot.copy())
			continue
		var count := mini(lot.units, _unlisted(lot.good_id))
		if count > 0:
			_list(lot.copy().split(count))


## Whether the save it was filled from knew [param good_id]: it held some, or
## wanted some and had run out.
func was_saved(good_id: StringName) -> bool:
	return good_id in _saved


## Takes over all [param old] holds and wants: the same ship's hold on its new
## node in another zone (ZoneTransfer).
func carry_over(old: CargoHold) -> void:
	if not _may_change("fill"):
		return
	restored = old.restored
	_units = old._units.duplicate()
	_volumes = old._volumes.duplicate()
	_targets = old._targets.duplicate()
	_unknown = old._unknown.duplicate()
	_lots.clear()
	_unknown_lots.clear()
	for lot in old.lots():
		if _unknown.has(lot.good_id):
			_unknown_lots.append(lot)
		else:
			_list(lot)
	_saved = old._saved.duplicate()


## Cubic metres one unit of [param good_id] takes; 0 (with an error) for an ID
## that is not a good.
func unit_volume(good_id: StringName) -> float:
	return _volume_of(good_id)


func _volume_of(good_id: StringName) -> float:
	if _volumes.has(good_id):
		return _volumes[good_id]
	var good := (content if content else Content.registry).good(good_id)
	if good == null:
		return 0.0
	if good.volume_m3 < Good.MIN_VOLUME_M3:
		push_error("CargoHold %s: %s takes %s m3, below %s" % [name, good_id, good.volume_m3, Good.MIN_VOLUME_M3])
		return 0.0
	_volumes[good_id] = good.volume_m3
	return good.volume_m3


func _count_ok(count: int) -> bool:
	if count < 0:
		push_error("CargoHold %s: %d units, not below 0" % [name, count])
		return false
	return true


## Only the server changes cargo. A hold not in a tree yet (being built) may,
## and so may any machine with no peer (offline, or a client not connected
## yet): this catches client code calling it by mistake, it doesn't defend.
## The defence is that only server code calls it; a client's request comes as
## an any_peer RPC that the server checks.
func _may_change(what: String) -> bool:
	if is_inside_tree() and multiplayer.has_multiplayer_peer() and not multiplayer.is_server():
		push_error("CargoHold %s: a client tried to %s it" % [name, what])
		return false
	return true
