class_name CargoDeskPanel
extends CheckButton
## Client: the switch for a station's NPC cargo runs, for the player at its Command
## console (CargoDesk; owner, 2026-12-23). In HudLayer's left column, under the
## access panel. The server checks who asks.

signal runs_requested(ship: Ship, on: bool)

const INTERVAL := 0.5

var _galaxy: Galaxy
var _since := 0.0
var _ship: Ship


func _init() -> void:
	name = "CargoDeskPanel"
	text = "NPC cargo runs"
	visible = false
	mouse_filter = Control.MOUSE_FILTER_STOP
	focus_mode = Control.FOCUS_NONE  # Space and Enter are flight controls.


func _ready() -> void:
	_galaxy = Galaxy.find_for(self)
	toggled.connect(func(on: bool) -> void:
			if _ship:
				runs_requested.emit(_ship, on))
	runs_requested.connect(func(ship: Ship, on: bool) -> void:
			var desk := ship.get_component(CargoDesk) as CargoDesk
			if desk and _galaxy:
				desk.request_runs.rpc_id(1, on))
	set_process(_galaxy != null and DisplayServer.get_name() != "headless")


func _process(delta: float) -> void:
	_since += delta
	if _since < INTERVAL:
		return
	_since = 0.0
	refresh(_galaxy.zones.player_character(LocalGameManager.player_id))


## Shows the switch as the server says it is, if [param me] commands a station
## that has one.
func refresh(me: Character) -> void:
	_ship = me.current_ship if me else null
	var desk := CargoDesk.commanded_by(me, _ship)
	visible = desk != null
	if desk:
		set_pressed_no_signal(not desk.stopped)
