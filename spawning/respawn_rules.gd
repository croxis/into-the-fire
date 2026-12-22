class_name RespawnRules
extends Resource
## What happens to a crew when their ship is destroyed: a server's death rules
## (SpawnService.rules). Today's only rule respawns them at once aboard the
## nearest capital ship or station on their side in the same system. Escape
## pods, spacesuits or a choice per server are open questions (design doc).

enum Mode {
	NEAREST_CARRIER,  ## Aboard the nearest own-side carrier in that system, at once.
	NONE,  ## Nobody respawns: the crew die with the ship.
}

@export var mode := Mode.NEAREST_CARRIER
## NPC crews respawn too (today's behaviour), not only players.
@export var respawn_npcs := true
## Arena modes (owner, 2026-12-21: PvE and PvP have "instant and infinite
## respawns"): a carrier launches a pilot at once every time. Its hangars
## still launch the ships they hold, then new ones of its launch_ship_id past
## their room; a lost ship is not replaced and nothing is repaired or charged
## (HangarUpkeep). Off (the Sandbox, Testbox): hangars run out, replacements
## and repairs are paid for (#48).
@export var unlimited_craft := false


## Whether [param object]'s world gives unlimited craft (an arena).
static func unlimited_for(object: SpaceObject) -> bool:
	return object != null and object.galaxy != null and object.galaxy.spawns.rules.unlimited_craft


## Whether [param character] respawns under these rules.
func respawns(character: Character) -> bool:
	if mode == Mode.NONE:
		return false
	return respawn_npcs or character.is_player()
