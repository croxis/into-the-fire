class_name Galaxy
extends Node

## This world's data as a record (WorldState): what saves will keep. The
## properties below are its fields, here so callers don't need to know.
var state := WorldState.new()
var game_name: String:
	get: return state.game_name
	set(value): state.game_name = value
## Ship and pilot IDs for this world (state.ids).
var ids: WorldIds:
	get: return state.ids
	set(value): state.ids = value
## Every faction in this world (state.factions). The server creates them;
## clients receive a copy when they join (WorldReplicator), replaced as a whole.
var factions: FactionRegistry:
	get: return state.factions
	set(value): state.factions = value
## A world has been (or is being) built here: start_new_world.
var active_galaxy := false
## Loads a world's scenes: func(paths, done), calling done with an object whose
## [code]scenes[/code] maps path -> PackedScene. Entry sets the loading screen
## (one a frame, with a progress bar); by default they load at once.
var scene_loader: Callable = WorldBuilder.load_now
## The content migrations this world knows (ContentMigrations); null: those the
## loaded mods list. Tests set their own.
var content_migrations: Variant = null
## Held while a world is being built: scene loads call back into it later.
var _builder: WorldBuilder
## Server: end_world is taking the world down.
var _ending := false
## Times this machine left a world (leave_world): a restart under way stops.
var _left_count := 0
## Builds cancelled by leave_world, kept until their scenes call back.
var _cancelled_builders: Array[WorldBuilder] = []
## Server: a restart's call to tell its clients of the new world, until built.
var _send_pending := Callable()
## Frames between a world's objects leaving and its systems going (end_world).
const END_WORLD_FRAMES := 3

## The scenario a new world starts from when none is chosen.
const DEFAULT_SCENARIO := &"b5:sandbox"
## The scenario a new game starts from (content ID, kind "scenario"): the
## host's Game Type in the main menu, or --scenario.
@export var scenario_id: StringName = DEFAULT_SCENARIO


## Draws the zone the local player is in. Unused on a dedicated server.
var zone_view := ZoneView.new()
## The local player's HUD (passenger HUD for now). Empty on a dedicated server.
var hud := HudLayer.new()
## Steps every system's physics space (zones), on server and clients.
var zone_stepper := ZoneStepper.new()
## This world's zones (star systems): which exist and who is in each.
@onready var zones: Zones = $Zones
## Where players come in and where crews go when their ship is destroyed.
var spawns := SpawnService.new(self)
## Server: how far back players' shots are checked (favour the shooter), in
## ticks; given to each system's ShotField. From --max-rewind.
var max_rewind_ticks := ShotField.DEFAULT_REWIND_TICKS
## Server: each remote player's pilot by the peer they play from (Character
## registers itself), so their inputs find it whatever ship it is in now.
var _pilots: Dictionary = {}  # int -> Character. Untyped: a value may be freed.
## Client: when ships' snapshots arrive, so when to draw them (netcode N4c).
var snapshot_clock := SnapshotClock.new()
## Client: how far ahead of server time the pilot's inputs are sent (time
## dilation; steered from the server's reports, see InputLead).
var input_lead := InputLead.new(1.0 / 60.0)
## The pilot's client: how far ahead of its tick its predicted ship runs; things
## on rails are placed there (OrbitRails).
var prediction_clock := PredictionClock.new()
## Client: ships this player's side lost contact with, and their ghosts (N5c).
var contacts := ContactLog.new(1.0 / 60.0)
## Server: which ships each client is told about (netcode N5). Kept up to date
## by fog (FogOfWar.refresh).
var interest := Interest.new()
## Fog of war: what each client may know, and the ghosts of lost contacts.
var fog := FogOfWar.new(self)
## Hacked transponders: who really is who, told only to clients of their own side (#61).
var covers := CoverBook.new(self)
## Server: FogOfWar.refresh has just run.
signal interest_refreshed()

## Server: sends the scenario's enemy waves (PvE), or null when it has none.
var waves: WaveDirector
## Server: brings the scenario's recurring ships (the Sandbox's Raider
## carriers), or null when it has none.
var arrivals: ShipArrivals

## Tells joining clients about the world (factions); they wait for it.
var replicator := WorldReplicator.new(self)
## The local player's money and cargo, sent by the server (economy).
var purse := Purse.new(self)
## The hyperspace network as each side knows it, and the player's course on it (#109).
var charts := NavCharts.new(self)
## How the game is going, on every machine: waves, game over (PvE).
var status := WorldStatus.new(self)
## Dedicated server: holds the world still while nobody is connected.
var empty_pause := EmptyPause.new(self)
## Server: the economy's clock, once a minute of game time per zone.
var economy_tick := EconomyTick.new(self)
## Server: hangar replacements and repairs, on the economy tick (#48).
var hangar_upkeep := HangarUpkeep.new(self)
## Server: what crews eat and drink, run by the economy tick (LifeSupport).
var life_support := LifeSupport.new()
## Server: goods between the moons, and factions' money for stations, on the
## economy tick (#73).
var timed_freight := TimedFreight.new(self)
var station_grants := StationGrants.new(self)
## Server: a machine that froze skips no tick.
var freeze_guard := FreezeGuard.new()
## Server: saves the world every few minutes and when it shuts down, once
## given a store (entry, from --save-dir).
var saver := WorldSaver.new(self)
## Server: player characters back from the journal, waiting for their players (#41).
var absent := AbsentPlayers.new(self)
## Server: signals for what happens in this world, by ID (story events, #120).
var happenings := WorldHappenings.new()
## Server: patrol shifts, counted and paid (economy slice 7b, #35).
var patrol_shifts := PatrolShifts.new(self)
## Server: players' merit and the ranks it brings.
var merit := Merit.new(self)
## Server: the wings players lead; clients ask it for one.
var led_wings := LedWings.new(self)
## What this machine's player knows of the wing they are in.
var wing_roster := WingRoster.new(self)
## Server: minutes spent beside cargo ships, paid when they dock (#76).
var escort_pay := EscortPay.new(self)
## Server: this machine's own player plays here too (a listen host), so it,
## not a timer, decides when a lost game restarts (start_new_world).
var listen_host := false

## This machine's player has entered the world (joined, or hosts it) and may
## pick where to spawn, once replicator.world_ready(). The join UI (JoinFlow) listens.
signal ready_to_spawn()
## Server: start_new_world has built the world.
signal world_built()
## A listen host chose Menu on the end screen: leave this game for the main
## menu (entry handles it).
signal leave_requested()
## This machine left its world for the main menu (leave_world).
signal world_left()


## Client: shows [param system_name], the system this machine's player is now
## in (SpawnService tells it), and notes who the local player is.
func view_system(system_name: String) -> void:
	var system := zones.get_system(system_name)
	if system == null:
		Log.log(["No system ", system_name, " here to enter"], Log.MessageType.WARNING)
		return
	zone_view.view(system)
	var w0 := get_viewport()
	#Music Hack
	var music := system.get_node_or_null("AudioStreamPlayer") as AudioStreamPlayer
	if music:  # Hyperspace has none yet.
		music.playing = true
	# This runs on the spawning player's own machine, so look up the local peer
	# (the sender is always the server).
	var player: Player = $Players.find_player_by_netid(multiplayer.get_unique_id())
	if player == null:
		Log.log(["No Player for this peer yet; local player id not set"], Log.MessageType.WARNING)
		return
	LocalGameManager.player_id = player.player_id


## The Galaxy that [param node] lives under, or null when there is none (the
## node isn't in the tree yet, or it is running alone in a unit test).
static func find_for(node: Node) -> Galaxy:
	var n := node
	while n:
		if n is Galaxy:
			return n
		n = n.get_parent()
	return null


func _ready():
	multiplayer.peer_connected.connect(_on_peer_connected)
	multiplayer.peer_disconnected.connect(_on_peer_disconnected)
	zone_view.name = "ZoneView"
	add_child(zone_view)
	add_child(hud)
	add_child(zone_stepper)
	add_child(spawns)
	add_child(replicator)
	add_child(purse)
	add_child(charts)
	add_child(status)
	add_child(empty_pause)
	add_child(economy_tick)
	_give_pilots()
	life_support.clock = func() -> float: return float(economy_tick.slot_tick) / NetworkTime.tickrate
	economy_tick.zone_ticked.connect(life_support.run_zone)
	economy_tick.zone_ticked.connect(hangar_upkeep.run_zone)
	economy_tick.zone_ticked.connect(station_grants.run_zone)
	economy_tick.zone_ticked.connect(timed_freight.run_zone)
	economy_tick.zone_ticked.connect(func(zone: Node, _seconds: float) -> void:
			MarketMemory.observe(self, zone)
			CargoDesk.run_zone(self, zone)
			CompanyTrade.run_zone(self, zone))
	add_child(happenings)
	add_child(freeze_guard)
	add_child(saver)
	add_child(absent)
	add_child(patrol_shifts)
	add_child(escort_pay)
	add_child(merit)
	add_child(led_wings)
	add_child(wing_roster)
	zones.stepper = zone_stepper
	zone_stepper.quiet_zones = func() -> Array: return zones.quiet_systems(zone_view.zone)
	_list_system_scenes()
	zones.zone_added.connect(func(system: System) -> void:
			system.shots.max_rewind_ticks = max_rewind_ticks)


## Lets the systems spawner send clients any system in the content (kind
## "system"), not only the ones its scene lists: a client joining a zone it
## can't spawn has nowhere to enter. Content IDs are sorted and the content must
## match at login, so the list (spawns name a scene by its place) is the same
## on every machine.
func _list_system_scenes() -> void:
	var spawner := $MultiplayerSpawnerSystems as MultiplayerSpawner
	var listed := {}
	for i in spawner.get_spawnable_scene_count():
		listed[ResourceUID.ensure_path(spawner.get_spawnable_scene(i))] = true
	for id in Content.registry.ids(&"system"):
		var path := ResourceUID.ensure_path(Content.path_of(id))
		if not listed.has(path):
			spawner.add_spawnable_scene(path)
			listed[path] = true


## Server: tell a client that just connected about the world, then put it back
## in its character or let it pick a spawn point. (peer_connected also fires
## on clients when other peers join; they ignore it.)
func _on_peer_connected(peer_id: int) -> void:
	if multiplayer.is_server():
		empty_pause.resume()  # Before anything is sent: it tells them the tick.
		replicator.send_snapshot(peer_id)  # First: its ships find their factions in it.
		status.send_to(peer_id)
		var player: Player = $Players.find_player_by_netid(peer_id)
		var character := zones.player_character(player.player_id) if player else null
		if character:
			spawns.resume(character, peer_id)
		else:
			fog.refresh()  # So its ships spawn there now, not up to 0.5 s later.


## Server: a peer left. A player's character stays in the world, hands off the
## controls, until they log back in (Character.pilot_disconnected).
func _on_peer_disconnected(peer_id: int) -> void:
	if not multiplayer.is_server():
		return
	for character in zones.characters_of_peer(peer_id):
		character.pilot_disconnected()
		Log.log([character.name, " left; their character stays"], Log.MessageType.INFO)


## Server: builds this world from its scenario (scenario_id) through a
## WorldBuilder, loading its scenes with scene_loader. [param host_plays]: this machine's own
## player joins too (a host, not a dedicated server), once the world is built.
## Returns false when there is nothing to build: a client, a world already
## built, or a scenario that is missing or invalid.
func start_new_world(host_plays := false, saved: WorldSave.Saved = null) -> bool:
	# Only the machine that runs the world builds it; clients get theirs from
	# the server's spawners. Asked of this world's own multiplayer, not of entry.
	if active_galaxy or not multiplayer.is_server():
		Log.log(["No world to build here: ", "already built" if active_galaxy else "a client"],
				Log.MessageType.WARNING)
		return false
	var scenario := load(Content.path_of(scenario_id)) as Scenario
	if scenario == null:
		Log.log(["Scenario ", scenario_id, " not found"], Log.MessageType.ERROR)
		return false
	Log.log(["Building the world from ", scenario_id], Log.MessageType.QUESTION)
	if saved == null:  # Its scenario already has every migration's content.
		state.migrations = ContentMigrations.names(known_migrations())
	listen_host = host_plays
	if state.world_seed == 0:  # A restart keeps it: a client joining meanwhile was sent it.
		state.world_seed = randi_range(1, 0x7fffffff)
	_builder = WorldBuilder.new(self)
	_builder.built.connect(func() -> void:
			_builder = null
			Log.log(["World built."], Log.MessageType.INFO)
			world_built.emit()
			if host_plays:
				_host_enters())
	if not _builder.start_scenario(scenario, scene_loader, saved):
		_builder = null
		return false
	active_galaxy = true
	return true


## A listen host's own player enters the built world: as for a client that
## joins, they go back into the character a continued world kept for them
## (#43), or pick a spawn.
func _host_enters() -> void:
	ready_to_spawn.emit()
	var player: Player = $Players.find_player_by_netid(multiplayer.get_unique_id())
	var character := zones.player_character(player.player_id) if player else null
	if character:
		spawns.resume(character, multiplayer.get_unique_id())


## Server: continues the world [param saved] (WorldSave.load_from): its records
## come back (name, seed, factions, logins, ID counters, objectives, air
## groups), the game clock goes on from its tick, and its objects are built
## from the save (#39); a save that kept none (format 1) takes its scenario's,
## with their objectives and air groups. Call once
## netfox runs (WorldClock.set_tick). Returns false as start_new_world does.
func continue_world(saved: WorldSave.Saved, host_plays := false) -> bool:
	if active_galaxy or not multiplayer.is_server():
		return start_new_world(host_plays)  # Refused there, and logged.
	if saved.mods != Content.registry.signature():
		Log.log(["The save of ", saved.game_name, " was made with other mods: ",
				ContentRegistry.compare_signatures(Content.registry.signature(), saved.mods)],
				Log.MessageType.WARNING)
	ContentMigrations.run(saved, known_migrations())  # On its records, before they're built.
	PlayerJournal.replay(saved)  # Events after its save (#41), over the migrated records.
	saved.restore(self, saved.objects != null)
	var tick := WorldClock.at_rate(saved.tick, saved.tickrate)
	WorldClock.set_tick(tick)
	Log.log(["Continuing ", saved.game_name, " (", scenario_id, ") from tick ", tick, ": ",
			factions.size(), " factions, ", state.players.size(), " players, ",
			saved.objects.size() if saved.objects else -1, " objects"], Log.MessageType.INFO)
	return start_new_world(host_plays, saved)


## The content migrations this world knows, in the order they run.
func known_migrations() -> Array[ContentMigration]:
	var out: Array[ContentMigration] = []
	if content_migrations == null:
		out = ContentMigrations.known(Content.registry)
	else:
		out.assign(content_migrations)
	return out


## This world's scenario keeps its worlds in saves (Scenario.saved): not a
## match such as PvE or PvP, which starts fresh every time.
func saves_world() -> bool:
	return scenario_saved(scenario_id)


## Whether scenario [param id] keeps its worlds in saves (Scenario.saved);
## false for one that is missing.
static func scenario_saved(id: StringName) -> bool:
	var scenario := load(Content.path_of(id)) as Scenario if Content.registry.has(id) else null
	return scenario != null and scenario.saved


## Server: a world is built here and not being built or taken down.
func has_world() -> bool:
	return active_galaxy and _builder == null and not _ending


## Server: ends this world and builds its scenario again, for every player
## still connected (a lost PvE game: WorldStatus; owner 2026-12-07). Player
## logins, Player nodes and the game name are kept, so players keep their IDs;
## each is sent the new world and picks a spawn again (_world_restarted).
## Returns false when there is nothing to restart (a client, or a world still
## being built).
func restart_world() -> bool:
	if not multiplayer.is_server() or _builder or _ending:
		return false
	# Checked before anything is taken down: a world that can't be built again
	# is better kept (logged) than lost with nothing in its place.
	var scenario := load(Content.path_of(scenario_id)) as Scenario
	var errors := ScenarioLoader.validate(scenario, Content.registry) if scenario else PackedStringArray(["missing"])
	if not errors.is_empty():
		Log.log(["Can't restart ", scenario_id, ": ", "; ".join(errors)], Log.MessageType.ERROR)
		return false
	Log.log(["Restarting ", scenario_id], Log.MessageType.INFO)
	_rebuild(multiplayer.get_peers())
	return true


## Server: restart_world's work, over a few frames (end_world).
## [param peers]: the clients in the old world, told when the new one is built;
## a player joining meanwhile comes in the usual way.
func _rebuild(peers: PackedInt32Array) -> void:
	var left := _left_count
	await end_world()
	if left != _left_count:
		return  # Left the world meanwhile (leave_world): nothing to rebuild.
	_send_pending = _send_new_world.bind(peers)
	world_built.connect(_send_pending, CONNECT_ONE_SHOT)
	start_new_world(listen_host)  # Validated by restart_world.


## Server: takes this world down: its waves, its ships and objects, then its
## systems, and what was kept about it. Per-connection state stays: player
## logins and Player nodes, the game name. Clients are told by restart_world.
## A coroutine (await it): the objects leave first, as one that jumps out of a
## zone does (each one's own despawn reaches the clients that know it), and
## the systems a few frames later. Freed together, each client was sent
## despawns for objects it never had or had already lost with their system
## (an engine error each; network/CLAUDE.md, Quitting).
func end_world() -> void:
	_ending = true
	var left := _left_count
	_stop_directors()
	for system in zones.systems():
		for object in system.get_objects():
			object.leave()  # No destroyed signal: nobody respawns.
	for i in END_WORLD_FRAMES:
		await get_tree().process_frame
	if left == _left_count:  # Else leave_world cleared it, and a new world may be here.
		_clear_world()


## Nothing more comes to this world: its waves and arrivals stop.
func _stop_directors() -> void:
	for director: Node in [waves, arrivals]:
		if director:
			remove_child(director)  # Its _exit_tree clears waves, or arrivals.
			director.queue_free()


## Leaves this world for the main menu, offline already (network.leave, or
## the server went: network.server_lost; owner 2026-12-08): everything in it
## goes at once, nothing is sent, nothing is rebuilt. Unlike a restart the
## game itself is over here, so its logins, players and records go too, and
## this machine may host or join another in the same run.
func leave_world() -> void:
	Log.log(["Leaving the world"], Log.MessageType.INFO)
	_left_count += 1
	if _builder:
		# Its scenes still loading: nothing is built when they come. Kept until
		# then: the loader calls back into it.
		var old := _builder
		old.cancel()
		_cancelled_builders.append(old)
		old.abandoned.connect(func() -> void: _cancelled_builders.erase(old), CONNECT_ONE_SHOT)
		_builder = null
	if _send_pending.is_valid() and world_built.is_connected(_send_pending):
		world_built.disconnect(_send_pending)  # A restart's old clients.
	_send_pending = Callable()
	_stop_directors()
	_clear_world()
	for player in $Players.get_children():
		$Players.remove_child(player)
		player.queue_free()
	state = WorldState.new()
	_give_pilots()
	listen_host = false
	LocalGameManager.player_id = -1
	replicator.forget_snapshot()
	purse.forget_world()
	charts.forget_world()
	world_left.emit()


## Lets this world's records, which hold no nodes, find a pilot's character to pay their
## reward (WorldState.find_pilot), and tell happenings of objectives that are over.
func _give_pilots() -> void:
	state.find_pilot = func(pilot_id: int) -> Character: return zones.character_by_pilot_id(pilot_id)
	state.objective_closed.connect(happenings.objective_closed.emit)


## Takes down what end_world and leave_world both do: the systems (with what
## is left in them) and what this machine kept about the world.
func _clear_world() -> void:
	# A new Interest: the old one holds the ships that went.
	interest = Interest.new()
	for system in zones.systems():
		zones.remove_child(system)  # Now, so the new world's systems get their names.
		system.queue_free()
	_pilots.clear()
	replicator.forget_world()
	purse.forget_world()
	charts.forget_world()
	patrol_shifts.forget_world()
	escort_pay.forget_world()
	merit.forget_world()
	led_wings.forget_world()
	state.led_wings.clear()
	state.objectives = ObjectiveBoard.new(state.ids)
	state.air_groups = AirGroups.new()  # Its carriers went with the systems.
	state.arrivals = {}  # Counted from the new world's start.
	state.freight = []
	state.economy = Economy.new()  # Its factions went too; new ones reuse their IDs.
	active_galaxy = false
	_ending = false
	_forget_world_here()
	status.reset()


## Server: the new world is built; the clients that were in the old one
## ([param peers], still connected) are told to start again in it.
func _send_new_world(peers: PackedInt32Array) -> void:
	var connected := multiplayer.get_peers()
	for peer in peers:
		if peer not in connected:
			continue
		replicator.send_snapshot(peer)
		status.send_to(peer)
		_world_restarted.rpc_id(peer)
	fog.refresh()


## Client: the server built a new world (restart_world). What this machine
## showed of the old one goes; its player picks a spawn again, as after joining.
@rpc("authority", "call_remote", "reliable")
func _world_restarted() -> void:
	_forget_world_here()
	charts.end_course(charts.course)  # Only that: the new world's chart may be here already.
	ready_to_spawn.emit()


## What this machine shows of a world: the zone on screen, lost contacts'
## ghosts, the objectives mirror.
func _forget_world_here() -> void:
	zone_view.clear()
	contacts = ContactLog.new(1.0 / 60.0)
	covers.forget_world()
	wing_roster.forget_world()
	if not multiplayer.is_server():
		state.objectives = ObjectiveBoard.new(state.ids)


func _process(delta: float) -> void:
	if multiplayer.has_multiplayer_peer() and multiplayer.is_server():
		fog.process(delta)


## The server tick [param node]'s machine shows things at now (fractional): the
## server's own tick, or on a client the moment it draws remote ships at
## (snapshot_clock), so clock-driven parts of a station (Babylon 5's rotation,
## its launch arms) are where the server has them at that moment.
static func shown_tick(node: Node) -> float:
	if not node.multiplayer.has_multiplayer_peer() or node.multiplayer.is_server():
		return NetworkTime.tick + NetworkTime.tick_factor
	var galaxy := find_for(node)
	if galaxy and galaxy.snapshot_clock.has_estimate():
		return galaxy.snapshot_clock.render_tick(SnapshotClock.local_now())
	return NetworkTime.tick + NetworkTime.tick_factor


## The server tick [param node]'s machine shows bodies on rails at now
## (OrbitRails): the server's tick, or on the pilot's client its predicted one
## (prediction_clock). Remote ships are drawn relative to their body there
## (FrameShift). Rails move a tick at a time; the offset eases, so this can be
## fractional.
static func rails_tick(node: Node) -> float:
	if not node.multiplayer.has_multiplayer_peer() or node.multiplayer.is_server():
		return NetworkTime.tick
	var galaxy := find_for(node)
	return NetworkTime.tick + (galaxy.prediction_clock.offset() if galaxy else 0.0)


## Client: the server says this player's side lost contact with [param ship_id]
## (it is about to be despawned here): FogOfWar.lost.
@rpc("authority", "call_remote", "reliable")
func _contact_lost(ship_id: int, data: Dictionary) -> void:
	fog.lost(ship_id, data)


## Client: what the server lets this player know of their own side's hacked
## transponders (CoverBook.refresh), by ID, so it may come before the ships.
@rpc("authority", "call_remote", "reliable")
func _receive_covers(data: Dictionary) -> void:
	covers.receive(data)


## Client: joined a server. Its world arrives from the server's spawners; the
## player may pick where to spawn.
func _on_network_connection_succeeded() -> void:
	ready_to_spawn.emit()


## Server: [param pilot] now plays from [param peer] (it entered the world, or
## its player rejoined on a new connection).
func register_pilot(peer: int, pilot: Character) -> void:
	_pilots[peer] = pilot


## Server: [param pilot] no longer plays from [param peer] (it left the world:
## its ship destroyed, docked, its player gone). Only if it is still the one.
func unregister_pilot(peer: int, pilot: Character) -> void:
	if _pilots.get(peer) == pilot:
		_pilots.erase(peer)


## A remote player's inputs (InputChannel.encode). Sent to the Galaxy, which
## always exists, not to their Character: inputs still in flight when its ship
## is destroyed would find no node there (an engine error each). The pilot is
## the sender's, from the connection. Sent every tick, unreliable: a lost packet
## is covered by the next, which repeats the last few inputs.
@rpc("any_peer", "call_remote", "unreliable")
func _submit_inputs(packet: Variant) -> void:
	if not multiplayer.is_server():
		return
	var sender := multiplayer.get_remote_sender_id()
	var refusal := inputs_from(sender, packet)
	if refusal and refusal != NO_PILOT:
		Log.log(["Input from peer ", sender, " refused: ", refusal], Log.MessageType.WARNING)


const NO_PILOT := "no pilot"


## Server: queues [param packet] for [param sender]'s pilot. Returns why not
## ("" when queued). No pilot (not spawned yet, or just died with inputs in
## flight) is not worth a warning: NO_PILOT.
func inputs_from(sender: int, packet: Variant) -> String:
	var pilot: Variant = _pilots.get(sender)
	if pilot == null or not is_instance_valid(pilot) or not (pilot as Character).is_inside_tree():
		return NO_PILOT
	return (pilot as Character).receive_inputs_from(sender, InputChannel.decode(packet))
