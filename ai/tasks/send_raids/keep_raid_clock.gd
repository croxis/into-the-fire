@tool
extends CharacterAction
## Commander of a raiding carrier: starts the clock of a side that never raided, so its first raid
## is timed from now (CommanderRaid.clock_of), wherever the carrier is.


func _generate_name() -> String:
	return "KeepRaidClock"


func _tick(_delta: float) -> Status:
	CommanderRaid.clock_of(get_galaxy(), get_ship().faction, get_ship().faction.get_doctrine())
	return SUCCESS
