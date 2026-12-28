class_name AbsentPlayers
extends Node
## Server: player characters the journal brought back after a restart (#41)
## wait away, as a dropped player's do (Character.pilot_disconnected). Whoever
## hasn't logged back in after grace_ticks of game time is docked or flown
## home, per server setting (--absent-players; owner, 2026-12-20). Game time:
## a world paused while empty (EmptyPause) stops netfox's ticks, and with them
## this count, so nobody is moved while nobody is there to see it.
##
## A child of Galaxy; watches only the characters given to watch (WorldBuilder,
## after a continue). A dropped player's character in a running world stays
## as it was.

enum Mode {
	DOCK,  ## Aboard the nearest carrier on their side in their system, at once; their craft goes.
	AI,  ## The AI flies them to that carrier and docks (a DOCK order), then they wait aboard.
}

## What happens to one whose player didn't come back in time.
var mode := Mode.DOCK
## How long they wait, in ticks (--absent-grace, minutes; 5 by default).
var grace_ticks := 5 * 60 * 60

var _galaxy: Galaxy
var _deadlines := {}  # Pilot ID -> the tick their wait ends.


func _init(galaxy: Galaxy) -> void:
	name = "AbsentPlayers"
	_galaxy = galaxy


func _process(_delta: float) -> void:
	if not _deadlines.is_empty() and multiplayer.is_server():
		check(NetworkTime.tick)


## Waits for [param characters]' players from [param tick] on.
func watch(characters: Array[Character], tick: int) -> void:
	for c in characters:
		_deadlines[c.pilot_id] = tick + grace_ticks


## At [param tick]: whoever's wait is over and whose player isn't back is
## docked or handed to the AI (mode). Someone back, or gone (dead), is no
## longer watched.
func check(tick: int) -> void:
	for pilot_id: int in _deadlines.keys():
		var c := _galaxy.zones.character_by_pilot_id(pilot_id)
		if c == null or c.player_connected:
			_deadlines.erase(pilot_id)
		elif tick >= _deadlines[pilot_id]:
			_deadlines.erase(pilot_id)
			_absent(c)


## [param c]'s player didn't come back in time.
func _absent(c: Character) -> void:
	var ship := c.current_ship
	if ship == null or ship.is_capital or ship.is_station:
		return  # Aboard a carrier already: safe where they are.
	var system := System.find_for(ship)
	var carrier := system.nearest_carrier_for(c, ship, true) if system else null
	if carrier == null:
		Log.log([c.name, "'s player didn't come back; no carrier near: they stay"], Log.MessageType.INFO)
		return
	match mode:
		Mode.DOCK:
			if DockingPolicy.bring_aboard(carrier, ship):
				Log.log([c.name, "'s player didn't come back: docked on ", carrier.name], Log.MessageType.INFO)
			else:
				Log.log([c.name, "'s player didn't come back; no room aboard ", carrier.name, ": they stay"],
						Log.MessageType.INFO)
		Mode.AI:
			Log.log([c.name, "'s player didn't come back: the AI flies them to ", carrier.name],
					Log.MessageType.INFO)
			_galaxy.state.objectives.assign(Objective.Type.DOCK, 0, c.pilot_id, c.faction_id, {
				"carrier_id": carrier.ship_id,
				"system": String(system.name),
			}, "Return to %s" % carrier.name)
			c.set_ai_flies(true)
