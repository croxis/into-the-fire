class_name ObjectRecord
extends RefCounted
## One world object (ship, station or gate) as a plain record, apart from its
## node: what a save keeps (saves slice 2, #37). Scenarios become records
## (ScenarioLoader.to_records), records become nodes (WorldSpawner.spawn), and a
## node writes its state back to a record when asked (SpaceObject.to_record,
## before a save), never every tick.
##
## Names content by content ID, never by res:// path, and other records by
## world ID (Galaxy's WorldIds, faction IDs). Each component is its own record:
## null means "the component's defaults" (the scene's), so a record from an
## older save, missing a newer component, still builds. Later each one is a
## database table keyed by object_id (#39).

## Unique in its world (SpaceObject.ship_id, from WorldIds).
var object_id := 0
## Its content kind: &"ship" (stations too: is_station comes from the scene) or &"object".
var kind: StringName
var content_id: StringName
## Node name; empty keeps the scene's own.
var name := ""
## Content ID of the system it is in.
var system: StringName
## Owning faction; FactionRegistry.NO_FACTION for none.
var faction_id := FactionRegistry.NO_FACTION
var invulnerable := false
var survives_zero_hull := false
## Its hull reached 0 and was kept (survives_zero_hull): hull_lost was emitted
## and must not be again.
var hull_lost := false
var excluded_from_picture := false
## A station (Ship.is_station), from its scene: not saved, only read when it
## is lost (lasting).
var is_station := false
## Its air group's wings named before any pilot's (Testbox's, for players).
## The world's AirGroups keeps who flies in them.
var wings := PackedStringArray()

var motion: Motion
var health: Hull
var rails: Rails
var jump_drive: Drive
## What its CargoHold has. Null: not known (an older save), or nothing to keep.
var cargo: Cargo
## Its NPC crew, in spawn order (players come back through their logins).
var crew: Array[Crew] = []
## Kept in a hangar (ShipStorage, hangars #45), not flying: no motion, no system.
## Null: in space.
var stowed: Stowed
## Its hangars' state, by hangar node name; null: not known (a scenario's record,
## or a save from before hangars), so each starts with its scene's stock.
var hangars: Hangars
## Who owns it, who flies it, where it is based (hangars #46); null: its
## faction's, nobody assigned, no home (ShipOwnership.resolve).
var ownership: ShipOwnership
## Where it is stationed (Ship.post); null: nowhere.
var post: ShipPost
## Its hacked transponder (#61); null: none fitted.
var transponder: Cover
## Dumped cargo's time left (DumpedCargo, #62); null: not dumped cargo, or none known.
var adrift: Adrift
## Its production modules' cycles (Production.progress), those with a recipe.
## Empty: none known (an older save): each starts afresh.
var production: Array[Cycle] = []


## Whether a save keeps it as destroyed (a tombstone) once it is gone: a
## station or a gate, not a ship, whose rows are dropped (owner, 2026-12-19),
## nor dumped cargo, which comes and goes.
func lasting() -> bool:
	return adrift == null and (kind != &"ship" or is_station)


## Where it is and how it moves, in its system's frame.
class Motion:
	var position := Vector3.ZERO
	## Rotation only: a scene's own scale is kept.
	var basis := Basis()
	var linear_velocity := Vector3.ZERO
	var angular_velocity := Vector3.ZERO


## Its hull and the points of every system aboard (SpaceObject.system_points:
## SystemHealth, in scene order).
class Hull:
	## -1: its scene's (a save with system rows but no hull row).
	var hull := 0
	var system_points := PackedFloat32Array()


## The Kepler body it rides (OrbitRails).
class Rails:
	var body_id: StringName
	var offset := Vector3.ZERO
	## The turn it keeps as it rides (Quaternion); null: motion's, or not known
	## (a save before format 7: WorldBuilder takes the scenario's).
	var turn: Variant = null


## Its jump drive's opening (JumpDrive: TimedEffect's target and start tick,
## and the vortex's direction), on the server's clock.
class Drive:
	var target := TimedEffect.Target.CLOSED
	var since_tick := -1
	var direction := 0


## What its hold has (CargoHold.contents): good ID -> units, 0 for a good it
## wants and has none of. The goods it wants, and how many, are the scenario's.
class Cargo:
	var units: Dictionary[StringName, int] = {}
	## Whose they are (CargoHold.lots); units in none are the ship's owner's.
	var lots: Array[CargoLot] = []

	## The units of [param good_id] that are [param payer]'s, who owns the ship (an NPC's run):
	## all but other payers'.
	func units_for(good_id: StringName, payer: CargoLot) -> int:
		var out: int = units.get(good_id, 0)
		for lot in lots:
			if lot.good_id == good_id and not lot.paid_by(payer):
				out -= lot.units
		return maxi(out, 0)


## A fitted Transponder: the faction it pretends to be of, and whether that is blown.
class Cover:
	var faction_id := FactionRegistry.NO_FACTION
	var blown := false


## Dumped cargo (DumpedCargo): the game tick it is gone.
class Adrift:
	var expires_tick := 0


## One Production module's cycle: its place among the object's Production
## components, the recipe it ran, and how far into a cycle it is (running: the
## inputs are taken).
class Cycle:
	var place := 0
	var recipe: StringName
	var running := false
	var elapsed := 0.0


## Where a ship kept in a hangar is: its carrier's ID, the hangar's node name
## (empty: any of the carrier's that takes it, as a journalled dock after the
## save puts it, #41) and its place there, oldest first.
class Stowed:
	var carrier_id := 0
	var hangar: StringName
	var place := 0


## A carrier's hangars (ShipStorage) as a save knows them: hangar node name ->
## the IDs of the ships based there that are out, each keeping its space, and
## the replacements on their way, each keeping one too. A hangar named here is
## not stocked again; the ships it holds are records of their own (stowed).
class Hangars:
	var based_out: Dictionary[StringName, PackedInt64Array] = {}
	## Hangar node name -> its replacements on the way (#48), first first.
	var replacing: Dictionary[StringName, Array] = {}


## A new ship on its way to a hangar, for one based there that was lost
## (hangars #48, ShipStorage.replacements): its type, the faction that owns it,
## whether its home base has paid for it yet, and the game seconds it has been
## coming since (it comes once paid).
class Replacement:
	var content_id: StringName
	var faction_id := FactionRegistry.NO_FACTION
	var paid := false
	var elapsed := 0.0
	## The lost ship's cover (Transponder.cover_faction_id): its replacement comes fitted too.
	var cover_faction_id := FactionRegistry.NO_FACTION


## One crew member aboard (Character.serialize / restore keys, without the
## AI's blackboard, which it works out again).
class Crew:
	var pilot_id := 0
	var name := ""
	var faction_id := FactionRegistry.NO_FACTION
	## Place in its faction's rank ladder (Faction.get_ranks).
	var rank := 0
	var on_duty := true
	## Its wing in a carrier's air group (AirGroups), and that carrier's ID; empty / 0: none.
	var wing := ""
	var wing_carrier_id := 0
	## Character.wing_commander.
	var wing_commander := false
	## Console it sits at, from the ship (e.g. Consoles/StationCommand); empty: a passenger.
	var seat := NodePath()
