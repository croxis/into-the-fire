extends Control
## The Starfury's targeting HUD (its Ship.targeting_hud_scene; owner,
## 2026-12-02): from the pilot's camera the marks are on the cockpit window
## itself, drawn into its SubViewport with the velocity bars, for immersion and
## for VR. From the chase and orbit cameras the window can't be read, so there
## the default HUD draws on the whole game window, with the velocity bars too.

## The window's texture, larger while the local player flies: its 512 pixels
## cover about 100 degrees of view. The canvas keeps its size, so the layout does.
const TEXTURE_SIZE := Vector2i(2048, 2048)

@onready var _on_screen: Control = $OnScreen
@onready var _flight: Control = $OnScreenFlight

var _on_glass: Control
var _viewport: SubViewport
var _console: Console  # Whose view the marks are for.
var _camera: Camera3D
var _galaxy: Galaxy
var _was_size := Vector2i.ZERO


func _ready() -> void:
	_galaxy = Galaxy.find_for(self)
	update()


func _exit_tree() -> void:
	_release()


## Off the window it was on, if any.
func _release() -> void:
	if is_instance_valid(_on_glass):
		_on_glass.queue_free()
	_on_glass = null
	_console = null
	if is_instance_valid(_viewport):
		_viewport.size_2d_override_stretch = false
		_viewport.size_2d_override = Vector2i.ZERO
		_viewport.size = _was_size
	_viewport = null


## Puts marks on [param ship]'s window for whoever sits at [param console].
## A ship with no such window (the carrier a lost Starfury's pilot comes aboard,
## before the HUD layer swaps this HUD out) gets none.
func use_glass(ship: Ship, console: Console) -> void:
	_release()
	var window := ship.get_node_or_null("SubViewportWindow") as SubViewport
	if window == null or not ship.has_node("AuoraStarfuryWindow"):
		return
	_console = console
	_camera = console.camera
	_viewport = window
	_was_size = _viewport.size
	_viewport.size_2d_override = _was_size
	_viewport.size_2d_override_stretch = true
	_viewport.size = TEXTURE_SIZE
	_on_glass = preload("res://ui/hud/targeting_hud.tscn").instantiate()
	var surface := GlassSurface.new(ship.get_node("AuoraStarfuryWindow"), Vector2(_was_size))
	_on_glass.get_node("ContactBrackets").surface = surface
	_on_glass.get_node("LeadIndicator").surface = surface
	_on_glass.get_node("VortexCue").surface = surface
	_on_glass.get_node("BeamCue").surface = surface
	_viewport.add_child(_on_glass)


func _process(_delta: float) -> void:
	update()


## Follows the local player's seat, which a client may learn of after their ship
## (and a relaunch is another Starfury with this same HUD), and their camera.
func update() -> void:
	var me := _galaxy.zones.player_character(LocalGameManager.player_id) if _galaxy else null
	var console := me.current_console if me and me.current_ship else null
	if console == null:
		if _on_glass:
			_release()
	elif not is_instance_valid(_console) or console != _console:
		use_glass(me.current_ship, console)
	var zone := _galaxy.zone_view.zone if _galaxy else null
	var glass := is_instance_valid(_on_glass) and is_instance_valid(_camera) and zone != null \
			and zone.get_camera_3d() == _camera
	if is_instance_valid(_on_glass):
		_on_glass.visible = glass
	_on_screen.visible = not glass
	_flight.visible = not glass and console != null and (zone == null or zone.velocity_shown)
	if _flight.visible:
		_show_velocity(me.current_ship)


## As on the window (AuoraStarfuryWindow.gd): the ship's own axes, forward
## positive, relative to its reference body, named above (star systems step 4).
func _show_velocity(ship: Ship) -> void:
	var name := ship.reference_name()
	$OnScreenFlight/Reference.text = "REL " + name if name else ""
	var v := ship.global_basis.orthonormalized().transposed() * ship.relative_velocity()
	$OnScreenFlight/Forward.current_velocity = -int(v.z)
	$OnScreenFlight/Sideways.current_velocity = int(v.x)
	$OnScreenFlight/Vertical.current_velocity = int(v.y)
