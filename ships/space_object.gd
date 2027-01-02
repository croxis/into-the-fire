extends RigidBody3D
class_name SpaceObject
## Anything in space that has an owner, can be seen and can be destroyed: a ship,
## a station, a jump gate. Ship adds flight. Other abilities (crew and consoles,
## docking, weapons, a jump drive) are moving out to child-node components
## (owner, 2026-12-03); until they do, they live on Ship.
##
## Here: its ID and faction, hull health and its systems' health, destruction,
## and what it gives off to others' sensors (fog of war).

## Destroyed at zero health, once, on the server; clients see it despawn.
signal destroyed(object: SpaceObject)
## Server: its hull reached 0 and it was kept (survives_zero_hull). Once.
signal hull_lost(object: SpaceObject)
## Its hull went from [param from] to [param to], in the world; before destroyed.
signal hull_changed(from: int, to: int)

## Unique in its world (Galaxy.ids). Still called ship_id: renamed when the
## places that use it take any SpaceObject.
@export var ship_id: int

## 0 (FactionRegistry.NO_FACTION) means no faction.
@export var faction_id: int:
	#TODO: Need to give the ship faction ownership. There needs to be rules on this.
	# Option 1: Ships are owned at the top level faction. Simple.
	# Option 2: Fancy permission system...
	# 1) Factions need some sort of permission control. If B5 owns a ship, can any earthforce fly it?
	# 2) If alpha wing member flies the B5 ship, the ownership should stay b5
	# 3) A ship can be gifted by the faction owner.
	# 4) A transfer can happen by parent faction commanders
	# For now....
	set(new_id):
		if new_id == faction_id:
			return
		# Ownership lists live on the factions. They only matter on the server, and
		# are only kept when the registry can be found (the object is in the world).
		var old := faction
		if old:
			old.remove_ship(self)
		faction_id = new_id
		var f := faction
		if f:
			f.add_ship(self)
		Log.log([_kind_label() + " ", name, " faction: ", _faction_label(f), " (", faction_id, ")"],
				Log.MessageType.INFO)
## The faction for faction_id, or null (no faction, or no registry reachable yet).
var faction: Faction:
	get:
		var r := factions
		return r.get_by_id(faction_id) if r else null
## Its hacked transponder (#61), fitted or not; null: its scene has none.
var transponder: Transponder:
	get:
		if not _transponder_found:
			_transponder_found = true
			_transponder = get_component(Transponder) as Transponder
		return _transponder
var _transponder: Transponder
var _transponder_found := false
## The faction every client is sent (Ship.tscn's synchronizer, instead of
## faction_id): the cover of a hacked transponder, else the true one. A client
## of its own side keeps the truth it was told (CoverBook).
var shown_faction_id: int:
	get:
		var cover := transponder.cover() if transponder else Transponder.NOBODY
		return cover if cover != Transponder.NOBODY else faction_id
	set(id):
		var g := Galaxy.find_for(self)
		var truth := g.covers.ship_truth(ship_id) if g else []
		faction_id = truth[0] if truth else id
## Set this to use a registry directly (unit tests). Otherwise the Galaxy above
## this object is used.
var faction_registry: FactionRegistry
var factions: FactionRegistry:
	get:
		if faction_registry:
			return faction_registry
		if _world == null or not is_inside_tree():
			_world = Galaxy.find_for(self)
		return _world.factions if _world else null
## The Galaxy it is in, once asked for: its faction is asked for hundreds of times a tick.
var _world: Galaxy

@export var max_health := 100
## False for what weapon fire passes through (a jump vortex, owner 2026-12-03):
## guns show no lead pip on it.
@export var takes_fire := true
## Server: shots do it no damage, to hull or systems (a scenario's
## ScenarioShip.invulnerable: Babylon 5 in PvP, owner 2026-12-06). Not synced:
## only the server applies damage.
var invulnerable := false
## Server: hull 0 doesn't destroy it. Its hull stays at 0 and hull_lost is
## emitted, once (ScenarioShip.loses_game: Babylon 5 in PvE, whose loss ends the
## game; owner 2026-12-07). Not synced: only the server applies damage.
var survives_zero_hull := false

## What this object gives off to others' sensors (fog of war), signal 1.0 at
## 1 km. The base EM stands for its subsystems' power use (no power system
## yet); a ship's drive adds to it with thrust each tick (Ship.emissions_for).
@export var em_output_base: float = 1.0
## Neutrinos: esoteric ships only (Shadows, Vorlons). None today.
@export var neutron_output_base: float = 0.0
## Any sensor within this many metres picks it up, whatever it gives off and
## whatever the zone does to sensors (SensorMedium): a nav beacon's tachyon
## halo (owner, 2026-12-05: 30 km; NavBeacons). 0: none. Beams between
## beacons reach further: TachyonBeams.
@export var tachyon_halo_m: float = 0.0
## Kept out of its side's shared picture (fog of war): where it is and what it
## detects are known only to its own crew (and to sides that detect it).
## Changed through FogOfWar.check_exclusion_change.
@export var excluded_from_picture := false
## Server: a save keeps it (WorldSpawner.capture). False for what the game
## makes again by itself from other state: a jump drive's vortex, nav beacons.
var kept_in_saves := true
var em_output := 1.0
var neutron_output := 0.0
var gravimetric_output := 0.0
var _visual_radius := -1.0  # Worked out once, from the body's shapes.

## The world it is in; null when it runs on its own (tests, tools).
var galaxy: Galaxy
## Server: which clients this object exists on and is synced to (netcode N5a2).
var interest := ShipInterest.new(self)

## Set from max_health in _ready unless something set it first (a client's
## spawn carries the server's): at declaration max_health is still the default,
## not the scene's. Only the server destroys an object at zero, once; clients
## see the despawn.
var health := max_health:
	set(new_health):
		# A node not yet in the tree has no multiplayer, so it can't tell server
		# from client: it only keeps the value (ZoneTransfer and a client's
		# spawn set it then; destroying was the old node's or the server's job).
		var gone := new_health <= 0.0 and not _destroyed and is_inside_tree() \
				and (not multiplayer.has_multiplayer_peer() or multiplayer.is_server())
		var kept := gone and survives_zero_hull
		var before := health
		health = 0 if kept else new_health  # Kept at 0, never below.
		_health_set = true
		_health_changed()
		if is_inside_tree() and health != before:
			hull_changed.emit(before, health)
		if kept:
			if not _hull_lost:
				_hull_lost = true
				Log.log([loss_report("its hull is lost, but it stays")], Log.MessageType.INFO)
				hull_lost.emit(self)
		elif gone:
			destroy()
var _health_set := false
var _destroyed := false
var _hull_lost := false
## Server: its hull was lost (hull_lost emitted, survives_zero_hull); kept in
## saves, so a loaded object's isn't lost again.
var hull_was_lost: bool:
	get:
		return _hull_lost
	set(value):
		_hull_lost = value

## The points of every system aboard, in scene order (SystemHealth.all_of):
## synced to clients (MultiplayerSynchronizer, on change) so a damaged thruster
## pushes the same in the pilot's prediction as on the server.
var system_points: PackedFloat32Array:
	get:
		var out := PackedFloat32Array()
		for h in system_healths:
			out.append(h.points)
		return out
	set(values):
		_pending_system_points = values
		if is_node_ready():
			_apply_system_points()
var _pending_system_points := PackedFloat32Array()
## Its systems' health, in scene order: found once in _ready (they don't change).
var system_healths: Array[SystemHealth] = []

## Its components' state for clients ({place in components(): state}, for those
## that have one): a spawn and on-change property of its synchronizer, so it
## reaches only clients that know it, and fresh to one that comes to later.
var component_state: Dictionary:
	get:
		var out := {}
		var list := components()
		for i in list.size():
			var state: Variant = list[i].get_state()
			if state != null:
				out[i] = state
		return out
	set(values):
		_pending_component_state = values
		if is_node_ready():
			_apply_component_state()
var _pending_component_state := {}
var _components: Array[SpaceObjectComponent] = []
var _components_found := false


## People living aboard who aren't crew (owner, 2026-12-22): Babylon 5's quarter
## million. They need what a world's people do (BodyEconomy, which has the same
## field). Its crew is its Crew node's max_crew.
@export var civilian_population := 0
## Its hold, a ship's goods, a station's stock, an asteroid's ore: the CargoHold
## node every object's scene inherits from space_object.tscn, sized there by its
## capacity_m3 (owner, 2026-12-22). An object made in code alone (SpaceObject.new(),
## tests) gets an empty one when it enters the tree or is first asked.
var cargo: CargoHold:
	get:
		_make_cargo()  # Asked before it entered the tree (a scenario stocking a station): made then.
		return _cargo
var _cargo: CargoHold


func _make_cargo() -> void:
	if _cargo != null:
		return
	for n in find_children("*", "", true, false):
		if n is CargoHold and owning(n) == self:
			_cargo = n
			break
	if _cargo == null:
		_cargo = CargoHold.new()
		_cargo.name = &"CargoHold"
		add_child(_cargo)
	_components_found = false  # A list made before the hold existed misses it.
	_components.clear()


## Whether [param at] is inside this object's tachyon halo (tachyon_halo_m).
func in_tachyon_halo(at: Vector3) -> bool:
	return tachyon_halo_m > 0.0 \
			and at.distance_squared_to(global_position) <= tachyon_halo_m * tachyon_halo_m


func _ready() -> void:
	if not _health_set:
		health = max_health
	# Its systems' own health (consoles slice 2), the same list on every machine;
	# points that arrived with its spawn apply now.
	SystemHealth.equip(self)
	system_healths = SystemHealth.all_of(self)  # Read every sync: found once.
	if not _pending_system_points.is_empty():
		_apply_system_points()
	if not _pending_component_state.is_empty():
		_apply_component_state()
	can_sleep = false
	if collision_mask != 0:  # Planets, moons and stars are solid, but not to dumped cargo.
		collision_mask |= BodySurfaces.LAYER
	# What it gives off to others' sensors (fog of war); power use will vary it.
	_set_emissions(emissions_for())
	galaxy = Galaxy.find_for(self)
	if galaxy:
		hull_lost.connect(galaxy.status.object_lost)  # Only a loses_game object emits it.
	# A client that now has this object tells the server, which then starts
	# what isn't part of the spawn (a ship's snapshots: ShipSnapshots.recipients).
	if multiplayer.has_multiplayer_peer() and not multiplayer.is_server() \
			and multiplayer.multiplayer_peer.get_connection_status() == MultiplayerPeer.CONNECTION_CONNECTED:
		_have_ship.rpc_id(1)
		if galaxy:
			galaxy.covers.apply_to_ship(self)
			galaxy.fog.regained(ship_id)  # Its ghost, if any, goes (N5c).


## Whichever world it was in, it may enter another.
func _notification(what: int) -> void:
	if what == NOTIFICATION_ENTER_TREE or what == NOTIFICATION_EXIT_TREE:
		_world = null


func _enter_tree() -> void:
	_make_cargo()
	# Before its spawner sees it, so the first spawn already asks Interest.
	if multiplayer.is_server():
		interest.follow(self)


## Server: a client has this object now (sent from its _ready there), so the
## syncs that aren't part of the spawn (and a ship's snapshots) can start
## (N5a2). The peer comes from the sender, never from arguments.
@rpc("any_peer", "call_remote", "reliable")
func _have_ship() -> void:
	if not multiplayer.is_server():
		return
	have_ship_from(multiplayer.get_remote_sender_id())


## Server: client [param peer] says it has this object. Only believed of one
## the server has it hold (spawned there): a client can't confirm its way to an
## object it was never sent. (Everything sent also checks that the client knows
## it; this keeps the record true too.)
func have_ship_from(peer: int) -> void:
	if not interest.is_held_by(peer):
		return
	interest.confirm(peer)
	if interest.source():
		interest.update(peer, true)


## Whose [param viewer] takes it for: its faction, or its cover for anyone not of
## its own side (Transponder). Ask this, not faction, wherever one side judges
## another's ship: hostility, docking, trade, HUD colours.
func faction_to(viewer: Faction) -> Faction:
	return Transponder.seen_as(faction, transponder.cover() if transponder else Transponder.NOBODY,
			viewer, factions)


## Its components (SpaceObjectComponent), at any depth, in scene order: the same
## list on every machine. Found once; a component of an object inside this one
## belongs to that one.
func components() -> Array[SpaceObjectComponent]:
	if not _components_found:
		_components_found = true
		# Filtered here: find_children's type matches engine classes, not class_names.
		for n in find_children("*", "", true, false):
			if n is SpaceObjectComponent and owning(n) == self:
				_components.append(n)
	return _components


## Server: its state now as a record (ObjectRecord, WorldSpawner.record_of),
## content named by ID from [param content]: asked for before a save, never
## every tick.
func to_record(content: ContentRegistry = Content.registry) -> ObjectRecord:
	return WorldSpawner.record_of(self, content)


## Its first component that is a [param type] (a SpaceObjectComponent script), or null.
func get_component(type: Script) -> SpaceObjectComponent:
	for c in components():
		if is_instance_of(c, type):
			return c
	return null


## All its components that are a [param type], in scene order (a station's
## several hangars, ShipStorage).
func get_components(type: Script) -> Array[SpaceObjectComponent]:
	var out: Array[SpaceObjectComponent] = []
	for c in components():
		if is_instance_of(c, type):
			out.append(c)
	return out


## Whether it rides a body's Kepler rails (OrbitRails): every machine then
## places it from the tick, and it needs no snapshots.
func on_rails() -> bool:
	var rails := get_component(OrbitRails) as OrbitRails
	return rails != null and rails.is_active()


## The nearest SpaceObject above [param node], or null.
static func owning(node: Node) -> SpaceObject:
	var n := node.get_parent()
	while n and not n is SpaceObject:
		n = n.get_parent()
	return n as SpaceObject


## What this object gives off with [param thrust_by_drive] (ShipSensors.thrust_by_drive), as
## (EM, neutrino, gravimetric). See ShipSensors. Without engines, thrust adds nothing.
func emissions_for(thrust_by_drive: Dictionary = {}) -> Vector3:
	return ShipSensors.emissions(em_output_base, neutron_output_base, thrust_by_drive)


func _set_emissions(e: Vector3) -> void:
	em_output = e.x
	neutron_output = e.y
	gravimetric_output = e.z


## How far this object reaches from its origin, in metres, for visual detection
## (ShipSensors.reach). Worked out once its shapes exist.
func visual_radius() -> float:
	if _visual_radius < 0.0:
		_visual_radius = ShipSensors.reach(self)
	return maxf(_visual_radius, 0.0)


## Server: [param shot] hit this object for [param damage] (ShotField) at
## [param at] (world space). The hull takes it, and so does the system nearest
## the hit, if one is that close (SystemHealth.hit_by; owner, 2026-11-29).
func take_shot(damage: float, _shot: Shot, at := Vector3.INF) -> void:
	if invulnerable:
		return
	health -= damage
	if at.is_finite():
		var system := SystemHealth.hit_by(self, at)
		if system:
			system.damage(damage)


func debug_set_health(new_health):
	health = new_health


## Server: whether half its cargo is left in a container when it is destroyed (CargoDump).
var leaves_cargo := true


## Server: what destroyed it, in words ("it touched the jump vortex"); "" for the shots that hit it.
var destroyed_by := ""


## Server: destroys it, once. [param why]: what did, for the log and destroyed_by, if not the shots
## that hit it.
func destroy(why := "") -> void:
	if _destroyed:
		return
	_destroyed = true
	destroyed_by = why
	Log.log([loss_report(why)], Log.MessageType.INFO)
	destroyed.emit(self)
	if faction:
		faction.remove_ship(self)
	queue_free()


## Whether it is destroyed, or out of this world or zone (leave): freed at the end of the frame.
func is_lost_or_left() -> bool:
	return _destroyed


## For the log (#101): which object was destroyed, where, and what did it: [param why],
## the damage it took (_damage_report), or that nobody knows.
func loss_report(why := "") -> String:
	var system := get_current_system()
	var causes := [why, _damage_report()].filter(func(cause: String) -> bool: return cause != "")
	return "%s #%d (%s) destroyed%s: %s%s" % [name, ship_id, _faction_label(faction),
			" in " + system.name if system else "",
			"; ".join(causes) if causes else "no cause recorded", _aboard_report()]


## Who damaged it, in words; "" if it doesn't keep count.
func _damage_report() -> String:
	return ""


## Who is aboard, in words, after a "; "; "" for nobody.
func _aboard_report() -> String:
	return ""


## Server: takes it out of the world without destroying it (it moved to
## another zone, ZoneTransfer; docked; a jump point closed): no destroyed signal, so nobody counts it lost
## and its crew don't respawn. Clients see it despawn.
func leave() -> void:
	_destroyed = true  # Never destroyed after this, by damage taken this frame.
	if faction:
		faction.remove_ship(self)
	queue_free()


## The star system this object is in, or null (not placed yet).
func get_current_system() -> System:
	return System.find_for(self)


## Moves the object to [param to] now, in Jolt as well as on the node. Setting
## global_transform alone isn't enough between ticks: Godot sends a node's new
## transform to the physics engine only at the start of the next physics frame,
## our ticks step the zone before that, and the step writes the old place back.
## (Velocity setters go to the physics engine at once.)
func place(to: Transform3D) -> void:
	PhysicsServer3D.body_set_state(get_rid(), PhysicsServer3D.BODY_STATE_TRANSFORM, to)
	global_transform = to


## Called whenever its health changes (a subclass shows it, say).
func _health_changed() -> void:
	pass


## For logs: what kind of object this is.
func _kind_label() -> String:
	return "Object"


## For logs: the faction name, "none" for no faction, or a note that the
## registry isn't reachable yet (not in the world).
func _faction_label(f: Faction) -> String:
	if f:
		return f.resource_name
	return "none" if faction_id == FactionRegistry.NO_FACTION else "not in world yet"


func _apply_component_state() -> void:
	var list := components()
	for i in _pending_component_state:
		if i is int and i >= 0 and i < list.size():
			list[i].apply_state(_pending_component_state[i])
		else:
			Log.log([name, ": state for component ", i, " of ", list.size(), ": the server's list differs"],
					Log.MessageType.WARNING)
	_pending_component_state = {}


func _apply_system_points() -> void:
	if system_healths.size() != _pending_system_points.size():
		Log.log([name, ": ", _pending_system_points.size(), " system points for ", system_healths.size(),
				" systems: the server's list differs"], Log.MessageType.WARNING)
	for i in mini(system_healths.size(), _pending_system_points.size()):
		system_healths[i].points = _pending_system_points[i]
