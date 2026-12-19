class_name WaveDirector
extends Node
## Server: sends a scenario's enemy waves (PvE, owner 2026-12-07) by its
## WaveRules. Each wave comes out of the jump gate's blue exit vortex, opened
## by script: no hyperspace is loaded, and the ships are made where they come
## out, on a VortexRide from the transition depth to the mouth, as ships
## arriving from hyperspace do (JumpEntrance.enter).
##
## Made by WorldBuilder when the scenario has waves (Galaxy.waves); runs on the
## server's ticks (after_tick). Wave state for clients' HUDs: later (end screen
## slice).

## Room left between an arrival's hull and the vortex wall, in metres.
const CLEARANCE := 100.0
## Room between arrivals on their ring, in metres.
const SPACING := 80.0
## How often it counts the enemies left, in ticks (half a second).
const COUNT_EVERY := 30
## How far the target moves before its pilots' orders are re-aimed, metres
## (as CommanderIntercept follows a contact).
const FOLLOW_DISTANCE := 250.0
## How long after opening the gate it waits for the vortex before trying again.
const ARRIVAL_TIMEOUT_SECONDS := 30.0

## A wave's ships have been made, coming out of the gate.
signal wave_arrived(wave: int)

var rules: WaveRules
## The last wave sent (0 before the first).
var wave := 0
## When the next wave is due; it comes once the gate has opened for it.
var next_wave_tick := 0
## The tick the current wave arrived, or -1 before the first.
var wave_tick := -1
## The gate is opening for wave + 1.
var _arriving := false
var _opened_tick := 0
## When the current wave's last enemy was first seen gone, or -1.
var _cleared_tick := -1
## The gate's drive (gate()), kept so it isn't looked up every tick.
var _gate: JumpDrive
## Attack orders given, by pilot ID -> objective ID.
var _orders := {}
## The pilots it made (fighters' and carriers' passengers), by pilot ID: the
## ones it orders to attack (owner, 2026-12-15: its own pilots, in no air
## group). A pilot keeps their ID from carrier to fighter (and when respawned
## aboard a carrier), so they stay its own; never pruned, as IDs are never
## reused and a world restart makes a new director.
var _pilots := {}
var _galaxy: Galaxy
## Its ships' scenes, kept loaded so a wave's arrival doesn't read files.
var _scenes: Array[PackedScene] = []


## [param start_tick]: the tick the world started.
func setup(galaxy: Galaxy, wave_rules: WaveRules, start_tick: int) -> void:
	_galaxy = galaxy
	rules = wave_rules
	next_wave_tick = start_tick + _ticks(rules.first_wave_seconds)
	for id in [rules.fighter_id, rules.carrier_id]:
		var scene := Content.registry.load_scene(id)
		if scene:
			_scenes.append(scene)


## Where the waves stand, for a save (WorldSave). A gate opening for the next
## wave is not kept: after a load it opens again when the wave is due.
func to_data() -> Dictionary:
	return {"wave": wave, "next_wave_tick": next_wave_tick, "wave_tick": wave_tick,
			"cleared_tick": _cleared_tick}


## Puts the waves back where [param data] (to_data) says, after setup.
func apply_data(data: Dictionary) -> void:
	wave = int(data.get("wave", wave))
	next_wave_tick = int(data.get("next_wave_tick", next_wave_tick))
	wave_tick = int(data.get("wave_tick", wave_tick))
	_cleared_tick = int(data.get("cleared_tick", _cleared_tick))
	_arriving = false


func _ready() -> void:
	NetworkTime.after_tick.connect(_after_tick)
	if not tree_exited.is_connected(_let_go):
		tree_exited.connect(_let_go)


func _exit_tree() -> void:
	if NetworkTime.after_tick.is_connected(_after_tick):
		NetworkTime.after_tick.disconnect(_after_tick)


## Galaxy.waves no longer names it. Once it has left (tree_exited), not as it
## leaves: when the game quits, children leave last first, so it goes before
## Galaxy's WorldSaver, whose save on the way out still reads it.
func _let_go() -> void:
	if _galaxy and _galaxy.waves == self:
		_galaxy.waves = null


func _after_tick(_dt: float, tick: int) -> void:
	# Out of the tree (a restart took it down during this tick's signal).
	if is_inside_tree() and multiplayer.has_multiplayer_peer() and multiplayer.is_server():
		server_tick(tick)


## Server, each tick.
func server_tick(tick: int) -> void:
	if _galaxy == null or rules == null or _galaxy.status.over:
		return  # No more waves once the game is lost.
	_tick(tick)
	_galaxy.status.set_waves(wave, next_wave_tick)  # For HUDs: sent when changed.


func _tick(tick: int) -> void:
	if wave > 0 and tick % COUNT_EVERY == 0:
		order_attack()  # The last wave's pilots, also while the next arrives.
	if _arriving:
		_arrive_if_open(tick)
		return
	# The break counts from when the last enemy was first seen gone, once: a
	# wait for the gate (below) must not be pulled back to it.
	if wave > 0 and _cleared_tick < 0 and tick % COUNT_EVERY == 0 and enemies().is_empty():
		_cleared_tick = tick
		next_wave_tick = mini(next_wave_tick, tick + _ticks(rules.break_seconds))
	if not is_instance_valid(_gate) or not _gate.is_inside_tree():
		_gate = null
		if tick < next_wave_tick:
			return  # Found, or a missing one logged, only once a wave is due.
		_gate = gate()
		if _gate == null:
			return
	# A gate recharging, or with its last vortex still up, would refuse: the
	# wave waits for it, and next_wave_tick (the HUD countdown) says so as soon
	# as it can, not only once the wave is due.
	next_wave_tick = maxi(next_wave_tick, tick + gate_wait(_gate, tick))
	if tick < next_wave_tick:
		return
	var drive := _gate
	# Refused anyway (rarely): try again next tick.
	if drive.open(tick, JumpVortex.Direction.EXIT):
		Log.log(["Wave ", wave + 1, ": ", drive.object.name, " opens"], Log.MessageType.INFO)
		_arriving = true
		_opened_tick = tick


## The enemy ships in the world now: every ship under rules.faction, the
## fighters its carriers launched among them.
func enemies() -> Array[Ship]:
	var out: Array[Ship] = []
	var side := _galaxy.factions.find_by_name(rules.faction) if _galaxy.factions else null
	if side == null:
		return out
	for system in _galaxy.zones.systems():
		for ship in system.get_ships():
			if not ship.is_queued_for_deletion() and ship.faction and ship.faction.top_faction == side:
				out.append(ship)
	return out


## Server: sends every enemy pilot (one it made, aboard an enemy ship, its
## carriers' passengers among them, who then launch) to attack the target:
## an INTERCEPT assigned outright, so it is followed from the gate 50 km out,
## beyond the doctrine's intercept_range, and needs no air group
## (CrewOrders.given_to): its anchor is the target, not the pilot's carrier. Near it they
## fight whatever hostile is nearest (Engagement), defenders or the target.
## Re-aimed as the target moves; orders of pilots no longer in the world are
## cancelled.
func order_attack() -> void:
	var target := attack_target()
	var board := _galaxy.state.objectives
	var seen := {}
	for ship in enemies():
		for pilot: Character in ship.get_crew():
			if not is_own_pilot(pilot):
				continue
			seen[pilot.pilot_id] = true
			if target == null:
				continue
			var order := board.get_objective(_orders.get(pilot.pilot_id, -1))
			if order == null or order.is_closed():
				order = board.assign(Objective.Type.INTERCEPT, 0, pilot.pilot_id, pilot.faction_id, {
						"position": target.global_position,
						"contact_ship_id": target.ship_id,
						"anchor_ship_id": target.ship_id,
						"system": String(System.find_for(target).name),
					}, "Attack " + String(target.name))
				_orders[pilot.pilot_id] = order.id
			elif (order.params["position"] as Vector3).distance_to(target.global_position) > FOLLOW_DISTANCE:
				board.set_params(order.id, {"position": target.global_position})
	for pilot_id in _orders.keys():
		if not seen.has(pilot_id):
			board.cancel(_orders[pilot_id])
			_orders.erase(pilot_id)


## Whether [param character] is one of the pilots it made, whom it orders.
func is_own_pilot(character: Character) -> bool:
	return _pilots.has(character.pilot_id)


## The ship waves attack (rules.target_name), or null.
func attack_target() -> Ship:
	for system in _galaxy.zones.systems():
		for o in system.get_objects():
			if String(o.name) == rules.target_name and o is Ship and not o.is_queued_for_deletion():
				return o as Ship
	return null


## The drive of the gate waves come through, or null (logged): a jump gate
## (not a ship's own jump engine), the one named rules.gate_name if set.
func gate() -> JumpDrive:
	for system in _galaxy.zones.systems():
		for o in system.get_objects():
			var drive: JumpDrive = o.get_component(JumpDrive)
			if drive and not o is Ship and (rules.gate_name == "" or String(o.name) == rules.gate_name):
				return drive
	Log.log(["Waves: no jump gate ", rules.gate_name], Log.MessageType.ERROR)
	return null


## Ticks at [param tick] before [param drive] can open again: its recharge
## left once it has started closing (its vortex may still be collapsing);
## while open with a vortex up (it closes itself when idle, JumpGateControl)
## at least a whole recharge, re-counted each tick until it closes. 0 when it
## can open.
static func gate_wait(drive: JumpDrive, tick: int) -> int:
	if drive.target != TimedEffect.Target.CLOSED and (drive.jump_point() or drive.exit_point()):
		return drive.recharge_ticks()
	return drive.recharge_left(tick)


func _arrive_if_open(tick: int) -> void:
	var drive := gate()
	var point := drive.jump_point() if drive else null
	var timeline: VortexTimeline = point.get_component(VortexTimeline) if point else null
	if timeline == null or not timeline.is_open(tick):
		# The gate gone, or its vortex never came: open it again.
		if drive == null or tick > _opened_tick + _ticks(ARRIVAL_TIMEOUT_SECONDS):
			Log.log(["Wave ", wave + 1, ": no vortex came; trying again"], Log.MessageType.WARNING)
			_arriving = false
		return
	_arriving = false
	_cleared_tick = -1
	wave += 1
	wave_tick = tick
	next_wave_tick = tick + _ticks(rules.max_wave_seconds)
	var made := _make_wave(point, tick)
	Log.log(["Wave ", wave, ": ", made, " ships arrive"], Log.MessageType.INFO)
	wave_arrived.emit(wave)


## Makes wave [member wave]'s ships in [param point]'s vortex. Returns how many.
func _make_wave(point: SpaceObject, tick: int) -> int:
	var system := System.find_for(point)
	var hazard: VortexHazard = point.get_component(VortexHazard)
	var ride_ticks := _ticks(1.5)
	var carriers := rules.carriers_in(wave)
	var fighters := rules.fighters_in(wave)
	var made := 0
	var broadest := 0.0  # The carriers' size, to keep the fighters' ring clear of them.
	for i in carriers:
		# On the axis; a second one off it.
		var offset := Vector2(i * 300.0, 0.0)
		var carrier := _make_ship(rules.carrier_id, "Raider Carrier %d-%d" % [wave, i + 1],
				rules.faction, system, point, hazard, offset, tick, ride_ticks)
		if carrier:
			made += 1
			broadest = maxf(broadest, carrier.visual_radius() + absf(offset.x))
			_crew(carrier, "Raider Captain", false, "Consoles/Bridge")
			_crew(carrier, "Raider Deck Officer", false, "Consoles/DeckControl")
			for p in rules.pilots_per_carrier:
				_crew(carrier, "Raider Pilot %d-%d-%d" % [wave, i + 1, p + 1], true, "")
	for i in fighters:
		# A ring around the axis, clear of any carrier there, SPACING apart.
		var angle := TAU * i / maxi(1, fighters)
		var ring := maxf(maxf(120.0, SPACING * fighters / TAU), broadest + SPACING if broadest > 0.0 else 0.0)
		var offset := Vector2(cos(angle), sin(angle)) * ring
		var fighter := _make_ship(rules.fighter_id, "Raider %d-%d" % [wave, i + 1], rules.faction,
				system, point, hazard, offset, tick, ride_ticks)
		if fighter:
			made += 1
			_crew(fighter, "Raider Pilot %d-%d" % [wave, i + 1], true, "Consoles/Cockpit")
	return made


func _make_ship(content_id: StringName, ship_name: String, faction_name: String, system: System,
		point: SpaceObject, hazard: VortexHazard, offset: Vector2, tick: int, ride_ticks: int) -> Ship:
	var ship := Content.instantiate(content_id) as Ship
	if ship == null:
		return null
	ship.name = ship_name
	ship.ship_id = _galaxy.ids.next_ship()
	system.add_ship(ship)
	var faction := _galaxy.factions.find_by_name(faction_name)
	ship.faction_id = faction.faction_id if faction else FactionRegistry.NO_FACTION
	# Its size is known once it is in the tree. Clients don't know it yet (they
	# learn of it at the next fog refresh, when its crew spawn), so the ride
	# still goes with its spawn.
	var depth := clear_depth(hazard, offset, ship.visual_radius())
	# From the next tick, as JumpEntrance.enter: a ship made now first ticks then.
	var frame := hazard.frame_at(tick + 1) if hazard else point.global_transform
	var ride := VortexRide.out_of(frame, offset, depth, rules.exit_speed, tick + 1,
			ride_ticks, hazard.length if hazard else 0.0, OrbitRails.velocity_of(point, tick + 1))
	ship.ride_data = ride.to_data()
	ship.place(ride.start.orthonormalized())
	return ship


## How deep in [param hazard]'s vortex a ship of [param radius] at
## [param offset] from its axis starts its ride: the transition depth, as from
## hyperspace, or shallower where the cone narrows onto its hull (touching
## the wall destroys: a carrier is too broad to start that deep).
static func clear_depth(hazard: VortexHazard, offset: Vector2, radius: float) -> float:
	if hazard == null:
		return 0.0
	var depth := hazard.transition_depth
	while depth > 0.0 and hazard.wall_distance(Vector3(offset.x, offset.y, -depth)) < radius + CLEARANCE:
		depth -= 100.0
	return maxf(depth, 0.0)


## Seats a new NPC of the enemy's faction aboard [param ship], at
## [param console] (empty: a passenger); a [param pilot] is one of its own,
## whom it orders to attack (order_attack).
func _crew(ship: Ship, crew_name: String, pilot: bool, console: String) -> void:
	var crew := ScenarioCrew.new()
	crew.name = crew_name
	crew.faction = rules.faction
	crew.console = NodePath(console)
	var made := ScenarioLoader.spawn_crew(ship, crew, ship.faction, _galaxy.factions, _galaxy.ids,
			multiplayer.get_unique_id())
	if pilot and made:
		_pilots[made.pilot_id] = true


func _ticks(seconds: float) -> int:
	return roundi(seconds / NetworkTime.ticktime)
