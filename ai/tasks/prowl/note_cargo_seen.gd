@tool
extends CharacterAction
## Commander of a raiding carrier: notes at which raiding places its side sees cargo ships
## come (CommanderProwl.note_cargo).


func _generate_name() -> String:
	return "NoteCargoSeen"


func _tick(_delta: float) -> Status:
	CommanderProwl.note_cargo(get_galaxy(), get_ship().faction)
	return SUCCESS
