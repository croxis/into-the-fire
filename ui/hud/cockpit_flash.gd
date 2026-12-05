class_name CockpitFlash
extends ColorRect
## The local player's white flash going into hyperspace (slice 1c, owner
## 2026-12-05), over the whole view: it hides the switch to the hyperspace zone.
## It rises over the last RISE_TICKS of their own ship's ride into an entry
## vortex (EntryRide) and is full white as the ship reaches the transition, on
## this machine's tick. A pilot's client runs ahead of the server, so the server
## moves the ship (ZoneTransfer) a little later, and the new ship comes to this
## client later still: the flash holds until it has (the player is aboard a
## ship that isn't riding in), then fades over FADE_SECONDS, as in the
## reference clip. HOLD_CAP_SECONDS at most, so a lost ship never leaves the
## screen white. JumpEntrance's flash in the world is for everyone watching.

const RISE_TICKS := 9.0  # 0.15 s.
const FADE_SECONDS := 0.5
const HOLD_CAP_SECONDS := 2.0

var _galaxy: Galaxy
var _rising := 0  # Instance ID of the ship whose ride the flash is rising for.
var _ridden := 0  # The ship the flash went white for.
var _spent := ""  # That ride (ship and start tick), so it doesn't flash again.
var _white_since := -1.0  # Seconds; -1 when not white.
var _fade_from := -1.0  # Seconds; -1 when not fading.


func _init() -> void:
	name = "CockpitFlash"
	color = Color(1, 1, 1, 0)
	mouse_filter = Control.MOUSE_FILTER_IGNORE


func _ready() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	_galaxy = Galaxy.find_for(self)
	set_process(_galaxy != null and DisplayServer.get_name() != "headless")


func _process(_delta: float) -> void:
	var me := _galaxy.zones.player_character(LocalGameManager.player_id)
	var own := me.current_ship if me else null
	color.a = update(NetworkTime.tick + NetworkTime.tick_factor, own, Time.get_ticks_usec() / 1e6)


## How white the view is at [param tick] (this machine's, fractional), with the
## player aboard [param ship] (or null), at [param now] seconds.
func update(tick: float, ship: Ship, now: float) -> float:
	if ship and not is_instance_valid(ship):
		ship = null
	if _white_since < 0.0 and _rising != 0 and (ship == null or ship.get_instance_id() != _rising):
		_go_white(_rising, now)  # It left before we saw it reach the end (the host: at once).
	if _white_since >= 0.0 and _fade_from < 0.0:
		var arrived := ship != null and ship.get_instance_id() != _ridden and ship.entry_ride == null
		if arrived:
			_fade_from = now
		elif now - _white_since >= HOLD_CAP_SECONDS:
			_fade_from = _white_since + HOLD_CAP_SECONDS
		else:
			return 1.0
	if _fade_from >= 0.0:
		var a := 1.0 - (now - _fade_from) / FADE_SECONDS
		if a > 0.0:
			return minf(a, 1.0)
		_white_since = -1.0
		_fade_from = -1.0
		return 0.0
	var entry := ship.entry_ride if ship else null
	if entry == null or _key(ship) == _spent:
		_rising = 0
		return 0.0
	var a := clampf((tick - (entry.end_tick - RISE_TICKS)) / RISE_TICKS, 0.0, 1.0)
	_rising = ship.get_instance_id() if a > 0.0 else 0
	if a >= 1.0:
		_go_white(ship.get_instance_id(), now)
	return a


func _go_white(ship_id: int, now: float) -> void:
	_white_since = now
	_ridden = ship_id
	_rising = 0
	var ship := instance_from_id(ship_id) as Ship
	_spent = _key(ship) if ship else str(ship_id)


func _key(ship: Ship) -> String:
	return "%d:%d" % [ship.get_instance_id(), ship.entry_ride.start_tick if ship.entry_ride else -1]
