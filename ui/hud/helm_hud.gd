class_name HelmHud
extends Control
## Client: what a player at a capital ship's helm sees (Console.hud_scene of
## console_helm.tscn): velocity on three axes, and whether autobreak and
## autospin are on, and in hyperspace how well it receives the tachyon beam
## (BeamSense; owner, 2026-12-22), bottom right, with the way into a dock it is cleared for
## (DockingGuide) above them. A fighter shows these in its cockpit. Reads
## the helm's replicated settings, so it shows what the server flies by.

const ON := Color.GREEN
const OFF := Color(1, 1, 1, 0.5)

var _helm: HelmCapability

@onready var _velocity: VelocityBars = $Velocity
@onready var _guide: DockingGuide = $DockingGuide
@onready var _tachyon: Label = $Assist/Tachyon
@onready var _autobreak: Label = $Assist/Autobreak
@onready var _autospin: Label = $Assist/Autospin


## From Console._show_hud (HudLayer.show_console), before it is in the tree.
func bind_console(console: Console) -> void:
	_helm = console.get_capability(HelmCapability) as HelmCapability


func _ready() -> void:
	update()


func _process(_delta: float) -> void:
	update()


func update() -> void:
	var ship := _helm.ship if is_instance_valid(_helm) else null
	visible = is_instance_valid(ship)
	if not visible:
		return
	_velocity.show_ship(ship)
	_guide.show_ship(ship)
	var system := ship.get_current_system()
	var galaxy := Galaxy.find_for(system) if system else null
	_tachyon.visible = galaxy != null and galaxy.zones.hyperspace() == system
	if _tachyon.visible:
		_tachyon.text = "Tachyon: %d%%" % BeamCue.percent(ship.beam.strength)
		_tachyon.modulate = BeamCue.color_for(ship.beam.strength)  # As the circle ahead.
	_autobreak.visible = _helm.autobreak_works()  # Not in hyperspace, but in a halo.
	_show(_autobreak, "Autobreak", _helm.autobreak)
	_show(_autospin, "Autospin", _helm.autospin)


func _show(label: Label, what: String, on: bool) -> void:
	label.text = "%s: %s" % [what, "On" if on else "Off"]
	label.modulate = ON if on else OFF
