class_name Production
extends SpaceObjectComponent
## A station's production module (economy slice 4, #32): runs one Recipe X4
## style (owner, 2026-12-19). A cycle starts only when every input is in its
## object's CargoHold and its outputs will fit there once the inputs are out;
## it takes the inputs as it starts and gives the outputs after the recipe's
## cycle time. A hold filled meanwhile keeps the finished cycle waiting for
## room: the station stalls. The Market's prices follow the hold by themselves.
##
## Server only, run by the EconomyTick once a minute of game time with the
## time that passed (run); nothing ticks it on clients, which see only the
## market. A scene node, so every machine's component list is the same; the
## scenario picks its recipe (ScenarioShip.production_recipes), empty: idle.
## Its progress is saved (progress, restore; ObjectSave's object_production):
## the inputs of a cycle under way are gone from the hold, so a cycle restarted
## on load would lose them.

enum State {
	IDLE,  ## No recipe.
	WAITING_INPUTS,  ## Not every input in stock.
	RUNNING,  ## A cycle under way.
	HOLD_FULL,  ## No room for its outputs: a finished cycle waits, or none can start.
}

## Most cycles one run finishes: a recipe much shorter than a tick stays bounded.
const MAX_CYCLES_PER_RUN := 1000

## Where recipes and goods are looked up. Null: its hold's (the game's Content by default).
var content: ContentRegistry
## Its recipe's content ID; empty for none.
var recipe_id: StringName
## Its recipe, or null (none, or not a recipe).
var recipe: Recipe
## A cycle is under way: its inputs are taken.
var running := false
## Game seconds into the cycle under way.
var elapsed := 0.0

## The hold it works from: its object's CargoHold. Tests set their own.
var hold: CargoHold:
	get:
		if _hold == null and object:
			_hold = object.cargo
		return _hold
	set(value):
		_hold = value
var _hold: CargoHold
var _hold_full := false
## A save's progress (restore), kept until the recipe is set.
var _saved := {}


## Server: runs [param id] (a recipe's content ID; empty: none). A save's
## progress (restore) carries on if it was of the same recipe; else it starts
## afresh (inputs of a cycle a save had under way for another recipe are lost).
func set_recipe(id: StringName) -> void:
	recipe_id = id
	recipe = _registry().recipe(id) if id != &"" else null
	if recipe and not recipe.problems(_registry()).is_empty():
		push_error("Production on %s: recipe %s: %s" % [_label(), id, "; ".join(recipe.problems(_registry()))])
		recipe = null  # A good it names is missing: its outputs would vanish.
	running = false
	elapsed = 0.0
	_hold_full = false
	if recipe and not _saved.is_empty() and _saved.recipe == id:
		running = _saved.running
		elapsed = _saved.elapsed
	elif not _saved.is_empty() and _saved.running:
		Log.log(["Production on ", _label(), ": the cycle of ", _saved.recipe, " a save had under way is",
				" dropped for ", id if id else &"none"], Log.MessageType.WARNING)
	_saved = {}


## What it is doing.
func state() -> State:
	if recipe == null:
		return State.IDLE
	if _hold_full:
		return State.HOLD_FULL
	return State.RUNNING if running else State.WAITING_INPUTS


## Server: [param seconds] of game time pass. Returns the cycles finished.
func run(seconds: float) -> int:
	if recipe == null or hold == null:
		return 0
	var left := seconds
	var done := 0
	while done < MAX_CYCLES_PER_RUN:
		if not running and not _start():
			break
		var need := recipe.cycle_seconds - elapsed
		if left < need:
			elapsed += left
			break
		left -= need
		elapsed = recipe.cycle_seconds
		if not _deliver():
			break
		done += 1
	return done


## What a save keeps: {recipe, running, elapsed}.
func progress() -> Dictionary:
	return {"recipe": recipe_id, "running": running, "elapsed": elapsed}


## Takes back what a save kept (progress); it applies once the recipe is set
## (set_recipe), which comes from the scenario.
func restore(saved: Dictionary) -> void:
	_saved = {"recipe": StringName(saved.recipe), "running": bool(saved.running),
			"elapsed": float(saved.elapsed)}
	if recipe_id == _saved.recipe and recipe:
		set_recipe(recipe_id)


## Starts a cycle if every input is in stock and the outputs fit in the room
## the inputs leave: takes the inputs.
func _start() -> bool:
	_hold_full = false
	for id in recipe.inputs:
		if hold.units(id) < recipe.inputs[id]:
			return false
	if not hold.is_infinite() and _volume(recipe.outputs) > hold.free_m3() + _volume(recipe.inputs) + 1.0e-6:
		_hold_full = true
		return false
	for id in recipe.inputs:
		hold.remove(id, recipe.inputs[id])
	running = true
	elapsed = 0.0
	return true


## Puts a finished cycle's outputs in the hold, all or none.
func _deliver() -> bool:
	if not hold.is_infinite() and _volume(recipe.outputs) > hold.free_m3() + 1.0e-6:
		_hold_full = true
		return false
	_hold_full = false
	for id in recipe.outputs:
		var added := hold.add(id, recipe.outputs[id])
		if added < recipe.outputs[id]:  # Only float slack between the fit check and add.
			Log.log(["Production on ", _label(), ": room for ", added, " of ", recipe.outputs[id], " ", id],
					Log.MessageType.WARNING)
	running = false
	elapsed = 0.0
	return true


func _volume(goods: Dictionary[StringName, int]) -> float:
	var total := 0.0
	for id in goods:
		total += goods[id] * hold.unit_volume(id)
	return total


func _registry() -> ContentRegistry:
	if content:
		return content
	if hold and hold.content:
		return hold.content
	return Content.registry


func _label() -> String:
	return String(object.name) if object else String(name)
