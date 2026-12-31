class_name Shot
extends RefCounted
## One shot from a gun (weapons netcode): a straight line from [member origin]
## at [member velocity], from server tick [member fire_tick]. Plain data, moved
## by tick number rather than by physics, so every machine that knows a shot
## puts it in the same place for the same tick. ShotField flies them; the
## server checks each tick's stretch of the path for hits.

## Ticks a shot lasts (10 s at 60 Hz), as the old bolts did.
const LIFETIME_TICKS := 600

var origin: Vector3
var velocity: Vector3
var fire_tick: int
## Damage at the muzzle; it falls off as the bolt grows (damage_at).
var damage: float
## The bolt's radius at the muzzle, in metres: its hit test is a sphere this
## size swept along the path (0: a thin line).
var radius := 0.0
## How fast the bolt dissipates: each second in flight it grows by this much
## of its muzzle size, and its damage is spread over the larger bolt. 0.2 is
## what the old bolts did.
var growth := 0.2
## The ship that fired it: never hit by its own shots.
var shooter: Ship
## Fired on this client by its own pilot (prediction): its fire_tick is this
## machine's tick, and it is drawn on that timeline, with the predicted ship.
## Otherwise drawn at the moment this machine shows other ships
## (Galaxy.shown_tick), where its shooter is.
var predicted := false
## Server: ticks back its hits are checked against targets, to where its
## shooter saw them (favour the shooter, ShotField.rewind_for); 0 for NPCs and
## the host.
var rewind_ticks := 0
## Client: the body it is drawn relative to (drawn_position), picked the first
## time it is drawn; empty before.
var frame_body: StringName
## Which gun of its ship fired it (its index under Guns): with the fire tick,
## how a hit event names it.
var gun_index := 0
## Server: the tick of the input that fired it on its pilot's client (that
## client knows its own copy by this tick), or -1 (an NPC's, the host's).
var client_tick := -1
## Server: whose shot it is (sign), as they were when they fired: the player (0: an
## NPC) and their faction. They may be dead by the time it hits.
var player_id := 0
var side: Faction
## The ID of the ship that fired it (0: nobody known), also once that ship is gone.
var shooter_id := 0
## Server: their name, for the log (DamageLog.by).
var pilot_name: StringName


func _init(from: Vector3, v: Vector3, tick: int, muzzle_damage: float, fired_by: Ship = null) -> void:
	origin = from
	velocity = v
	fire_tick = tick
	damage = muzzle_damage
	shooter = fired_by
	shooter_id = fired_by.ship_id if fired_by else 0


## Notes who fired it, for the damage it does (DamageLog). Null: nobody known.
## An absent player's character the AI flies counts as an NPC.
func sign(by: Character) -> void:
	player_id = by.get_player_id() if by and not by.ai_flies else 0
	side = by.faction if by else null
	pilot_name = by.name if by else &""


## Where the shot is at [param tick] (fractional ticks between).
func position_at(tick: float) -> Vector3:
	return position_after(seconds_at(tick))


## Where it is [param seconds] after it was fired.
func position_after(seconds: float) -> Vector3:
	return origin + velocity * seconds


## Client: where to draw it at server tick [param at], relative to the body it
## moves with as this machine shows that body at [param shown]
## (Galaxy.rails_tick), as its shooter is drawn (FrameShift; star systems 2c).
## Without bodies, position_at.
func drawn_position(at: float, shown: float, ephemeris: Ephemeris) -> Vector3:
	var p := position_at(at)
	if ephemeris == null or not ephemeris.valid:
		return p
	if frame_body == &"":  # Its shooter's, as drawn, else the body where it was fired.
		var drawn_with: StringName = shooter.snapshots.frame.body \
				if shooter and is_instance_valid(shooter) else &""
		frame_body = drawn_with if drawn_with != &"" \
				else ephemeris.reference_body_at(origin, System.seconds_at(fire_tick))
	return p + FrameShift.body_shift(ephemeris, frame_body, at, shown)


func seconds_at(tick: float) -> float:
	return (tick - fire_tick) * NetworkTime.ticktime


## How many times its muzzle size the bolt is at [param tick]: 1 + growth x
## seconds in flight.
func size_at(tick: float) -> float:
	return size_after(seconds_at(tick))


## The same, [param seconds] after it was fired.
func size_after(seconds: float) -> float:
	return 1.0 + growth * maxf(0.0, seconds)


## The bolt's radius at [param tick] (its hit test and how it is drawn).
func radius_at(tick: float) -> float:
	return radius_after(seconds_at(tick))


## The bolt's radius [param seconds] after it was fired.
func radius_after(seconds: float) -> float:
	return radius * size_after(seconds)


## Damage on a hit at [param tick]: the muzzle damage over the bolt's size,
## so a bolt twice its muzzle size does half the damage (dissipating).
func damage_at(tick: float) -> float:
	return damage / size_at(tick)


func expired_at(tick: int) -> bool:
	return tick - fire_tick >= LIFETIME_TICKS
