class_name CommanderIntercept
extends RefCounted
## Server: a commander's intercepts, without nodes of its own
## (PostInterceptObjectives calls this). For each hostile contact its faction
## remembers (ThreatAssessment, Faction.contact_memory) in its ship's system and
## within its patrol radius, it keeps one INTERCEPT posting: fly to where the
## contact was last seen. The posting follows the memory (its position moves when
## the contact is seen somewhere new) and is called off once the contact is
## forgotten or out of the radius; its pilots then rejoin the commander's patrol
## if it has room, else go home with DOCK orders (CommanderPatrol.recall).
##
## Every intercept is posted; which NPCs take one on their own is limited by
## their doctrine's intercept_range (CrewOrders.can_do), so a contact far from
## every pilot waits for a player.
##
## Only the last known position is used, never the contact's real one: the side
## knows only what its sensors saw (fog of war). It is kept beside the body there
## ("body" and "position", ThreatAssessment.place_of), so it goes where that
## place goes (issue 54). No firing yet: pilots fly there
## and hold.

## How far a remembered position must move from its body before the posting follows it, in
## metres (so a contact drifting a little doesn't resend it every second).
const FOLLOW_DISTANCE := 250.0


## Keeps one INTERCEPT posting by [param issuer_id] with [param slots_each]
## slots for each hostile contact remembered within [param radius] metres of
## [param anchor]; 0 slots calls them all off. Returns the postings kept.
static func keep_intercepts_posted(board: ObjectiveBoard, issuer_id: int, anchor: Ship,
		slots_each: int, radius: float) -> Array[Objective]:
	var kept: Array[Objective] = []
	var side := anchor.faction
	var system := System.find_for(anchor)
	var postings := _postings_of(board, issuer_id, anchor)  # contact ship ID -> Objective
	if side != null and system != null and slots_each > 0:
		var memory := side.contact_memory
		for contact_id: int in memory:
			var seen: Dictionary = memory[contact_id]
			if seen.get("system", "") != String(system.name):
				continue
			var at := ThreatAssessment.place_of(system, seen)
			if at.distance_to(anchor.global_position) > radius:
				continue
			var body: StringName = seen.get("body", &"")
			var offset: Vector3 = seen["position"]
			var posting: Objective = postings.get(contact_id)
			if posting == null:
				posting = board.post(Objective.Type.INTERCEPT, issuer_id, anchor.faction_id, slots_each, {
					"position": offset,
					"body": body,
					"contact_ship_id": contact_id,
					"anchor_ship_id": anchor.ship_id,
					"system": String(system.name),
				}, "Intercept a hostile contact %.1f km from %s" % [
					at.distance_to(anchor.global_position) / 1000.0, anchor.name])
				Log.log([anchor.name, " posted ", posting, ": ", posting.description], Log.MessageType.INFO)
			else:
				postings.erase(contact_id)
				if posting.params.get("body", &"") != body \
						or (posting.params["position"] as Vector3).distance_to(offset) > FOLLOW_DISTANCE:
					board.set_params(posting.id, {"position": offset, "body": body})
			kept.append(posting)
	for stale: Objective in postings.values():
		_stand_down(board, issuer_id, anchor, stale)
		board.cancel(stale.id)
		Log.log([anchor.name, " calls off ", stale], Log.MessageType.INFO)
	return kept


## [param posting]'s pilots go back on [param issuer_id]'s patrol round
## [param anchor] while it has a slot open (most broke off it to intercept);
## the rest are sent home (CommanderPatrol.recall).
static func _stand_down(board: ObjectiveBoard, issuer_id: int, anchor: Ship, posting: Objective) -> void:
	var galaxy := Galaxy.find_for(anchor)
	var patrol := CommanderPatrol.posting_of(board, issuer_id, anchor)
	if galaxy != null and patrol != null:
		for id: int in posting.claims.duplicate():
			var pilot := galaxy.zones.character_by_pilot_id(id)
			if pilot == null or patrol.open_slots() == 0:
				continue
			board.release(posting.id, id)
			if board.claim(patrol.id, id, pilot.faction, galaxy.factions, pilot.wing_carrier_id) == "":
				Log.log([pilot.name, " back on ", patrol], Log.MessageType.INFO)
			else:
				board.claim(posting.id, id, pilot.faction, galaxy.factions, pilot.wing_carrier_id)  # Not taken: recall it below.
	CommanderPatrol.recall(board, issuer_id, anchor, posting, posting.claims.size())


## [param issuer_id]'s intercepts from [param anchor] not over yet, by contact.
static func _postings_of(board: ObjectiveBoard, issuer_id: int, anchor: Ship) -> Dictionary:
	var out := {}
	for o in board.issued_by(issuer_id):
		if o.type == Objective.Type.INTERCEPT and o.params.get("anchor_ship_id") == anchor.ship_id:
			out[o.params.get("contact_ship_id", 0)] = o
	return out
