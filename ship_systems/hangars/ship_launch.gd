class_name ShipLaunch
extends RefCounted
## Server: launching a character, player or NPC, from a carrier (a capital
## ship or station) in a new fighter. Functions only, no
## state: the carrier's ShipCrew.request_launch calls request.

## launch's answer when every launch bay is busy: a player then waits for one
## (DeckControl.queue_launch).
const NO_FREE_BAY := "no free launch bay"
## choose_craft: no stored ship an NPC pilot may fly its orders in. No ship has this ID.
const NO_FIGHTER := -1


## [param sender] asked [param carrier] to launch them, in the stored ship
## [param craft_id] (0: the first they may take). The peer comes from the
## connection, never from arguments, so nobody can launch someone else (or an
## NPC) by sending their ID; the craft ID is only a choice, checked against
## what the carrier holds and the rules (AccessRules) here and again when a
## queued launch goes.
static func request(carrier: Ship, sender: int, craft_id := 0) -> void:
	var galaxy := carrier.galaxy
	var player: Player = galaxy.get_node("Players").find_player_by_netid(sender)
	if player == null:
		Log.log(["Launch refused for peer ", sender, ": not logged in"], Log.MessageType.WARNING)
		return
	var refusal := launch_player(carrier, player.player_id, galaxy.ids, craft_id)
	if refusal:
		Log.log(["Launch refused for ", player.name, " from ", carrier.name, ": ", refusal],
				Log.MessageType.WARNING)
		tell(carrier, galaxy.zones.player_character(player.player_id), "Launch refused: " + in_words(refusal))
		return
	var who := galaxy.zones.player_character(player.player_id)
	if who and who.current_ship == carrier:  # Not launched yet.
		tell(carrier, who, carrier.deck.launch_wait(who))


## [param why] a launch was refused (launch_player, AccessRules), as the player reads it.
static func in_words(why: String) -> String:
	match why:
		"not in the ready room":
			return "you must be in the ready room"
		"no such ship aboard":
			return "that ship is no longer aboard. Pick another"
		"no craft in the hangar":
			return "there are no ships in the hangar"
		"no launch bays":
			return "there are no launch bays here"
		"not yours":
			return "that ship isn't yours"
		"not assigned to you":
			return "that ship isn't assigned to you"
		"assigned to another pilot":
			return "that ship is assigned to another pilot"
		"reserved for a pilot about to launch":
			return "that ship is reserved for a pilot about to launch. Pick another"
		"its mod is gone":
			return "that kind of ship isn't in this game any more"
	if why.begins_with("needs rank "):
		return "that ship %s" % why
	return why


## Tells [param who] (a player aboard [param carrier]) [param text] by comms
## (its HUD's CommsReplyLabel): why a launch was refused, such as a picked
## ship that someone else took first (their list then refreshes).
static func tell(carrier: Ship, who: Character, text: String) -> void:
	if who and who.current_ship == carrier:
		carrier.tell_player(who, carrier.comms._receive_comms_reply, text)


## Launches player [param player_id]'s character from [param carrier] in the
## stored ship [param craft_id] (0: the first they may take). Returns why not
## ("" when launched or waiting for a bay). A ship they may not take is refused
## before it waits.
static func launch_player(carrier: Ship, player_id: int, ids: WorldIds, craft_id := 0) -> String:
	for c in carrier.get_crew():
		if c._player_pilot_id == player_id and c.is_player():
			# A carrier with a ready room launches players from it (consoles
			# slice 1: the Launch button became that console).
			var room := carrier.ready_room()
			if room and c.current_console != room:
				return "not in the ready room"
			var none := AssignedFighter.ensure(carrier, c)
			var picked := pick_craft(carrier, c, craft_id)
			if picked.has("why"):
				return none if none and craft_id == 0 else String(picked.why)
			if carrier.deck.launch_needs_approval():
				return _wait(carrier, c, craft_id)  # The deck controller decides (ships wait to dock).
			var why := launch(carrier, c, ids, craft_id)
			if why == NO_FREE_BAY:
				return _wait(carrier, c, craft_id)  # Goes when a bay is free (deck control).
			return why
	return "not aboard"


## Player [param c] waits to launch (DeckControl.queue_launch): "", or why they may not.
static func _wait(carrier: Ship, c: Character, craft_id: int) -> String:
	var denied := carrier.deck.launch_denial(c)
	if denied == "":
		carrier.deck.queue_launch(c, craft_id)
	return denied


## Launches [param passenger] (a player or an NPC aboard [param carrier]) in a
## fighter, seated at its controls: one kept in the carrier's hangars
## (ShipStorage, hangars #44), the same ship that docked, or a new one of
## launch_ship_id from a carrier with no hangar. [param craft_id] picks the
## stored ship (0: the first [param passenger] may take, pick_craft). Returns
## why not ("" when launched). Everything is checked before anything is
## built, access too (AccessRules), so a queued launch is checked again here.
static func launch(carrier: Ship, passenger: Character, ids: WorldIds, craft_id := 0) -> String:
	if passenger == null or passenger.is_queued_for_deletion() or not passenger in carrier.get_crew():
		return "not aboard"
	if not carrier.has_launch_bays():
		return "no launch bays"
	var craft := pick_craft(carrier, passenger, craft_id)
	if craft.has("why"):
		return craft.why
	var hangar := craft.get("hangar") as ShipStorage
	var record := craft.get("record") as ObjectRecord
	# The craft first: each hangar launches from its own bays (#47).
	var spawn := carrier.find_free_spawner(hangar)
	if spawn.is_empty():
		return NO_FREE_BAY
	# Before _build sets its faction: a stocked ship's owner is its carrier's side.
	var ownership := (hangar.ownership_of(record) if record
			else ShipOwnership.for_faction(carrier.faction_id)).copy()
	if ownership.home_id == 0 and hangar and _carriers_side(carrier, ownership):
		ownership.home_id = carrier.ship_id  # Based where it first flew from; a visitor's isn't.
	if record:
		CargoPayers.clear_for(carrier, record, passenger)  # Somebody else's cargo doesn't go with them.
	var new_ship := _build(carrier, record, passenger.faction_id, ids)
	if new_ship == null:
		var id: StringName = record.content_id if record else carrier.launch_ship_id
		Log.log(["Cannot launch ", id, " from ", carrier.name], Log.MessageType.ERROR)
		return "no craft to launch"
	new_ship.ownership = ownership
	if record:
		hangar.take(record)
	if hangar:
		hangar.launched(new_ship)  # Its space is kept while it is out.

	Log.log(["Launching ", passenger.name, " from ", carrier.name], Log.MessageType.QUESTION)
	new_ship.is_spawning = true
	new_ship.global_transform.origin = spawn[1]
	spawn[0].spawn_ship(new_ship)
	var seen := Transponder.left(new_ship, carrier)
	# Show it to clients now (N5a2): not as it entered the world, since its spawn
	# goes with its place at that moment, and not after the pilot leaves the
	# carrier, since a player between ships has no character and knows nothing.
	# The cockpit's RPCs below need the pilot's client to have it.
	if carrier.galaxy:
		carrier.galaxy.fog.refresh()
	var old_pilot: Character = carrier.get_node("Crew").remove_passenger(passenger)
	var pilot: Character = new_ship.get_node("CrewMultiplayerSpawner").spawn(old_pilot.serialize())
	var cockpit := helm_console(new_ship)
	if cockpit:
		cockpit.occupy(pilot)
	pilot.tell_launched(carrier)  # Their own machine's flight assist (LaunchAssist).
	old_pilot.queue_free()
	# A bay that turns waits for a clear way out (Babylon 5's cobra bays).
	var held: float = spawn[0].held_seconds if &"held_seconds" in spawn[0] else 0.0
	var news := PackedStringArray([seen] if seen else [])
	if held >= 1.0:
		news.append("Launch held: the station's frame is in the way, %d s" % ceili(held))
	if news:
		new_ship.comms.tell("\n".join(news))  # Together: a second answer replaces the first.
	if carrier.galaxy:
		EscortRequest.remind(carrier.galaxy, new_ship)
		carrier.galaxy.saver.note(pilot, &"launch", carrier)  # Players only (#41).
		carrier.galaxy.happenings.ship_launched.emit(new_ship.ship_id, carrier.ship_id)
	if pilot.is_player():
		carrier.crew.hide_passenger_hud(pilot.multiplayer_id)
	_finish(carrier.get_tree(), new_ship, pilot, held)
	return ""


## Whether [param ownership] is of [param carrier]'s side: a faction ship of
## its top-level faction (a visitor's ship isn't, nor a private one).
static func _carriers_side(carrier: Ship, ownership: ShipOwnership) -> bool:
	if ownership.is_private() or carrier.faction == null or carrier.factions == null:
		return false
	var owner := carrier.factions.get_by_id(ownership.owner_faction_id) as Faction
	return owner != null and owner.top_faction == carrier.faction.top_faction


## Where [param ship]'s pilot sits as it launches: its Cockpit (a fighter),
## else its first console with a helm (a shuttle's ConsoleHelm); null for none.
static func helm_console(ship: Ship) -> Console:
	var cockpit := ship.get_node_or_null("Consoles/Cockpit") as Console
	if cockpit:
		return cockpit
	for console in ship.get_node("Consoles").get_children():
		if console is Console and (console as Console).get_capability(HelmCapability):
			return console
	return null


## What [param carrier] launches for [param passenger]: {"hangar":
## ShipStorage, "record": ObjectRecord} for a kept ship: the one with ID
## [param craft_id], or for 0 a military player's own fighter (_is_their_fighter), else the oldest they may take
## (more time for the others to be repaired, #48); {"hangar": ShipStorage} for a new
## launch_ship_id from that hangar in an arena with none left they may take
## (RespawnRules.unlimited_craft: past its room, at once); {} for a new
## launch_ship_id from a carrier with no hangar; or {"why": String} when nothing can launch: no such ship
## aboard, none at all (an empty hangar launches nothing: its losses are
## replaced, HangarUpkeep), or one they may not take (AccessRules). The
## no-hangar launch checks no access, as before.
static func pick_craft(carrier: Ship, passenger: Character, craft_id := 0) -> Dictionary:
	var hangars := ShipStorage.all_of(carrier)
	if hangars.is_empty():
		return {} if craft_id == 0 else {"why": "no such ship aboard"}
	var refused := ""
	var first := {}
	var reserve := LaunchReserve.new(carrier, passenger)
	for hangar in hangars:
		for record in hangar.stored():
			if craft_id != 0 and record.object_id != craft_id:
				continue
			var why := craft_refusal(hangar, record, passenger, reserve)
			if craft_id != 0:
				return {"why": why} if why else {"hangar": hangar, "record": record}
			if why:
				refused = why
			elif _is_their_fighter(hangar, record, passenger):
				return {"hangar": hangar, "record": record}
			elif first.is_empty():
				first = {"hangar": hangar, "record": record}
	if first:
		return first
	if craft_id != 0:
		return {"why": "no such ship aboard"}
	var fresh := _arena_hangar(carrier)
	if fresh:
		return {"hangar": fresh}  # An arena: a new one, at once (unlimited_craft); access unchecked.
	if refused:
		return {"why": "no ship you may take (%s)" % refused}
	return {"why": "no craft in the hangar"}


## Why [param who] may not take [param record]'s ship from [param hangar], or
## "" when they may (AccessRules, with its type's rank: min_rank_for). [param reserve]: who else
## is about to launch there, when asking about many; null: worked out here if it matters.
static func craft_refusal(hangar: ShipStorage, record: ObjectRecord, who: Character,
		reserve: LaunchReserve = null) -> String:
	if not Content.registry.has(record.content_id):
		return "its mod is gone"  # Kept, never launched.
	return AccessRules.refusal(who, hangar.ownership_of(record), min_rank_for(record.content_id),
			func() -> bool: return (reserve if reserve else LaunchReserve.new(hangar.object as Ship, who)).holds(record))


## The rank a ship of [param content_id] asks of a pilot when nobody is
## assigned to it: its scene's Ship.min_pilot_rank (0 unless set). The
## owner's rule is unconfirmed (Q9: a rank per ship type, Starfuries the
## lowest): change it here.
static func min_rank_for(content_id: StringName) -> int:
	return int(Content.registry.scene_property(content_id, &"min_pilot_rank", 0))


## Whether [param record] is the fighter [param who], in a military, is assigned: what they
## launch in unless they pick another. Not a shuttle their faction bought for them (ShipSales).
static func _is_their_fighter(hangar: ShipStorage, record: ObjectRecord, who: Character) -> bool:
	return AssignedFighter.applies_to(who) and hangar.ownership_of(record).assigned_pilot_id == who.pilot_id \
			and not StoredHold.is_cargo_ship(record)


## The stored ships of [param carrier] that [param who] may take, a military player's own
## fighter first (what Launch takes when nothing is picked), then oldest first, as
## plain rows for their client's picker (HangarCapability):
## {id, content_id, condition (hull, 0 to 1), hangar (the one it launches
## from, as players read it: ShipStorage.display_name)}, and yours on a ship of their own,
## or assigned on one assigned to them. A carrier with no
## hangar, or an arena's with none they may take, has one row of ID 0: "a new one".
## Stocked ships are numbered from [param ids] first, so each has an ID to pick.
static func choices_for(carrier: Ship, who: Character, ids: WorldIds) -> Array[Dictionary]:
	ShipStorage.number_stored([carrier] as Array[SpaceObject], ids)
	var out: Array[Dictionary] = []
	var hangars := ShipStorage.all_of(carrier)
	var reserve := LaunchReserve.new(carrier, who)
	var theirs := 0
	for hangar in hangars:
		for record in hangar.stored():
			if craft_refusal(hangar, record, who, reserve) == "":
				var row := {"id": record.object_id, "content_id": String(record.content_id),
						"condition": condition_of(record), "hangar": hangar.display_name()}
				if record.ownership and record.ownership.owned_by(who):
					row["yours"] = true
				elif record.ownership and record.ownership.assigned_pilot_id == who.pilot_id:
					row["assigned"] = true
				if _is_their_fighter(hangar, record, who):
					out.insert(theirs, row)
					theirs += 1
				else:
					out.append(row)
	if hangars.is_empty() or (out.is_empty() and _arena_hangar(carrier) != null):
		out.append({"id": 0, "content_id": String(carrier.launch_ship_id), "condition": 1.0, "hangar": ""})
	return out


## The hangar of [param carrier] an arena launches a new launch_ship_id from
## (RespawnRules.unlimited_craft): the first that takes it; null outside an
## arena, or when none does.
static func _arena_hangar(carrier: Ship) -> ShipStorage:
	if not RespawnRules.unlimited_for(carrier):
		return null
	for hangar in ShipStorage.all_of(carrier):
		if hangar.takes_id(carrier.launch_ship_id):
			return hangar
	return null


## The stored ship of [param carrier] that [param who] (an NPC pilot: its
## LimboAI task asks, LaunchForObjective) takes: the oldest it may, by the
## rules a player's pick is checked by, but never a cargo ship: a Starfury that has
## flown docks behind the shuttles in the list. 0 where a new one is launched (no
## hangar, or an arena's with none left), NO_FIGHTER when there is none.
static func choose_craft(carrier: Ship, who: Character) -> int:
	var hangars := ShipStorage.all_of(carrier)
	for hangar in hangars:
		for record in hangar.stored():
			if craft_refusal(hangar, record, who) != "" or StoredHold.is_cargo_ship(record):
				continue
			if record.object_id == 0:
				record.object_id = carrier.galaxy.ids.next_ship()  # Stocked, never flown: 0 would launch any.
			return record.object_id
	return 0 if hangars.is_empty() or _arena_hangar(carrier) else NO_FIGHTER


## [param record]'s hull, 0 to 1 of its type's max_health (1: never hurt).
static func condition_of(record: ObjectRecord) -> float:
	if record.health == null or record.health.hull < 0:
		return 1.0
	var full := int(Content.registry.scene_property(record.content_id, &"max_health", 100))
	return clampf(float(record.health.hull) / maxf(full, 1.0), 0.0, 1.0)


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
	record.faction_id = faction_id  # The side it flies for is its pilot's; who owns it is ownership (#46).
	if record.object_id == 0:
		record.object_id = ids.next_ship()
	return WorldSpawner.spawn(record, system, Content.registry, carrier.factions,
			carrier.multiplayer.get_unique_id()) as Ship


## The launched craft is clear of the bay a moment after the [param held] seconds
## its bay keeps it.
static func _finish(tree: SceneTree, new_ship: Ship, pilot: Character, held: float) -> void:
	await tree.create_timer(2.0 + held, false).timeout  # Stops while the game is paused (EmptyPause).
	if not is_instance_valid(new_ship):
		return
	new_ship.is_spawning = false
	for c in new_ship.get_node("Consoles").get_children():
		if c is Console:
			var helm := (c as Console).get_capability(HelmCapability) as HelmCapability
			if helm:
				helm.launch_completed()
	Log.log(["Spawn complete for ", pilot], Log.MessageType.SUCCESS)
