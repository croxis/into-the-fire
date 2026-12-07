extends MeshInstance3D


# Called every frame. 'delta' is the elapsed time since the previous frame.
func _process(_delta):
	# Relative to what "stopped" means where it is (Ship.reference_velocity).
	$"../SubViewportWindow/window_ui".velocity = $"..".global_transform.basis.transposed() \
			* ($".." as Ship).relative_velocity()
	
