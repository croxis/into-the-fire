extends ConsoleCapability

class_name CommandCapability

@export var ship: Ship = null


## Unset: the ship it sits in (Ship/Consoles/Console/Command), so a console scene
## can be reused across ships.
func _ready() -> void:
	super()
	if ship == null:
		ship = get_parent().get_parent().get_parent() as Ship

