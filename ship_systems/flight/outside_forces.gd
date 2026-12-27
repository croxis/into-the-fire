class_name OutsideForces
extends RefCounted
## What pushes a ship besides its own engines: open jump vortices, its system's
## gravity, and its medium's current and speed limit. Each Ship owns one
## (Ship.forces).
##
## Worked out from the state and tick passed in, never from the ship's node: the
## server's flight (Ship._fly) asks for the present, the pilot's prediction
## (ShipPrediction.reconcile) for ticks it replays, and both must get the same.
## Its mass, system and clock (seconds_for) come from the ship.

var _ship: Ship


func _init(ship: Ship) -> void:
	_ship = ship


## Every force on this ship in state [param s] at [param tick] besides its own
## [param thrust_force]: open jump vortices, its system's gravity, and its
## medium's current and speed limit.
func total(s: FlightIntegrator.FlightState, thrust_force: Vector3, tick: int) -> Vector3:
	var force := vortex(s, thrust_force, tick) + gravity(s, tick)
	return force + medium(s, thrust_force + force, tick)


## What the medium does to this ship in state [param s] under [param force] at
## [param tick]: its zone's current carries it along (System.current_at: as the
## current changes, so does the ship's velocity, and its motion through the
## medium stays), and its zone's speed limit holds that motion to the limit
## (System.speed_limit). A force, not a change of velocity in FlightIntegrator,
## so it goes everywhere total does, the pilot's replays included. The
## limit changes only how fast, never which way. Time through seconds_for: the
## pilot's client must ask for the current of the server's tick, not its own.
func medium(s: FlightIntegrator.FlightState, force: Vector3, tick: int) -> Vector3:
	var system := _ship.get_current_system()
	if system == null or _ship.flight == null or _ship.flight.inverse_mass <= 0.0 \
			or (system.speed_limit <= 0.0 and system.currents_rms <= 0.0):
		return Vector3.ZERO
	var dt := NetworkTime.ticktime * _ship.step_ticks
	var per_newton := _ship.flight.inverse_mass * dt  # Speed gained in a tick.
	var next := s.linear_velocity + force * per_newton
	var seconds := _ship.seconds_for(tick)
	var current := system.current_at(s.transform.origin, seconds)
	# Where it will be when the next tick asks (to within a millimetre), so
	# nothing is lost or gained between ticks.
	var then := system.current_at(s.transform.origin + next * dt, seconds + dt)
	var through := next - current
	if system.speed_limit > 0.0:
		through = through.limit_length(system.speed_limit)
	return (then + through - next) / per_newton


## Its system's gravity on this ship in state [param s] at [param tick], world
## space (star systems step 3): Ephemeris.gravity_at, the pull of the body
## whose SOI it is in plus that body's own acceleration on its rails, so a ship
## beside Babylon 5 falls round Epsilon III with it. On the pilot's client the
## tick is moved to the server tick its prediction runs at (PredictionClock),
## where the server worked it out. None in a system without bodies.
func gravity(s: FlightIntegrator.FlightState, tick: int) -> Vector3:
	if _ship.flight == null or _ship.flight.inverse_mass <= 0.0:
		return Vector3.ZERO
	var ephemeris := _ship._ephemeris()
	if ephemeris == null:
		return Vector3.ZERO
	return ephemeris.gravity_at(s.transform.origin, _ship.seconds_for(tick)) / _ship.flight.inverse_mass


## The force, world space, that open jump vortices put on this ship in state
## [param s] with its own [param thrust_force] at [param tick] (VortexForce: an entry
## pulls it in, an exit pushes it out).
func vortex(s: FlightIntegrator.FlightState, thrust_force: Vector3, tick: int) -> Vector3:
	if _ship.flight == null or _ship.flight.inverse_mass <= 0.0:
		return Vector3.ZERO
	return VortexForce.total_on(_ship, s.transform.origin, s.linear_velocity, thrust_force,
			1.0 / _ship.flight.inverse_mass, NetworkTime.ticktime * _ship.step_ticks, tick)
