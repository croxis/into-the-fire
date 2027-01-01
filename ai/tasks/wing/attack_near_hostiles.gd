@tool
extends CharacterAction
## Wing leader: has the wing attack the hostile near it, or with several engage at will (WingLeader.attack).
## FAILURE with none near, once none has been for WingLeader.LOST_FOR: till then the wing fights on.

var _last_near := 0  # NetworkTime tick.


func _generate_name() -> String:
	return "AttackNearHostiles"


func _tick(_delta: float) -> Status:
	var character := get_character()
	var galaxy := get_galaxy()
	var w := WingLeader.wing_of(character, galaxy)
	var hostiles := WingLeader.hostiles_near(character, galaxy, w)
	if hostiles.is_empty():
		var since := float(NetworkTime.tick - _last_near) / NetworkTime.tickrate
		return SUCCESS if WingLeader.is_attacking(w) and since < WingLeader.LOST_FOR else FAILURE
	_last_near = NetworkTime.tick
	WingLeader.attack(character, galaxy, w, hostiles)
	return SUCCESS
