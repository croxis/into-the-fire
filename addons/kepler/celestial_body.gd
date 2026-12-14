@tool
class_name CelestialBody
extends Resource
## One body of a [CelestialSystem]: a star, planet, moon, or a point on rails
## such as a station or jump gate (mass 0: it has no sphere of influence).

@export var id: StringName
## The body it orbits. Empty for the system's root (its star), which sits at
## the system's origin.
@export var parent_id: StringName
## Mass in [member mass_unit]: solar masses for stars, Earth or Jupiter masses
## for planets, kilograms for anything small.
@export var mass := 0.0
@export var mass_unit := Kepler.MassUnit.KILOGRAMS
@export var radius_km := 0.0
## Its orbit round the parent. Null for the root, and for a body riding its
## parent at [member offset].
@export var orbit: OrbitElements
## With no orbit: how far it rides from its parent, in metres (Godot axes,
## fixed), moving exactly with it: a jump gate beside a station. Its parent
## needs no mass.
@export var offset := Vector3.ZERO
## How fast its orbit runs against game time: 1 is real time, 0 holds it where
## its elements put it at the epoch (planets, for now).
@export var time_scale := 1.0
## Whether ships inside its sphere of influence feel its gravity. Off for a
## star while its planets are fixed: ships would fall sunward while the
## planets stayed put.
@export var pulls_ships := true
## Radius of the body's own reference frame, in km; 0 for none. Inside it,
## "stopped" means moving with this body (a station or a jump gate), though
## gravity is still that of the sphere of influence the ship is in. A frame
## may hold the frames of bodies riding it (a gate beside a station): the
## nearest body wins (Ephemeris.reference_body_at).
@export var reference_radius_km := 0.0
## Tidally locked: the body turns once per orbit, so one face always looks at its
## parent. That face is the body's -Z, longitude 0 of its map (see
## BodyLook.map_center_longitude_deg); its spin axis is the orbit's normal. Off for a body that spins on its own
## (drawn upright, as bodies are for now). See [method Ephemeris.orientation_of].
@export var tidal_lock := false


func gm() -> float:
	return Kepler.gm(mass, mass_unit)
