class_name PredictionClock
extends RefCounted
## The pilot's client: how many ticks ahead of this machine's own tick
## (NetworkTime.tick) its predicted ship runs. The server applies our input for
## tick N at its tick N + k, so the ship we show at tick T is where the server
## will have it at its tick T + k. k shrinks towards 0 as the input lead settles
## (InputLead), but right after a launch it is several ticks.
##
## Things on rails (OrbitRails) are placed at T + k on this client, so they
## agree with our own ship: Babylon 5 moves 37.6 m a tick, and placed at T it
## was k x 37.6 m out (about 400 m at a launch; star systems step 2).
##
## The server reports k with each state of our ship (Ship._receive_state).
## Reports ease in, the first too: holds and skips move k a tick at a time, and
## a station jumping k x 37.6 m (263 m at k = 7) would jerk and teleport into
## what is near it. With no report for STALE_TICKS (we no longer pilot), it eases
## back to this machine's own tick.

## How far the offset may move toward the latest report per tick: Babylon 5 then
## seems to speed up or slow by at most 3.8 m a tick (225 m/s) while it settles.
const EASE_PER_TICK := 0.1
## Ticks without a report after which the offset goes back to 0 (5 s).
const STALE_TICKS := 300

## What the offset eases toward, in ticks.
var target := 0.0

var _offset := 0.0
var _last_tick := -1
var _last_report_tick := -1
var _report_pending := false


## Clients: the server applied our input for tick ack at its tick ack +
## [param delay_ticks].
func observe(delay_ticks: int) -> void:
	target = float(delay_ticks)
	_report_pending = true


## The server tick our predicted ship is at when this machine runs
## [param tick] (fractional). Eases toward the latest report once per tick,
## however many things ask.
func tick_for(tick: int) -> float:
	if _report_pending:
		_report_pending = false
		_last_report_tick = tick
	if _last_tick >= 0 and tick > _last_tick:
		if _last_report_tick >= 0 and tick - _last_report_tick > STALE_TICKS:
			target = 0.0
		_offset = move_toward(_offset, target, EASE_PER_TICK * (tick - _last_tick))
	_last_tick = maxi(_last_tick, tick)
	return tick + _offset


## The current offset in ticks, without easing.
func offset() -> float:
	return _offset
