class_name WorldReplicator
extends Node
## What a client is told about the world besides the ships and crews its
## spawners bring (those go by interest management, network/). On join the
## server sends a snapshot (snapshot_of), which replaces the client's copy as a
## whole; it is never patched from client data. A child of Galaxy on server and
## clients alike, since an RPC needs the same node path on both.
##
## After the snapshot, factions send one thing: a pair's new score, at once (send_score), as
## HUDs tell friend from foe by it. Nothing else clients read from them changes once the
## world is built (members and leaders change, but only the server reads them). Objectives do change: once a second each player's
## client is sent those that concern it (relevant_for: open postings for its
## side, its claims and assignments) when new or changed, and told to forget
## those that no longer do. Clients keep them in their own board, a mirror the
## HUD reads; players accept and drop through RPCs checked here.

## Bumped whenever the snapshot's layout changes: a client refuses another one.
const SNAPSHOT_VERSION := 4

## Client: a snapshot arrived and replaced the local world copy.
signal snapshot_received()
## Client: the objectives mirror changed.
signal objectives_received()

## How often each player's objectives are brought up to date, in seconds.
const OBJECTIVE_INTERVAL := 1.0

var _galaxy: Galaxy
var _synced := false  # Client: a snapshot has arrived.
var _sent := {}  # Server: peer -> {objective id: hash of what was sent}.
var _since_objectives := 0.0
var _system_rules := {}  # Client: system name -> its rules (rules_of), from the snapshot.


func _init(galaxy: Galaxy) -> void:
	_galaxy = galaxy
	name = "WorldReplicator"


## The snapshot a joining client gets: plain dictionaries, not objects (those
## can't be sent). [param factions]: the server's registry; [param zones] its
## systems, whose play-testing rules (a scenario's arena_systems,
## any_console_systems) clients need too: HUD colours read System.arena, and
## a client's systems come from the spawner as plain scenes. [param world_seed]:
## WorldState.world_seed, for what a client works out itself (currents).
static func snapshot_of(factions: FactionRegistry, zones: Zones = null, world_seed := 0) -> Dictionary:
	var rules := {}
	for system in zones.systems() if zones else []:
		var said := rules_of(system)
		if not said.is_empty():
			rules[String(system.name)] = said
	var sides := factions.to_data()
	for entry: Dictionary in sides.factions:
		# Pilot IDs, which only the server reads: they would tell a modified client
		# whose pilot is under a cover (Transponder).
		entry.erase("member_ids")
		entry.erase("leader_id")
		entry.erase("leader_player_id")
	return {"version": SNAPSHOT_VERSION, "factions": sides, "system_rules": rules,
			"seed": world_seed}


## What the snapshot says of a system: its play-testing rules, who claims it and, for hyperspace,
## which sides share a border (Hostility asks both). Empty: nothing.
static func rules_of(system: System) -> Dictionary:
	var out := {}
	if system.arena or system.players_use_any_console:
		out = {"arena": system.arena, "any_console": system.players_use_any_console}
	if system.claimed_by_id != FactionRegistry.NO_FACTION:
		out["claimed_by"] = system.claimed_by_id
	var borders := Borders.pairs(system)
	if not borders.is_empty():
		out["borders"] = borders
	return out


## True once this machine has the world to show: the server's own, or on a
## client the snapshot the server sent.
func world_ready() -> bool:
	return multiplayer.is_server() or _synced


## Server: sends [param peer] the world as it is now. Before anything that
## spawns ships there: a ship finds its faction in this copy.
func send_snapshot(peer: int) -> void:
	_receive_snapshot.rpc_id(peer, snapshot_of(_galaxy.factions, _galaxy.zones, _galaxy.state.world_seed))


## Server: the world was taken down (Galaxy.end_world): what each client was
## sent of its objectives no longer holds, so the new world's are sent whole.
func forget_world() -> void:
	_sent.clear()


## Client: a snapshot has arrived from the server it is in.
func has_snapshot() -> bool:
	return _synced


## This machine left its world (Galaxy.leave_world): the next server's
## snapshot is waited for again.
func forget_snapshot() -> void:
	_synced = false
	_system_rules = {}
	_sent.clear()


## "authority": only the server may send it, so a client can't push a world
## to other peers.
@rpc("authority", "call_remote", "reliable")
func _receive_snapshot(data: Dictionary) -> void:
	apply_snapshot(data)


## Client: replaces the local world copy with [param data] (snapshot_of).
func apply_snapshot(data: Dictionary) -> void:
	var version: int = data.get("version", 0)
	if version != SNAPSHOT_VERSION:
		Log.log(["World snapshot version ", version, " refused: this game reads ", SNAPSHOT_VERSION],
				Log.MessageType.ERROR)
		return
	_galaxy.factions = FactionRegistry.from_data(data.get("factions", {}))
	_system_rules = data.get("system_rules", {})
	_galaxy.state.world_seed = data.get("seed", 0)
	if _galaxy.zones:
		for system in _galaxy.zones.systems():
			_apply_rules(system)  # Systems that arrive later: _ready.
	_synced = true
	Log.log(["Received ", _galaxy.factions.size(), " factions from server"], Log.MessageType.INFO)
	snapshot_received.emit()


## Client: gives [param system] the rules the snapshot holds for it.
func _apply_rules(system: System) -> void:
	if multiplayer.is_server() or not _system_rules.has(String(system.name)):
		return
	var rules: Dictionary = _system_rules[String(system.name)]
	system.arena = rules.get("arena", false)
	system.players_use_any_console = rules.get("any_console", false)
	system.claimed_by_id = rules.get("claimed_by", FactionRegistry.NO_FACTION)
	system.borders.assign(rules.get("borders", []))


## Server: every client hears the score [param a] and [param b] share now. Who joins later
## has it from the snapshot; on one connection the snapshot always comes first.
func send_score(a: Faction, b: Faction, score: int) -> void:
	_receive_score.rpc(a.faction_id, b.faction_id, score)


## Client: the pair's new score, into the copy the snapshot made.
@rpc("authority", "call_remote", "reliable")
func _receive_score(a_id: int, b_id: int, score: int) -> void:
	var a := _galaxy.factions.get_by_id(a_id)
	var b := _galaxy.factions.get_by_id(b_id)
	if _synced and a and b:
		FactionScores.apply(_galaxy, a, b, score)


# Objectives ------------------------------------------------------------------

func _ready() -> void:
	if _galaxy.zones:
		_galaxy.zones.zone_added.connect(_apply_rules)
	multiplayer.peer_disconnected.connect(func(peer: int) -> void: _sent.erase(peer))


func _process(delta: float) -> void:
	if not multiplayer.has_multiplayer_peer() or not multiplayer.is_server():
		return
	_since_objectives += delta
	if _since_objectives < OBJECTIVE_INTERVAL:
		return
	_since_objectives = 0.0
	for peer in multiplayer.get_peers():
		var character := _character_of(peer)
		if character == null:
			continue  # In the join menu: no side yet.
		var updates := objective_updates_for(peer, character)
		if not updates.send.is_empty() or not updates.forget.is_empty():
			_receive_objectives.rpc_id(peer, updates.send, updates.forget)


## Server: the objectives that concern [param character]: postings open to its
## side (of patrols, its home station's only), and what it has claimed or been assigned.
func relevant_for(character: Character) -> Array[Objective]:
	var board := _galaxy.state.objectives
	var out: Array[Objective] = board.claimed_by(character.pilot_id)
	for o in board.assigned_to(character.pilot_id):
		if not o in out:
			out.append(o)
	if character.faction:
		for o in board.open_for(character.faction, _galaxy.factions, character.wing_carrier_id,
				character.cover_faction(), true):
			if not o in out and o.is_shown_to(character):
				out.append(o)
	return out


## Server: what peer [param peer] (playing [param character]) must be sent now:
## {"send": [Objective.to_data, ...] new or changed since last time,
## "forget": [id, ...] no longer relevant}. Remembers what it sent.
func objective_updates_for(peer: int, character: Character) -> Dictionary:
	var sent: Dictionary = _sent.get_or_add(peer, {})
	var send: Array[Dictionary] = []
	var now := {}
	for o in relevant_for(character):
		var data := o.to_data()
		var h := var_to_str(data).hash()
		now[o.id] = h
		if sent.get(o.id) != h:
			send.append(data)
	var forget: Array[int] = []
	for id: int in sent:
		if not now.has(id):
			forget.append(id)
	_sent[peer] = now
	return {"send": send, "forget": forget}


## Client: the server's objective updates for this player, into the mirror.
@rpc("authority", "call_remote", "reliable")
func _receive_objectives(send: Array, forget: Array) -> void:
	var mirror := _galaxy.state.objectives
	for data: Dictionary in send:
		mirror.apply(data)
	for id: int in forget:
		mirror.forget(id)
	Log.log(["Objectives: ", send.size(), " new or changed, ", forget.size(), " withdrawn"],
			Log.MessageType.INFO)
	objectives_received.emit()


## Client: asks to take objective [param id] (on a host, at once).
func request_claim(id: int) -> void:
	if multiplayer.is_server():
		claim_for_peer(multiplayer.get_unique_id(), id)
	else:
		_request_claim.rpc_id(1, id)


## Client: asks to give up objective [param id].
func request_release(id: int) -> void:
	if multiplayer.is_server():
		release_for_peer(multiplayer.get_unique_id(), id)
	else:
		_request_release.rpc_id(1, id)


@rpc("any_peer", "call_remote", "reliable")
func _request_claim(id: int) -> void:
	if not multiplayer.is_server():
		return
	var refusal := claim_for_peer(multiplayer.get_remote_sender_id(), id)
	if refusal:
		Log.log(["Claim of objective ", id, " refused for peer ", multiplayer.get_remote_sender_id(),
				": ", refusal], Log.MessageType.WARNING)


@rpc("any_peer", "call_remote", "reliable")
func _request_release(id: int) -> void:
	if multiplayer.is_server():
		release_for_peer(multiplayer.get_remote_sender_id(), id)


## Server: the player on [param peer] takes objective [param id]. Their pilot
## and side come from the connection; the board checks the rest. Returns why
## not ("" when claimed). A player holds one claim at a time, as NPCs do.
func claim_for_peer(peer: int, id: int) -> String:
	var character := _character_of(peer)
	if character == null:
		return "no character for that peer"
	var board := _galaxy.state.objectives
	if not board.claimed_by(character.pilot_id).is_empty():
		return "already holds an objective"
	var wanted := board.get_objective(id)
	if wanted and wanted.type == Objective.Type.WING_MISSION:  # Leading or joining a wing: its own rules.
		if not _galaxy.led_wings.missions.is_for(character, wanted):
			return "no objective %d" % id  # As for one that isn't there, and as silent: another side's.
		var why := _galaxy.led_wings.missions.take(character, wanted)
		if why:
			ShipLaunch.tell(character.current_ship, character, "No mission: " + why)
		return why
	if wanted and not wanted.rank_allows(character):
		return "your rank is too low"
	if wanted and PatrolShifts.waits_for_docking(wanted) and _galaxy.patrol_shifts.must_dock(character):
		return "dock before you take another patrol"
	var refusal := board.claim(id, character.pilot_id, character.faction, _galaxy.factions,
			character.wing_carrier_id, true)
	if not refusal:
		Log.log([character.name, " took ", board.get_objective(id)], Log.MessageType.INFO)
	return refusal


## Server: the player on [param peer] gives up objective [param id].
func release_for_peer(peer: int, id: int) -> void:
	var character := _character_of(peer)
	if character == null:
		return
	var held := _galaxy.state.objectives.get_objective(id)
	if held and held.type == Objective.Type.WING_MISSION and character.pilot_id in held.claims:
		_galaxy.led_wings.missions.drop(character, held)
	else:
		_galaxy.state.objectives.release(id, character.pilot_id)


## Server: the living character of the player on [param peer], or null.
func _character_of(peer: int) -> Character:
	var player: Player = _galaxy.get_node("Players").find_player_by_netid(peer)
	return _galaxy.zones.player_character(player.player_id) if player else null
