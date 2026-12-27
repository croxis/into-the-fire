extends MeshInstance3D


func _process(_delta):
	if not $"../SubViewportWindow".can_process():  # Its displays are off (CockpitDisplays).
		return
	# Relative to what "stopped" means where it is (Ship.reference_velocity).
	$"../SubViewportWindow/window_ui".velocity = $"..".global_transform.basis.transposed() \
			* ($".." as Ship).relative_velocity()
	
