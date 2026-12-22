class_name CargoHold
extends SpaceObjectComponent
## Cargo space on a ship or station (economy slice 2, #30): one pool in cubic
## metres shared by every good, no separate ore or liquid storage (owner,
## 2026-12-19). Goods are counted in whole units, by content ID (b5:water);
## a unit takes its Good.volume_m3. Adding stops at capacity.
##
## The cargo belongs to the object's owner; the hold has no owner of its own.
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


## Removes up to [param count] units of [param good_id]. Returns the number
## removed.
func remove(good_id: StringName, count: int) -> int:
	if not _may_change("remove") or not _count_ok(count):
		return 0
	var removed := mini(count, units(good_id))
	if removed <= 0:
		return 0
	_units[good_id] -= removed
	if _units[good_id] == 0:
		_units.erase(good_id)
	return removed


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
## next save.
func restore(saved: Dictionary[StringName, int]) -> void:
	if not _may_change("restore"):
		return
	restored = true
	_units.clear()
	_unknown.clear()
	_saved.assign(saved.keys())
	for id in saved:
		if saved[id] <= 0:
			continue
		var goods_known := content if content else Content.registry
		if goods_known.get_kind(id) == &"good" and _volume_of(id) > 0.0:
			_units[id] = saved[id]
		else:
			_unknown[id] = saved[id]
			Log.log(["Good ", id, " is missing (mod removed?): ", saved[id], " units on ",
					object.name if object else name, " kept in the save"], Log.MessageType.WARNING)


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
