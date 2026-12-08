class_name WaveRules
extends Resource
## How a scenario's enemy waves come (PvE, owner 2026-12-07): who they are,
## how many, and when. Read by the WaveDirector on the server. Numbers are
## placeholders the owner tunes in the Inspector.
##
## Wave N (from 1) brings base_fighters + fighters_per_wave x N fighters; from
## carrier_from_wave, every carrier_every-th wave also brings a carrier, which
## launches pilots_per_carrier more. The next wave comes break_seconds after the
## last enemy of the current one is gone, or max_wave_seconds after it arrived,
## whichever is first.

## The enemy ships' faction (by name in the scenario).
@export var faction := "Raiders"
## Their pilots' faction: a wing, since only wing pilots fly patrols and
## intercepts (CrewOrders.can_do). Its fighters fly under it too.
@export var pilot_faction := "Raider Wing"
@export var fighter_id: StringName = &"b5:raider_fighter"
@export var carrier_id: StringName = &"b5:raider_carrier"
@export var base_fighters := 2
@export var fighters_per_wave := 1
@export var carrier_from_wave := 3
@export var carrier_every := 3
## Pilots aboard each carrier, for it to launch (ShipLaunch).
@export var pilots_per_carrier := 4
## From the world's start to the first wave.
@export var first_wave_seconds := 30.0
@export var break_seconds := 60.0
@export var max_wave_seconds := 300.0
## How fast arrivals leave the exit vortex, metres per second.
@export var exit_speed := 200.0
## The jump gate they come through (its ship_name), or empty for the first gate.
@export var gate_name := ""
## The ship they are sent to attack (its ship_name in the scenario).
@export var target_name := "Babylon 5"


## Fighters arriving in wave [param wave] (from 1).
func fighters_in(wave: int) -> int:
	return maxi(0, base_fighters + fighters_per_wave * wave)


## Carriers arriving in wave [param wave] (from 1).
func carriers_in(wave: int) -> int:
	if wave < carrier_from_wave or carrier_every <= 0:
		return 0
	return 1 if (wave - carrier_from_wave) % carrier_every == 0 else 0
