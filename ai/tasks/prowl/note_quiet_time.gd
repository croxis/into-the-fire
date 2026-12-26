@tool
extends CharacterAction
## Commander of a raiding carrier: notes since when no cargo ship has come where it waits
## (CommanderProwl.note_quiet_time).


func _generate_name() -> String:
	return "NoteQuietTime"


func _tick(_delta: float) -> Status:
	CommanderProwl.note_quiet_time(get_galaxy(), get_ship())
	return SUCCESS
