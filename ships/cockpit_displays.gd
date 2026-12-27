class_name CockpitDisplays
extends RefCounted
## The screens inside a ship's cockpit (the SubViewports right under it; a Starfury
## has two, most ships none). They run only while the local player is aboard:
## HudLayer switches them, and they start off. Every Starfury in the world used to
## run its own each frame, which cost a Steam Deck hosting the Sandbox 9 fps of 34
## (measured 2026-12-26). Off, a screen keeps its last picture, so a cockpit seen
## from outside has something on its glass.

## Each screen and how it is redrawn while on (its scene's own setting).
var _screens: Dictionary[SubViewport, SubViewport.UpdateMode] = {}


func _init(ship: Node) -> void:
	for child in ship.get_children():
		var screen := child as SubViewport
		if screen:
			_screens[screen] = screen.render_target_update_mode
	switch(false)


func switch(on: bool) -> void:
	for screen in _screens:
		# Scripts too: drawing is only part of the cost.
		screen.process_mode = Node.PROCESS_MODE_INHERIT if on else Node.PROCESS_MODE_DISABLED
		# Once, not DISABLED: a texture that was never drawn has nothing in it.
		screen.render_target_update_mode = _screens[screen] if on else SubViewport.UPDATE_ONCE
