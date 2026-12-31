class_name LaunchReserve
extends RefCounted
## Server: the ships kept aboard a carrier that pilots about to launch need (#112; owner,
## 2026-12-30: a player of rank takes any unassigned one but these). AccessRules asks it, for
## such a player only: NPC pilots and other factions' players take turns as they always did.
##
## About to launch:
## - whoever waits for a bay (DeckControl.launch_queue), in the ship they picked;
## - a cargo run, in the shuttle it has (its pilot may be trading for it still);
## - an NPC aboard with orders to fly, in the ship it would take now (ShipLaunch.choose_craft:
##   the oldest free one, so two pilots hold two), or the shuttle its cargo run still has to pick.
##
## A pilot without orders holds nothing: players come first there, as with patrols.
##
## Worked out once, when first asked: make a new one for each question to the server.

var _carrier: Ship
var _who: Character
## The ship ID the asker already waits to launch in: theirs since they asked, never held against them.
var _mine := 0
var _held := {}  # ObjectRecord -> true
var _known := false


## The ships aboard [param carrier] that others than [param who] are about to launch in.
func _init(carrier: Ship, who: Character) -> void:
	_carrier = carrier
	_who = who


func holds(record: ObjectRecord) -> bool:
	if not _known:
		_known = true
		_work_out()
	return _held.has(record)


func _work_out() -> void:
	if _carrier == null or _carrier.galaxy == null:
		return
	var kept := {}  # Ship ID -> ObjectRecord.
	for hangar in ShipStorage.all_of(_carrier):
		for record in hangar.stored():
			if record.object_id != 0:  # 0: stocked, never numbered, so never picked.
				kept[record.object_id] = record
	var queue := _carrier.deck.launch_queue()
	if queue.has(_who):
		_mine = _carrier.deck.launch_craft(_who)
	var board := _carrier.galaxy.state.objectives
	for o in board.all():
		if o.type == Objective.Type.CARGO_RUN and not o.is_closed():
			_hold(kept.get(int(o.params.get("craft_id", 0))))
	var counted := {}  # Pilots waiting who hold the ship they picked.
	for c in queue:
		if c != _who and _hold(kept.get(_carrier.deck.launch_craft(c))):
			counted[c] = true  # Two NPCs may have picked the same: the second needs another.
	for c in _carrier.get_crew():
		if c.is_player() or c.is_queued_for_deletion() or counted.has(c):
			continue
		for o in board.claimed_by(c.pilot_id) + board.assigned_to(c.pilot_id):
			if o.type in CrewOrders.LAUNCH_TYPES:
				if o.type != Objective.Type.CARGO_RUN:
					_hold_one(c, false)
				elif int(o.params.get("craft_id", 0)) == 0:
					_hold_one(c, true)
				break


## Holds [param record], unless it is null, held already or the asker's. Whether it did.
func _hold(record: ObjectRecord) -> bool:
	if record == null or _held.has(record) or (_mine != 0 and record.object_id == _mine):
		return false
	_held[record] = true
	return true


## Holds the oldest ship nobody has yet that NPC [param pilot] may take: a fighter, or for a run
## a cargo ship of the station's own. CargoRun picks the one with the most room for its good, so with cargo
## left in some it may take another than this; if a player has taken that, it picks the next best.
func _hold_one(pilot: Character, cargo: bool) -> void:
	for hangar in ShipStorage.all_of(_carrier):
		for record in hangar.stored():
			var owner := hangar.ownership_of(record)
			if StoredHold.is_cargo_ship(record) == cargo \
					and (not cargo or (owner.home_id == _carrier.ship_id and owner.owner_faction_id == _carrier.faction_id)) \
					and ShipLaunch.craft_refusal(hangar, record, pilot) == "" and _hold(record):
				return
