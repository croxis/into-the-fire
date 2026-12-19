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
	if max_price < base_price:
		out.append("max price %d is below base price %d" % [max_price, base_price])
	return out
