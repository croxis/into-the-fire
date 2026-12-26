class_name HangarUpkeep
extends RefCounted
## Server: the hangars' upkeep (hangars slice 5, #48; owner 2026-12-21), run for
## each zone once a minute of game time on the economy tick (Galaxy connects
## run_zone to EconomyTick.zone_ticked). For each hangar (ShipStorage) of each
## object in the zone:
##
## - Replacements: a lost ship based there (ShipStorage.replacements) is
##   replaced by its home base, the hangar's carrier, from its operating fund:
##   the price of a new one (replacement_price), taken once as it starts. It
##   arrives replacement_seconds later, then the next one starts: one at a
##   time, so heavy losses take longer to make good. A temporary faucet of
##   ships until ship construction supplies them.
## - Repairs: every stored ship that is hurt mends repair_per_minute of its
##   hull and of each system's points a minute, paid by its owner (payer_for):
##   its home base's operating fund for a faction ship, its owner's wallet for a
##   private one. A faction ship with no home (a visitor's) is not repaired. It
##   uses up Machined Parts from the carrier's hold too (RepairParts).
##
## Money goes out of the world (Ledger.sink): nobody builds or mends ships for
## pay yet. With too little in the paying account, a replacement doesn't start
## and a minute's repair isn't done: both wait until there is, as repairs do
## without parts. The state is the
## hangar's (its queue, saved with its carrier) and the stored records' own
## health (saved with them), so this keeps none, apart from a cache of scene
## facts. Prices and rates are placeholders.

## What a new ship costs when its scene names no price (Ship.hull_price).
const DEFAULT_HULL_PRICE := 4000
## What mending a wrecked ship (hull and every system at 0) to whole costs, as
## a share of its price: half for the hull, half for its systems.
const REPAIR_SHARE := 0.25

## The world's economy: func() -> Economy. Default: its Galaxy's.
var economy_of: Callable
## The character with a pilot ID, or null: func(pilot_id: int) -> Character.
## Default: a search of its Galaxy's zones. A private ship's owner pays from
## their wallet when found (a player's is by player ID), else from the
## pilot's own account (an NPC, or a player away).
var find_pilot: Callable
## The treasury of a trading company (Faction.is_company), which pays for its own ships
## wherever they are based; null for any other faction: func(faction_id: int) -> Account.
var company_fund: Callable

## Content ID -> each system's max points, in scene order (SystemHealth.equip).
var _system_max: Dictionary[StringName, PackedFloat32Array] = {}


func _init(galaxy: Galaxy = null) -> void:
	if galaxy:
		economy_of = func() -> Economy: return galaxy.state.economy
		find_pilot = func(id: int) -> Character: return galaxy.zones.character_by_pilot_id(id)
		company_fund = func(id: int) -> Account:
			var faction := galaxy.factions.get_by_id(id)
			return galaxy.state.economy.treasury(faction) if faction and faction.is_company() else null
	else:
		find_pilot = func(_id: int) -> Character: return null
		company_fund = func(_id: int) -> Account: return null


## What a new ship of [param content_id] costs: its scene's Ship.hull_price.
static func replacement_price(content_id: StringName) -> int:
	return int(Content.registry.scene_property(content_id, &"hull_price", DEFAULT_HULL_PRICE))


## Server: [param seconds] of game time passed in [param zone] (a System).
func run_zone(zone: Node, seconds: float) -> void:
	if not zone.has_method(&"get_objects"):
		return
	for object: SpaceObject in zone.get_objects():
		if object.is_queued_for_deletion() or RespawnRules.unlimited_for(object):
			continue  # An arena's craft are free.
		for hangar in ShipStorage.all_of(object):
			run(hangar, seconds)


## Server: [param seconds] of game time passed for [param hangar].
func run(hangar: ShipStorage, seconds: float) -> void:
	_replace(hangar, seconds)
	_repair(hangar, seconds)


func _replace(hangar: ShipStorage, seconds: float) -> void:
	var carrier := SpaceObject.owning(hangar)
	if carrier == null:
		return
	var ledger := _ledger()
	var left := seconds
	while not hangar.replacements().is_empty():
		var r: ObjectRecord.Replacement = hangar.replacements()[0]
		if not r.paid:
			var fund: Account = company_fund.call(r.faction_id)
			if fund == null:
				fund = _open(ledger, Account.Owner.STATION, carrier.ship_id, Account.FUND_OPERATING)
			if fund == null or not ledger.sink(fund, replacement_price(r.content_id),
					"replacement %s" % r.content_id):
				return  # It waits for the money.
			r.paid = true
		var need := hangar.replacement_seconds - r.elapsed
		if left < need:
			r.elapsed += left
			return
		left -= need
		hangar.arrive(r)  # The next starts at once, with the time left.


func _repair(hangar: ShipStorage, seconds: float) -> void:
	var ledger := _ledger()
	var carrier := SpaceObject.owning(hangar)
	var step := hangar.repair_per_minute * seconds / 60.0
	if step <= 0.0 or carrier == null:
		return
	for record in hangar.stored():
		if record.health == null or not Content.registry.has(record.content_id):
			continue  # Never hurt, or its mod is gone.
		var payer := payer_for(hangar.ownership_of(record))
		if payer:
			_repair_one(record, step, payer, ledger, carrier)


## A minute's repair of [param record], up to [param step] of each part's max,
## paid by [param payer], with parts from [param carrier]'s hold; nothing when
## either is short.
func _repair_one(record: ObjectRecord, step: float, payer: Account, ledger: Ledger, carrier: SpaceObject) -> void:
	var full_hull := int(Content.registry.scene_property(record.content_id, &"max_health", 100))
	var hull := full_hull if record.health.hull < 0 else record.health.hull
	var hull_gain := mini(full_hull - hull, ceili(step * full_hull))
	var maxima := _system_max_of(record.content_id)
	var points := record.health.system_points
	var mended := points.duplicate()
	var systems_done := 0.0  # The share of every system's points mended, summed.
	for i in mini(points.size(), maxima.size()):
		var gain := minf(maxima[i] - points[i], step * maxima[i])
		if gain <= 0.0:
			continue
		mended[i] = maxima[i] if points[i] + gain >= maxima[i] - 0.001 else points[i] + gain
		systems_done += (mended[i] - points[i]) / maxima[i]
	if hull_gain <= 0 and systems_done <= 0.0:
		return
	var hull_done := float(hull_gain) / maxf(full_hull, 1.0)
	var done := hull_done if maxima.is_empty() else 0.5 * hull_done + 0.5 * systems_done / maxima.size()
	var before := RepairParts.damage(hull, full_hull, points, maxima)
	var parts := RepairParts.needed(carrier, full_hull, before, before - done)
	if parts < 0:
		return  # It waits for parts.
	var cost := maxi(1, ceili(replacement_price(record.content_id) * REPAIR_SHARE * done - 0.0001))
	if not ledger.sink(payer, cost, "repair %s %d" % [record.content_id, record.object_id]):
		return  # It waits for the money.
	RepairParts.use(carrier, parts)
	record.health.hull = hull + hull_gain
	record.health.system_points = mended


## The account that pays for [param ownership]'s ship: a private ship's
## owner's wallet; a trading company's treasury; another faction ship's home base's operating fund; null for a
## faction ship with no home, or an account never opened (no money in it).
func payer_for(ownership: ShipOwnership) -> Account:
	var ledger := _ledger()
	if ownership.owner_player_id != 0:
		return _open(ledger, Account.Owner.PLAYER, ownership.owner_player_id)  # Their wallet, in any life.
	if ownership.is_private():
		var c := find_pilot.call(ownership.owner_pilot_id) as Character
		if c and c.is_player():
			return economy_of.call().wallet_of(c)
		return _open(ledger, Account.Owner.CHARACTER, ownership.owner_pilot_id)
	var company: Account = company_fund.call(ownership.owner_faction_id)
	if company:
		return company
	if ownership.home_id == 0:
		return null
	return _open(ledger, Account.Owner.STATION, ownership.home_id, Account.FUND_OPERATING)


## The account if it was ever opened, else null: asking the ledger for one
## would open an empty one each minute for every home base.
static func _open(ledger: Ledger, kind: Account.Owner, owner_id: int, fund := &"") -> Account:
	return ledger.account(kind, owner_id, fund) if ledger.has_account(kind, owner_id, fund) else null


func _ledger() -> Ledger:
	return (economy_of.call() as Economy).ledger


## Each system's max points for a ship of [param content_id], in scene order,
## as a ship of it has them once in the world (SystemHealth.equip).
func _system_max_of(content_id: StringName) -> PackedFloat32Array:
	if not _system_max.has(content_id):
		var out := PackedFloat32Array()
		var ship := Content.instantiate(content_id) as SpaceObject
		if ship:
			SystemHealth.equip(ship)
			for h in SystemHealth.all_of(ship):
				out.append(h.max_points)
			ship.free()
		_system_max[content_id] = out
	return _system_max[content_id]
