class_name CapitalDock
extends Area3D
## A port where a capital ship docks at a station, and stays in the world
## (small craft go into a bay and are gone: DockingPolicy.bays_of). Its place
## in the scene is the port's face, and it faces out along its -Z, so a ship
## comes in nose first, flying along its +Z, until its hull touches this area;
## the ship's own CapitalDocking then holds it here.
##
## Put it on a part of the station that doesn't turn: a ship on a
## RotatingSection would have to be swung round with it.
##
## Deck control runs it as a lane of its own (DeckControl): one ship at a time,
## and only the one it cleared.

## How much of its hull, and of each of its systems, a docked ship gets back
## each second (placeholder): no credits, but Machined Parts from its station's hold (RepairParts).
@export var repair_per_second := 0.01


## The station it is part of.
func station() -> Ship:
	return SpaceObject.owning(self) as Ship


## The port in its station's frame: position and turn only.
func on_station() -> Transform3D:
	var to_station := station().global_transform.orthonormalized().affine_inverse()
	return to_station * global_transform.orthonormalized()


## Out of the port, in system space.
func out() -> Vector3:
	return -global_basis.z.normalized()


## The ships touching it, not its station. A capital's hull may be bodies below
## the ship (the Hyperion's all are), so each body is asked whose it is.
func ships_touching() -> Array[Ship]:
	var found: Array[Ship] = []
	var own := station()
	for body in get_overlapping_bodies():
		var ship := (body if body is Ship else SpaceObject.owning(body)) as Ship
		if ship and ship != own and not ship in found:
			found.append(ship)
	return found
