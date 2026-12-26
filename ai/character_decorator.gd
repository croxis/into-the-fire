@tool
class_name CharacterDecorator
extends BTDecorator
## The base of the decorators in ai/tasks/. See CharacterAction, which it is kept like.

## The NetworkTime tick of the last look (look_due). Set to -1 to look at the next tick.
var looked_at := -1


## The character this tree runs for, or null.
func get_character() -> Character:
	return Character.find_for(agent)


## The ship that character is aboard, or null.
func get_ship() -> Ship:
	var character := get_character()
	return character.current_ship if character else null


## The world that character is in, or null.
func get_galaxy() -> Galaxy:
	return Galaxy.find_for(get_character())


## Whether [param ticks] have passed since this last said so: for a task that is
## ticked every tick but looks round more seldom. True at first, and after the
## clock was set back (a loaded save).
func look_due(ticks: int) -> bool:
	var now := NetworkTime.tick
	if looked_at >= 0 and now >= looked_at and now - looked_at < ticks:
		return false
	looked_at = now
	return true
