class_name Recipe
extends Resource
## One production cycle, X4 style (owner, 2026-12-19): takes inputs, and after
## cycle_seconds gives outputs. Content (kind "recipe", e.g.
## b5:make_foodstuffs), reached through ContentRegistry.recipe. Goods are named
## by content ID, with whole units. Nothing runs recipes yet (slice 4, #32).

@export var display_name := ""
## Good content ID -> units taken per cycle. May be empty (a raw source).
@export var inputs: Dictionary[StringName, int] = {}
## Good content ID -> units made per cycle.
@export var outputs: Dictionary[StringName, int] = {}
## Game time per cycle. The economy runs on play time and pauses with the
## server (owner, 2026-12-18).
@export var cycle_seconds := 60.0


## What is wrong with it, checked against [param registry]'s goods; empty when
## nothing is.
func problems(registry: ContentRegistry) -> PackedStringArray:
	var out: PackedStringArray = []
	if display_name.is_empty():
		out.append("no display name")
	if outputs.is_empty():
		out.append("makes nothing")
	if cycle_seconds <= 0.0:
		out.append("cycle time %s s is not above 0" % cycle_seconds)
	for side: Dictionary in [inputs, outputs]:
		for id: StringName in side:
			if registry.get_kind(id) != &"good":
				out.append("%s is not a good" % id)
			if int(side[id]) < 1:
				out.append("%s: %d units, at least 1" % [id, side[id]])
	return out
