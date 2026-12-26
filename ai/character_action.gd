@tool
class_name CharacterAction
extends BTAction
## The base of the actions in ai/tasks/: finds the character its tree runs for, and
## that character's ship and world, and spaces out costly looks.
##
## CharacterCondition and CharacterDecorator are the same for LimboAI's other two
## kinds of task. GDScript has no mixins, so keep the three alike. They are not in
## ai/tasks/ because LimboAI's editor offers every script there as a task.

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
