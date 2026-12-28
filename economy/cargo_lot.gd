class_name CargoLot
extends RefCounted
## Units of one good in a hold that one payer bought, and what they paid (#97; owner,
## 2026-12-27: cargo belongs to whoever paid for it, whichever ship carries it). Plain
## data: CargoHold keeps them, ObjectRecord.Cargo carries them, ObjectSave saves them.
##
## A hold's units in no lot are the ship's owner's, bought at the normal price
## (CargoHold.settle): all cargo from before this, supplies, and a station's stock.

## Who gets the money when it is sold. Saves store the number: add new kinds at the end.
## PILOT: an NPC with a ship of its own.
enum Payer { PLAYER, PILOT, FACTION, STATION }

var good_id: StringName
var payer := Payer.FACTION
## A player ID, pilot ID, faction ID or a station's object ID. 0: nobody.
var payer_id := 0
## The player (player ID) who bought it with their faction's money, whose limit it
## counts against until it is sold (Economy.free_cargo); 0: nobody.
var buyer_id := 0
var units := 0
## What all its units cost, in credits.
var paid := 0


static func of(kind: Payer, id: int, buyer := 0) -> CargoLot:
	var lot := CargoLot.new()
	lot.payer = kind
	lot.payer_id = id
	lot.buyer_id = buyer
	return lot


## This lot's payer and buyer, with [param count] units of [param good] that cost [param cost].
func with(good: StringName, count: int, cost: int) -> CargoLot:
	var lot := of(payer, payer_id, buyer_id)
	lot.good_id = good
	lot.units = count
	lot.paid = cost
	return lot


func copy() -> CargoLot:
	return with(good_id, units, paid)


func paid_by(other: CargoLot) -> bool:
	return payer == other.payer and payer_id == other.payer_id


## Takes [param count] units (all of them at most) out, with their part of the cost at the
## average price, rounded down: what is left keeps the rest, so no credit of it is lost.
func split(count: int) -> CargoLot:
	count = clampi(count, 0, units)
	# In parts: paid * count could pass an int64.
	@warning_ignore("integer_division")
	var cost := paid if count == units else (paid / units) * count + (paid % units) * count / units
	units -= count
	paid -= cost
	return with(good_id, count, cost)
