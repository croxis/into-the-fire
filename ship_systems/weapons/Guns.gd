extends Node3D
## A ship's guns, fired together by a console's WeaponsCapability.

@export var damage := 0.0


## Whether any of its guns still works (ConsoleCapability.is_available).
func is_operational() -> bool:
	for gun in get_children():
		if gun is Gun and SystemHealth.efficiency_of(gun) > 0.0:
			return true
	return false


## Fires every gun ready at [param tick] (each has its own cooldown),
## for [param by] (Shot.sign).
func fire_at(tick: int, rewind := 0, client_tick := -1, by: Character = null) -> void:
	for gun in get_children():
		if gun is Gun:
			gun.fire_at(tick, rewind, client_tick, by)
