class_name VelocityBars
extends Control
## The ship's velocity on its own three axes, as bars on the game window:
## forward left, vertical right, sideways below. The Starfury's outside views
## and capital helms (HelmHud) use it; the Starfury's own window has its own
## (window_ui.tscn), set on the glass.


## Shows [param ship]'s velocity relative to its reference body (what "stopped"
## means there: Ship.relative_velocity): forward, right and up positive.
## Hidden with no ship, and where the zone shows no velocity (hyperspace, out of a halo).
func show_ship(ship: Ship) -> void:
	var zone := ship.get_current_system() if ship else null
	visible = ship != null and (zone == null or zone.velocity_shown_at(ship.global_position))
	if not visible:
		return
	var v := ship.global_basis.orthonormalized().transposed() * ship.relative_velocity()
	$Forward.current_velocity = -int(v.z)
	$Sideways.current_velocity = int(v.x)
	$Vertical.current_velocity = int(v.y)
