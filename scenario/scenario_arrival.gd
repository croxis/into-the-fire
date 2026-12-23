class_name ScenarioArrival
extends Resource
## Ships that keep coming while a world runs (Scenario.arrivals): a new one like
## [member ship] every so often, in hyperspace, a little way off a tachyon beam
## (ShipArrivals). The Sandbox's Raider carriers (#60; owner, 2026-12-22: the
## Raiders always come back, until more organic systems exist).

## Its name in saves, which keep its countdown: unique in the scenario, and
## changing it starts the countdown afresh.
@export var name := ""
## What comes: its crew, hangar stock and funds, as for a ship there from the
## start (it may be the same resource). Its position is not used, and a number
## is added to its name ("Raider Carrier 2").
@export var ship: ScenarioShip
## Game time between them, and from the world's start to the first.
@export var every_seconds := 3600.0
## None comes while its faction has this many ships of that type, wherever they
## are from; it tries again an [member every_seconds] later. 0: no limit (owner).
@export var limit := 0
## How far from the middle of a beam, metres: beyond the 3 km at which ships
## following the beam could see it, within the 3,674 m at which the Raider
## carrier's own sensor still reads the beam (TachyonBeams.REACH_M x sqrt(1.5)).
@export var beam_distance := 3300.0
