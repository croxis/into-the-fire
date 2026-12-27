class_name ZoneStepper
extends Node
## Steps each zone's physics space itself, instead of leaving it to the engine.
##
## Every zone (a SubViewport with its own World3D) has its own physics space.
## The engine steps every active space once per physics tick. A zone added here
## is made inactive, and this node steps it instead, using the physics stepping
## patch in the custom engine (PhysicsServer3D.space_step / space_flush_queries,
## godot PR 76462). That lets the game decide per zone: step it, pause it, and
## later step it at a lower rate or re-simulate it for netcode.
##
## Zones step once per netfox tick (netcode slice N2), on NetworkTime's
## after_tick: after characters hand input to helms (before_tick) and ships fly
## (on_tick). Each zone is stepped, then its results are flushed to the nodes
## (body transforms, _integrate_forces, area signals), ready for the next tick.
## Engine physics frames no longer move zones, so client and server agree on
## which tick a state belongs to. No ticks run until NetworkTime starts (a
## server is hosted or joined).
##
## A server steps quiet zones (star systems without a player, quiet_zones) once
## every quiet_ticks ticks, by all of them at once: hosting the Sandbox on a Steam
## Deck went from 8 to 24 frames a second (2026-12-26). Nobody is sent anything
## from there, and its ships fly, dock and fight as well. The long step comes on
## the first tick of its group, so what is there runs from where the last step
## left it, and is up to three ticks ahead of the clock until the next
## (System.ticks_ahead). All that moves there must keep to it: System.steps_at.

enum Mode {
	FULL,  ## Stepped every physics tick.
	PAUSED,  ## Not stepped. The zone's nodes are disabled too, or thrusters would
			## keep adding force and release it all in one kick on resume.
}

const GROUP := &"zone_steppers"
## quiet_ticks in the game: 15 steps a second (entry.gd, --quiet-ticks).
const QUIET_TICKS := 4

## Ticks a step in a quiet zone covers; 1: every zone runs every tick (tests, unless
## they ask: Ticks.run).
var quiet_ticks := 1
## () -> Array[System]: the systems without a player now (Zones.quiet_systems). Set by
## Galaxy.
var quiet_zones := Callable()

var _modes: Dictionary[SubViewport, Mode] = {}


func _init() -> void:
	name = "ZoneStepper"
	add_to_group(GROUP)


func _enter_tree() -> void:
	NetworkTime.before_tick.connect(_before_tick)  # Before any character's: they come later.
	NetworkTime.after_tick.connect(step_zones)


func _exit_tree() -> void:
	NetworkTime.before_tick.disconnect(_before_tick)
	NetworkTime.after_tick.disconnect(step_zones)


## Takes over stepping [param zone]'s physics. The zone must have its own world.
func add_zone(zone: SubViewport, mode := Mode.FULL) -> void:
	if _modes.has(zone):
		set_mode(zone, mode)
		return
	PhysicsServer3D.space_set_active(_space(zone), false)
	_modes[zone] = mode
	_apply_mode(zone, mode)
	zone.tree_exiting.connect(_forget.bind(zone), CONNECT_ONE_SHOT)


## Hands [param zone] back to the engine.
func remove_zone(zone: SubViewport) -> void:
	if not _modes.has(zone):
		return
	zone.tree_exiting.disconnect(_forget.bind(zone))
	_modes.erase(zone)
	zone.process_mode = Node.PROCESS_MODE_INHERIT
	PhysicsServer3D.space_set_active(_space(zone), true)


func has_zone(zone: SubViewport) -> bool:
	return _modes.has(zone)


func get_mode(zone: SubViewport) -> Mode:
	return _modes.get(zone, Mode.FULL)


func set_mode(zone: SubViewport, mode: Mode) -> void:
	if not _modes.has(zone):
		return
	_modes[zone] = mode
	_apply_mode(zone, mode)


func _before_tick(_delta: float, tick: int) -> void:
	choose_rates(tick)


## Sets each system's rate for the steps from [param tick]. Only when every quiet one's
## last long step is over: changed partway, ticks would be flown twice.
func choose_rates(tick: int) -> void:
	if quiet_ticks <= 1:
		return
	if tick % quiet_ticks != 0:
		return
	var quiet: Array = quiet_zones.call() if quiet_zones.is_valid() else []
	for zone in _modes:
		if zone is System:
			(zone as System).step_ticks = quiet_ticks if zone in quiet else 1


## Steps every FULL zone by [param delta] seconds (one tick), a quiet one by its whole
## long step or not at all.
## Then each zone's after_step(tick), if it has one (System: shots hit).
func step_zones(delta: float, tick := 0) -> void:
	for zone in _modes:
		var ticks := System.steps_at(zone, tick)
		if _modes[zone] == Mode.FULL and ticks > 0:
			var space := _space(zone)
			PhysicsServer3D.space_step(space, delta * ticks)
			PhysicsServer3D.space_flush_queries(space)
			if zone.has_method("after_step"):
				zone.after_step(tick)


func _apply_mode(zone: SubViewport, mode: Mode) -> void:
	zone.process_mode = Node.PROCESS_MODE_DISABLED if mode == Mode.PAUSED \
			else Node.PROCESS_MODE_INHERIT


## The zone is leaving the tree. Its world (and space) may be freed with it; if
## not, the engine steps it again, so a zone added back elsewhere isn't frozen.
func _forget(zone: SubViewport) -> void:
	_modes.erase(zone)
	zone.process_mode = Node.PROCESS_MODE_INHERIT
	PhysicsServer3D.space_set_active(_space(zone), true)


static func _space(zone: SubViewport) -> RID:
	return zone.find_world_3d().space
