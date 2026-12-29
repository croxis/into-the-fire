extends Control


func set_autobreak(autobreak):
	if autobreak:
		$VBoxContainer/AutoBreak.text = "Autobreak: On"
	else:
		$VBoxContainer/AutoBreak.text = "Autobreak: Off"


func set_autospin(autospin):
	if autospin:
		$VBoxContainer/AutoSpin.text = "Autospin: On"
	else:
		$VBoxContainer/AutoSpin.text = "Autospin: Off"


func set_acceleration(acceleration):
	$VBoxContainer/Gs.text = "G: %.1f Gs" % abs((acceleration/9.8))


func set_health(new_health: int):
	$VBoxContainer/Health.text = "HEALTH: " + str(new_health)


## [param speed] relative to [param reference] (a body's name: what
## "stopped" means there, Ship.reference_velocity), or to nothing named.
## Relative speed commented as it breaks the current layout in this little window
## TODO: If we get 2-3 letter abbrivations for objects, that could fit
func set_speed(speed, reference := ""):
	#$VBoxContainer/Speed.text = "SPEED: %.1f m/s" % speed + (" REL " + reference if reference else "")
	$VBoxContainer/Speed.text = "SPEED: %.1f m/s" % speed


func _process(_delta: float) -> void:
	var ship: Ship = $"../.."
	set_speed(ship.relative_velocity().length(), ship.reference_name())
	var system := ship.get_current_system()
	$VBoxContainer/Speed.visible = system == null or system.velocity_shown  # Not in hyperspace, even in a halo: no room, and the glass shows it.
	# In hyperspace the beam's signal takes the speed line's place (owner, 2026-12-14).
	# Its number comes from the server (BeamSense), like the circle's colour.
	var galaxy := Galaxy.find_for(system) if system else null
	$VBoxContainer/Tachyon.visible = galaxy != null and galaxy.zones.hyperspace() == system
	if $VBoxContainer/Tachyon.visible:
		$VBoxContainer/Tachyon.text = "TACHYON: %d%%" % BeamCue.percent(ship.beam.strength)
	# No autobreak in hyperspace out of a halo: no line about it.
	$VBoxContainer/AutoBreak.visible = $"../../Consoles/Cockpit/Helm".autobreak_works()
	set_autospin($"../../Consoles/Cockpit/Helm".autospin)
	set_autobreak($"../../Consoles/Cockpit/Helm".autobreak)
	set_acceleration($"../..".acceleraction.length())
