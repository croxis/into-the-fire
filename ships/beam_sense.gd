class_name BeamSense
extends RefCounted
## How well a ship receives the tachyon beam it flies along, and which way the
## beam's middle is (hyperspace slice 2 step 3). Each Ship owns one (Ship.beam).
##
## The server measures it and tells only the ship's pilot, ten times a second.
## Their client could work it out itself only if it knew where the beams run,
## and then a modified client could draw every beam, received or not (fog of
## war: a client is never told what its sensors don't pick up). A strength and
## a direction say no more than the pilot's HUD shows (BeamCue).

## Ticks between measurements: 10 a second. At the zone's 1.5 km/s a signal
## changes over hundreds of metres, and the HUD turns the arrow with the view
## every frame by itself.
const INTERVAL_TICKS := 6

## The received beam's signal here (TachyonBeams.signal_at), 0 (none) to 1 (its middle).
var strength := 0.0
## World direction to the nearest point of that beam's middle; zero for no
## signal, or right on it.
var toward := Vector3.ZERO
## In a beacon's halo, the beams from it (TachyonBeams.relays_at), for BeamRings. No more than the
## pilot's sensors tell: in a halo they detect the beacons at both ends.
var relays := PackedInt64Array()

var _ship: Ship


func _init(ship: Ship) -> void:
	_ship = ship


## Server, each tick: measures when due and tells the pilot's client.
func server_tick(tick: int) -> void:
	if not System.falls_due(tick + _ship.ship_id, INTERVAL_TICKS, _ship.step_ticks):  # Ships take turns.
		return
	var system := _ship.get_current_system()
	if system == null or system.beams.list().is_empty():
		return  # A ship changes zone as a new node: it starts with no signal.
	sense()
	var pilot := _ship.remote_pilot()
	# Only a client that has confirmed it has this ship: an RPC to a node it
	# lacks fails.
	if pilot and pilot.multiplayer_id in _ship.multiplayer.get_peers() \
			and _ship.interest.confirmed.has(pilot.multiplayer_id):
		_ship._receive_beam.rpc_id(pilot.multiplayer_id, strength, toward, relays)


## Server: measures it now.
func sense() -> void:
	var system := _ship.get_current_system()
	var found := system.beams.signal_at(_ship.global_position, _ship.sensor, -_ship.global_basis.z) if system else {}
	receive(found.get("strength", 0.0), found.get("toward", Vector3.ZERO),
			system.beams.relays_at(_ship.global_position) if system and _ship.sensor else PackedInt64Array())


## The pilot's client: what the server measured.
func receive(new_strength: float, new_toward: Vector3, new_relays := PackedInt64Array()) -> void:
	strength = new_strength
	toward = new_toward
	relays = new_relays
