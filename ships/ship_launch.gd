class_name ShipLaunch
extends RefCounted
## Server: launching a character, player or NPC, from a carrier (a capital
## ship or station) in a new fighter. Functions only, no state: the carrier's request_launch RPC (it
## stays on Ship: Godot routes RPCs by node path) calls request.

## launch's answer when every launch bay is busy: a player then waits for one
## (DeckControl.queue_launch).
const NO_FREE_BAY := "no free launch bay"


## [param sender] asked [param carrier] to launch them. The peer comes from the
## connection, never from arguments, so nobody can launch someone else (or an
## NPC) by sending their ID.
static func request(carrier: Ship, sender: int) -> void:
	var galaxy := carrier.galaxy
	var player: Player = galaxy.get_node("Players").find_player_by_netid(sender)
	if player == null:
		Log.log(["Launch refused for peer ", sender, ": not logged in"], Log.MessageType.WARNING)
		return
	var refusal := launch_player(carrier, player.player_id, galaxy.ids)
	if refusal:
		Log.log(["Launch refused for ", player.name, " from ", carrier.name, ": ", refusal],
				Log.MessageType.WARNING)


## Launches player [param player_id]'s character from [param carrier] in a new
## fighter. Returns why not ("" when launched).
static func launch_player(carrier: Ship, player_id: int, ids: WorldIds) -> String:
	for c in carrier.get_crew():
		if c._player_pilot_id == player_id and c.is_player():
			# A carrier with a ready room launches players from it (consoles
			# slice 1: the Launch button became that console).
			var room := carrier.ready_room()
			if room and c.current_console != room:
				return "not in the ready room"
			if carrier.deck.launch_needs_approval():
				carrier.deck.queue_launch(c)  # The deck controller decides (ships wait to dock).
				return ""
			var why := launch(carrier, c, ids)
			if why == NO_FREE_BAY:
				carrier.deck.queue_launch(c)  # Goes when a bay is free (deck control).
				return ""
			return why
	return "not aboard"


## Launches [param passenger] (a player or an NPC aboard [param carrier]) in a
## fighter, seated at its controls: one kept in the carrier's hangars
## (ShipStorage, hangars #44), the same ship that docked, or a new one of
## launch_ship_id from a carrier with no hangar. Returns why not ("" when
## launched). Everything is checked before anything is built.
static func launch(carrier: Ship, passenger: Character, ids: WorldIds) -> String:
	if passenger == null or passenger.is_queued_for_deletion() or not passenger in carrier.get_crew():
		return "not aboard"
	if not carrier.has_launch_bays():
		return "no launch bays"
	var spawn := carrier.find_free_spawner()
	if spawn.is_empty():
		return NO_FREE_BAY
	var craft: Variant = pick_craft(carrier)
	if craft == null:
		return "no craft in the hangar"
	var hangar := (craft as Dictionary).get("hangar") as ShipStorage
	var record := (craft as Dictionary).get("record") as ObjectRecord
	var new_ship := _build(carrier, record, passenger.faction_id, ids)
	if new_ship == null:
		var id: StringName = record.content_id if record else carrier.launch_ship_id
		Log.log(["Cannot launch ", id, " from ", carrier.name], Log.MessageType.ERROR)
		return "no craft to launch"
	if record:
		hangar.take(record)
	if hangar:
		hangar.launched(new_ship)  # Its space is kept while it is out.

	Log.log(["Launching ", passenger.name, " from ", carrier.name], Log.MessageType.QUESTION)
	new_ship.is_spawning = true
	new_ship.global_transform.origin = spawn[1]
	spawn[0].spawn_ship(new_ship)
	# Show it to clients now (N5a2): not as it entered the world, since its spawn
	# goes with its place at that moment, and not after the pilot leaves the
	# carrier, since a player between ships has no character and knows nothing.
	# The cockpit's RPCs below need the pilot's client to have it.
	if carrier.galaxy:
		carrier.galaxy.fog.refresh()
	var old_pilot: Character = carrier.get_node("Crew").remove_passenger(passenger)
	var pilot: Character = new_ship.get_node("CrewMultiplayerSpawner").spawn(old_pilot.serialize())
	#TODO: Genealize this to a multicrew craft
	var cockpit: Console = new_ship.get_node("Consoles/Cockpit") as Console
	cockpit.occupy(pilot)
	old_pilot.queue_free()
	if carrier.galaxy:
		carrier.galaxy.saver.note(pilot, &"launch", carrier)  # Players only (#41).
	if pilot.is_player():
		carrier.disable_capital_ui.rpc_id(pilot.multiplayer_id)
	_finish(carrier.get_tree(), new_ship, pilot)
	return ""


## What [param carrier] launches next: {"hangar": ShipStorage, "record":
## ObjectRecord} for a kept ship, the oldest first (more time to be repaired,
## #48); {"hangar": ShipStorage} for a new launch_ship_id when its hangars are
## empty but one has room for it (a stopgap until replacements, #48); {} for a
## new one from a carrier with no hangar; or null when nothing can launch.
## Slice 3 (#46) lets the pilot pick.
static func pick_craft(carrier: Ship) -> Variant:
	var hangars := ShipStorage.all_of(carrier)
	if hangars.is_empty():
		return {}
	for hangar in hangars:
		if not hangar.stored().is_empty():
			return {"hangar": hangar, "record": hangar.stored()[0]}
	for hangar in hangars:
		if hangar.takes_id(carrier.launch_ship_id) and hangar.has_room():
			return {"hangar": hangar}
	return null


## [param record]'s ship (a new launch_ship_id for none), in [param carrier]'s
## system, of [param faction_id] (before it is shown: the pilot knows it through
## their side), or null when it can't be built. A new ship, or a stocked one
## flying for the first time, gets its ID from [param ids].
static func _build(carrier: Ship, record: ObjectRecord, faction_id: int, ids: WorldIds) -> Ship:
	var system := carrier.get_current_system()
	if record == null:
		var fresh := Content.instantiate(carrier.launch_ship_id) as Ship
		if fresh:
			fresh.ship_id = ids.next_ship()
			system.add_ship(fresh)
			fresh.faction_id = faction_id
		return fresh
	if not Content.registry.has(record.content_id):
		return null  # Its mod is gone: kept, not launched.
	record.faction_id = faction_id  # Ownership waits for #46: the pilot's side flies it, as before.
	if record.object_id == 0:
		record.object_id = ids.next_ship()
	return WorldSpawner.spawn(record, system, Content.registry, carrier.factions,
			carrier.multiplayer.get_unique_id()) as Ship


## The launched craft is clear of the bay after a moment.
static func _finish(tree: SceneTree, new_ship: Ship, pilot: Character) -> void:
	await tree.create_timer(2.0, false).timeout  # Stops while the game is paused (EmptyPause).
	if not is_instance_valid(new_ship):
		return
	new_ship.is_spawning = false
	for c in new_ship.get_node("Consoles").get_children():
		if c is Console:
			var helm := (c as Console).get_capability(HelmCapability) as HelmCapability
			if helm:
				helm.launch_completed()
	Log.log(["Spawn complete for ", pilot], Log.MessageType.SUCCESS)
