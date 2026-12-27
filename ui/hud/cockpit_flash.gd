class_name CockpitFlash
extends ColorRect
## The local player's flash going into hyperspace (white; dark with Reduce Flashes) (slice 1c, owner
## 2026-12-05), over the whole view: it hides the switch to the hyperspace zone.
## It rises over the last RISE_TICKS of their own ship's ride into an entry
## vortex (EntryRide) and is full white as the ship reaches the transition, on
## this machine's tick. A pilot's client runs ahead of the server, so the server
## moves the ship (ZoneTransfer) a little later, and the new ship comes to this
## client later still: the flash holds until it has (the player is aboard a
## ship that isn't riding in), then fades over FADE_SECONDS, as in the
## reference clip. HOLD_CAP_SECONDS at most, so a lost ship never leaves the
## screen white. JumpEntrance's flash in the world is for everyone watching.
## Every player aboard gets it (the server sends them the ride): a passenger's
## follows the ship as their client draws it (tick_for).
##
## A ship gone before the flash was full (the host moves it at once; or it died
## in a collapse) waits up to PENDING_SECONDS: white if the player's next ship
## is riding out of hyperspace, nothing if it is a respawn or nothing comes.
##
## Reduce Flashes (FlashSettings): dark instead of white, same timing, so it
## still hides the switch.

const RISE_TICKS := 9.0  # 0.15 s.
const FADE_SECONDS := 0.5
const HOLD_CAP_SECONDS := 2.0
const PENDING_SECONDS := 1.0  # A remote client: the despawn and the new ship's spawn, about a round trip apart.

var _galaxy: Galaxy
var _rising := 0  # Instance ID of the ship whose ride the flash is rising for.
var _ridden := 0  # The ship the flash went white for.
var _spent := ""  # That ride (ship and start tick), so it doesn't flash again.
var _rising_key := ""  # The rising ship's ride.
var _white_since := -1.0  # Seconds; -1 when not white.
var _fade_from := -1.0  # Seconds; -1 when not fading.
var _pending_since := -1.0  # Seconds: the rising ship went; -1 when not waiting.
var _pending_alpha := 0.0  # Held while waiting.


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
	var tick := NetworkTime.tick + NetworkTime.tick_factor
	if own:
		tick += own.rides.tick_here(NetworkTime.tick) - NetworkTime.tick  # Rides count the server's ticks.
	if own and not on_own_clock(own):
		tick = Galaxy.shown_tick(own)  # A passenger: where this client draws the ship.
	var a := update(tick, own, Time.get_ticks_usec() / 1e6)
	if a > 0.0 and color.a <= 0.0:
		color = FlashSettings.cockpit_color()  # Read as a flash starts, not every frame.
	color.a = a


## Whether [param ship]'s ride is timed by this machine's own tick: the server
## (the host), or the pilot's client predicting it. Else (a passenger) by
## where this client draws it, Galaxy.shown_tick.
static func on_own_clock(ship: Ship) -> bool:
	return ship.is_predicted_here() or not ship.multiplayer.has_multiplayer_peer() \
			or ship.multiplayer.is_server()


## How white the view is at [param tick] (this machine's, fractional), with the
## player aboard [param ship] (or null), at [param now] seconds.
func update(tick: float, ship: Ship, now: float) -> float:
	if ship and not is_instance_valid(ship):
		ship = null
	if _white_since < 0.0 and _rising != 0 and (ship == null or ship.get_instance_id() != _rising):
		# It went before the flash was full: to hyperspace (the host moves it at
		# once), or destroyed. Its next ship tells which.
		if ship and ship.rides.exit and ship.rides.is_on():
			_pending_since = -1.0
			_go_white(_rising, now)
		elif ship == null and (_pending_since < 0.0 or now - _pending_since < PENDING_SECONDS):
			if _pending_since < 0.0:
				_pending_since = now
			return _pending_alpha
		else:
			_spent = _rising_key
			_rising = 0
			_pending_since = -1.0
			return 0.0
	if _white_since >= 0.0 and _fade_from < 0.0:
		var arrived := ship != null and ship.get_instance_id() != _ridden and ship.rides.entry == null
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
	var entry := ship.rides.entry if ship else null
	if entry == null or _key(ship) == _spent:
		_rising = 0
		return 0.0
	var a := clampf((tick - (entry.end_tick - RISE_TICKS)) / RISE_TICKS, 0.0, 1.0)
	_rising = ship.get_instance_id() if a > 0.0 else 0
	_rising_key = _key(ship)
	_pending_alpha = a
	if a >= 1.0:
		_go_white(ship.get_instance_id(), now)
	return a


func _go_white(ship_id: int, now: float) -> void:
	_white_since = now
	_ridden = ship_id
	_rising = 0
	_spent = _rising_key


func _key(ship: Ship) -> String:
	return "%d:%d" % [ship.get_instance_id(), ship.rides.entry.start_tick if ship.rides.entry else -1]
