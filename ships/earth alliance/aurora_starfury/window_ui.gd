extends Control

var velocity: Vector3:
	set(v):
		$Velocity.current_velocity = -int(v.z)
		$X_Velocity.current_velocity = int(v.x)
		$Y_Velocity.current_velocity = int(v.y)


func _process(_delta: float) -> void:
	var ship := $"../.." as Ship
	velocity = ship.relative_velocity()
	var system := ship.get_current_system()
	for bar: Control in [$Velocity, $X_Velocity, $Y_Velocity]:
		bar.visible = system == null or system.velocity_shown  # Not in hyperspace.
