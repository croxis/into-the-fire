class_name BodyEconomy
extends Resource
## A planet's, moon's or habitat's economy (economy slice 5, #33; owner,
## 2026-12-19): its static population sets its supply and demand. It runs no
## recipes:
## - demand = population x the good's per-capita need;
## - supply = population x the good's per-capita output, only for a good whose
##   resource tag the body has, times an efficiency rising with log(population).
## So a colony of a thousand imports food and a world of a million exports it.
## Players trade with it only at its orbital trade station (PlanetMarket), whose
## stock moves toward what this implies.
##
## Keyed by body ID (a CelestialBody's id in its system, e.g. europa), kept
## out of the kepler addon: a Scenario lists them (Scenario.bodies). Later,
## factions may know different tags for the same body (surveying).

## The body it is: a CelestialBody id in its system.
@export var body_id: StringName
## People living there (static for now: colony growth comes later). A ship or
## station has the same field (SpaceObject.civilian_population): Babylon 5's
## people live on the station, and count here too (with_people).
@export var civilian_population := 0
## What can be got there (Good.resource_tag), e.g. water_ice.
@export var resource_tags: Array[StringName] = []
## Goods it neither needs nor makes: it covers them itself, unmodelled
## (Babylon 5's food, owner 2026-12-19).
@export var unmodelled: Array[StringName] = []
## The population at which efficiency is 1: log10(population) / log10(this).
## A placeholder: a thousand works at half, a million at full, a billion at 1.5.
@export var full_efficiency_population := 1_000_000
## Hours of its net flow its station wants in stock (its market target). A
## placeholder.
@export var stock_hours := 4.0


## How well it works its resources: log10(population) / log10(full), 0 for
## one person or none.
func efficiency() -> float:
	if civilian_population <= 1 or full_efficiency_population <= 1:
		return 0.0
	return log(float(civilian_population)) / log(float(full_efficiency_population))


## Whether it trades [param good_id] at all (unmodelled ones it doesn't).
func models(good_id: StringName) -> bool:
	return not unmodelled.has(good_id)


## Units of [param good] its people use in an hour of game time.
func demand_per_hour(good: Good) -> float:
	return civilian_population * good.need_per_capita_hour


## Units of [param good] it makes in an hour of game time: none without the
## good's resource tag.
func supply_per_hour(good: Good) -> float:
	if good.resource_tag == &"" or not resource_tags.has(good.resource_tag):
		return 0.0
	return civilian_population * good.output_per_capita_hour * efficiency()


## Supply less demand, an hour: above 0 it exports, below it imports.
func net_per_hour(good: Good) -> float:
	return supply_per_hour(good) - demand_per_hour(good)


## The stock of [param good] its station wants: stock_hours of its net flow,
## whole units.
func target(good: Good) -> int:
	return ceili(absf(net_per_hour(good)) * stock_hours - 1.0e-9)


## It with [param people] more living on its station (SpaceObject.
## civilian_population: Babylon 5's): a copy, as scenarios share these; itself
## for none.
func with_people(people: int) -> BodyEconomy:
	if people <= 0:
		return self
	var out: BodyEconomy = duplicate()
	out.civilian_population += people
	return out
