class_name Good
extends Resource
## Something traded and carried: water, ore, food (economy slice 2, #30).
## Content (kind "good", e.g. b5:water): game code asks the registry for it by
## ID (ContentRegistry.good), never by res:// path, so a mod can add or replace
## goods. Cargo is counted in whole units of a good (CargoHold).
##
## Prices are for X4-style linear pricing by stock (slice 3): a market full to
## its target stock sells at min_price, an empty one at max_price; base_price
## is the middle. Whole credits, at least 1.

@export var display_name := ""
## Hold space one unit takes, in cubic metres. Every good shares a hold's one
## pool (no separate ore or liquid storage; owner, 2026-12-19).
@export var volume_m3 := 1.0

## The smallest volume a unit may take: CargoHold fits units with a little
## floating point slack, which a smaller unit would slip through.
const MIN_VOLUME_M3 := 0.001
@export var base_price := 1
@export var min_price := 1
@export var max_price := 1

## Planets (economy slice 5, #33): units one person of a body's population
## uses in an hour of game time (BodyEconomy demand). 0: nobody needs it.
@export var need_per_capita_hour := 0.0
## Units one member of a ship's or station's crew uses in an hour of game time
## (LifeSupport, economy slice 6). Tuned freely: life support is a closed loop
## that loses little (owner, 2026-12-22). 0: not needed to live.
@export var need_per_crew_hour := 0.0
## Units one person makes in an hour of game time on a body with resource_tag,
## before the body's efficiency (BodyEconomy supply).
@export var output_per_capita_hour := 0.0
## The body resource tag it is made from (Europa's water_ice: water); empty:
## no body makes it, only recipes.
@export var resource_tag: StringName


## The price of one unit where [param stock] units are held against a target
## of [param target] (X4 linear pricing, slice 3): max_price when empty,
## min_price at or over the target, a straight line between, rounded to whole
## credits and never below 1. No target (0) prices as full: nobody wants it.
func price_at(stock: int, target: int) -> int:
	var fill := 1.0 if target <= 0 else clampf(float(stock) / target, 0.0, 1.0)
	return maxi(roundi(lerpf(max_price, min_price, fill)), 1)


## What is wrong with it, for a player or modder to read; empty when nothing is.
func problems() -> PackedStringArray:
	var out: PackedStringArray = []
	if display_name.is_empty():
		out.append("no display name")
	if volume_m3 < MIN_VOLUME_M3:
		out.append("volume %s m3 is below %s" % [volume_m3, MIN_VOLUME_M3])
	if min_price < 1:
		out.append("min price %d is below 1" % min_price)
	elif min_price > base_price:
		out.append("min price %d is above base price %d" % [min_price, base_price])
	if need_per_capita_hour < 0.0 or need_per_crew_hour < 0.0 or output_per_capita_hour < 0.0:
		out.append("per-capita need and output can't be negative")
	if max_price < base_price:
		out.append("max price %d is below base price %d" % [max_price, base_price])
	return out
