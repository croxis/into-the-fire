class_name CrewConsoles
extends RefCounted
## Server: NPC crew taking the consoles aboard their ship (consoles slice 1,
## owner 2026-11-29: "priority, commander can override"). Once a second per
## ship (System's crew timer):
##
## 1. A commander's order first: an NPC assigned a MAN_CONSOLE objective goes
##    to that console, moving aside an NPC sitting there on no such order.
## 2. Then every free seat, highest Console.priority first, goes to the
##    available crew who qualify (Console.refusal), lowest rank first, so
##    officers stay free for the consoles only they may take.
##
## Available crew: NPCs aboard with no console and no other objective (a pilot
## waiting to launch keeps its claim, and today launches only as a passenger).
## An NPC a player displaced is available again, so it moves on next time.


## Server: seats [param ship]'s crew as above. [param board]: the world's
## objectives (for commanders' orders); null for none.
static func fill(ship: Ship, board: ObjectiveBoard) -> void:
	var consoles := consoles_of(ship)
	if consoles.is_empty():
		return
	if board:
		_follow_orders(ship, board)
	consoles.sort_custom(func(a: Console, b: Console) -> bool: return a.priority > b.priority)
	var waiting := available_crew(ship, board)  # Once per pass: seated ones drop out below.
	for console in consoles:
		if not console.npc_fill:
			continue
		while not console.is_full() and not waiting.is_empty():
			var best: Character = null
			for c in waiting:
				if console.refusal(c) == "" and (best == null or c.rank < best.rank):
					best = c
			if best == null or console.take(best) != "":
				break
			waiting.erase(best)
			Log.log([best.name, " takes ", console.name, " on ", ship.name], Log.MessageType.INFO)


## Server: [param issuer_id] orders [param character] to [param console] (a
## standing MAN_CONSOLE assignment, replacing any earlier one). Returns it.
static func order_to(board: ObjectiveBoard, issuer_id: int, character: Character,
		console: Console) -> Objective:
	if character.is_player():
		return null  # Players get console orders with the commander UI, later.
	var ship := console.ship()
	for o in board.assigned_to(character.pilot_id):
		if o.type == Objective.Type.MAN_CONSOLE:
			board.cancel(o.id)
	return board.assign(Objective.Type.MAN_CONSOLE, issuer_id, character.pilot_id, character.faction_id,
			{"ship_id": ship.ship_id, "console": String(ship.get_path_to(console)),
				# A ready room is somewhere to wait, not a duty: it doesn't stop a pilot flying.
				"hangar": console.get_capability(HangarCapability) != null},
			"Man %s" % console.name)


## The consoles aboard [param ship] (its Consoles node's), in scene order.
static func consoles_of(ship: Ship) -> Array[Console]:
	var out: Array[Console] = []
	var node := ship.get_node_or_null("Consoles")
	if node:
		for c in node.get_children():
			if c is Console:
				out.append(c)
	return out


## The NPCs aboard [param ship] free to take a console: no console, no
## objective but a MAN_CONSOLE order, and not a fighter pilot of an air group or a trading company's.
static func available_crew(ship: Ship, board: ObjectiveBoard) -> Array[Character]:
	var out: Array[Character] = []
	for c in ship.get_crew():
		if c.is_player() or c.is_queued_for_deletion() or c.current_console != null:
			continue
		if c.wing_carrier_id != 0:
			continue  # A fighter pilot of an air group flies, never mans a console (Hyperion's helm).
		if c.faction and c.faction.is_company():
			continue  # A guest at its base, there to trade (CompanyTrade).
		if board and _busy(c, board):
			continue
		out.append(c)
	return out


## Whether [param c] holds an objective other than a MAN_CONSOLE order.
static func _busy(c: Character, board: ObjectiveBoard) -> bool:
	for o in board.claimed_by(c.pilot_id) + board.assigned_to(c.pilot_id):
		if o.type != Objective.Type.MAN_CONSOLE:
			return true
	return false


## Each NPC aboard [param ship] ordered to a console of it goes there.
static func _follow_orders(ship: Ship, board: ObjectiveBoard) -> void:
	for c in ship.get_crew():
		if c.is_player() or c.is_queued_for_deletion():
			continue
		var console := _ordered_console(c, ship, board)
		if console == null or c.current_console == console or console.refusal(c) != "":
			continue
		if console.is_full():
			var making_room := _unordered_npc_at(console, ship, board)
			if making_room == null:
				continue  # Players, or crew ordered there too: the order waits.
			console.vacate(making_room)
		if c.current_console:
			c.current_console.vacate(c)
		if console.occupy(c):
			Log.log([c.name, " mans ", console.name, " on ", ship.name, " (ordered)"], Log.MessageType.INFO)


## The console of [param ship] that [param c] has been ordered to, or null.
static func _ordered_console(c: Character, ship: Ship, board: ObjectiveBoard) -> Console:
	for o in board.assigned_to(c.pilot_id):
		if o.type == Objective.Type.MAN_CONSOLE and o.params.get("ship_id") == ship.ship_id:
			return ship.get_node_or_null(NodePath(o.params.get("console", ""))) as Console
	return null


## An NPC at [param console] with no order to be there, last seated first.
static func _unordered_npc_at(console: Console, ship: Ship, board: ObjectiveBoard) -> Character:
	for i in range(console.occupants.size() - 1, -1, -1):
		var o: Character = console.occupants[i]
		if not o.is_player() and _ordered_console(o, ship, board) != console:
			return o
	return null
