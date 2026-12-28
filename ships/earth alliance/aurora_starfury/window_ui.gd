extends Control

## Along the ship's own axes. Set by the window it is drawn on (AuoraStarfuryWindow.gd).
var velocity: Vector3:
	set(v):
		$Velocity.current_velocity = -int(v.z)
		$X_Velocity.current_velocity = int(v.x)
		$Y_Velocity.current_velocity = int(v.y)


func _process(_delta: float) -> void:
	var ship := $"../.." as Ship
	var system := ship.get_current_system()
	for bar: Control in [$Velocity, $X_Velocity, $Y_Velocity]:
		bar.visible = system == null or system.velocity_shown_at(ship.global_position)
