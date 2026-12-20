class_name FightTree
extends RefCounted
## Test helper: has an NPC pilot look for a fight once, by running the fight
## tree (ai/trees/fight.tres) by hand.

const TREE := "res://ai/trees/fight.tres"


## True while it fights (the tree succeeds), false when it stood down.
static func think(character: Character) -> bool:
	return TreeRunner.of(load(TREE), character).tick() == BT.SUCCESS
