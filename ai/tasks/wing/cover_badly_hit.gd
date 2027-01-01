@tool
extends CharacterAction
## Wing leader: has somebody cover each of the wing who is badly hit in a fight, and calls them back
## afterwards (WingLeader.cover_badly_hit).


func _generate_name() -> String:
	return "CoverBadlyHit"


func _tick(_delta: float) -> Status:
	var character := get_character()
	var galaxy := get_galaxy()
	WingLeader.cover_badly_hit(character, galaxy, WingLeader.wing_of(character, galaxy))
	return SUCCESS
