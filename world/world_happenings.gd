class_name WorldHappenings
extends Node
## Server: tells whoever listens what happens in this world (story events, #120):
## a child of Galaxy (Galaxy.happenings), so each world has its own. The code where
## a thing happens emits its signal, once. Never emitted on a client.
##
## Signals pass IDs, not nodes: a small ship's node is freed when it docks, but its
## ship_id lives on. They tell the truth, also about ships under a hacked transponder
## (Transponder): a listener that tells players must ask what they may know.
##
## Nothing is announced for what a world starts with, or for ships taken out with it
## (Galaxy.end_world). Not saved: a listener that must not miss anything looks at the
## world as it is now, and takes a signal only as a reason to look again.

## Ship or station [param ship_id], of [param faction_id], was destroyed. Not one that
## docked or jumped, nor one kept at hull 0 (SpaceObject.hull_lost). Ships in
## its hangars are lost with it, without a signal of their own.
signal ship_destroyed(ship_id: int, faction_id: int)
## A shot hit [param ship_id], on any side, neutrals and its own included, whether or not it
## did damage: one signal a hit. Who fired, as they were when they did:
## [param attacker_id], their ship (0: not known), [param attacker_faction_id], and
## [param player_id] (0: an NPC). Comes before ship_destroyed if it is the last.
signal ship_attacked(ship_id: int, attacker_id: int, attacker_faction_id: int, player_id: int)
## [param ship_id] docked with [param carrier_id], a station or a carrier: brought aboard, or a
## capital ship held at a dock. Not one that was docked already when the world was built.
signal ship_docked(ship_id: int, carrier_id: int)
## [param ship_id] was launched from [param carrier_id], or a capital ship began to leave its dock
## there. Not one set free because its station was destroyed: ship_destroyed tells of that.
signal ship_launched(ship_id: int, carrier_id: int)
## [param ship_id] came into the system named [param system_name] (hyperspace is one too):
## it jumped, or is new and came in a wave (WaveDirector) or on schedule (ShipArrivals).
## A launch is not an arrival.
signal ship_arrived(ship_id: int, system_name: String)
## Jump gate [param gate_id]'s vortex began to open: ENTRY into hyperspace, EXIT out of it.
## Not a ship's own jump engine, nor a loaded gate that was open when the world was saved.
signal gate_opened(gate_id: int, direction: JumpVortex.Direction)
## Objective [param objective_id] is over ([param state]: completed, cancelled or expired) and
## has left the board (ObjectiveBoard).
signal objective_closed(objective_id: int, state: Objective.State)

## The score two factions share went from [param before] to [param now] (FactionScores.change_to),
## the lower ID first. One signal for the pair it was set on: it also covers the factions below
## both that have none of their own.
signal standing_changed(faction_id: int, other_id: int, before: int, now: int)


func _init() -> void:
	name = "WorldHappenings"


## A ship was destroyed (SpaceObject.destroyed; Ship connects it).
func on_ship_destroyed(ship: SpaceObject) -> void:
	ship_destroyed.emit(ship.ship_id, ship.faction_id)
