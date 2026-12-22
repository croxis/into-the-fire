class_name Account
extends RefCounted
## Where credits live (economy): whole credits in an int64, never fractions,
## held for one owner. Only a Ledger changes a balance, and every change is a
## logged transfer. Server only, part of WorldState (Economy.ledger).

## Who an account belongs to. A player's wallet follows their player ID for
## good; an NPC's follows its pilot ID. A station has two funds (FUND_*). ESCROW:
## a posted reward waiting to be earned, by objective ID (ObjectiveBoard).
## Saves store the number: add new kinds at the end.
enum Owner { PLAYER, CHARACTER, FACTION, STATION, ESCROW }

## A station's day-to-day money (docking fees in, wages and upkeep out).
const FUND_OPERATING := &"operating"
## A station's money for building and upgrades.
const FUND_BUILD := &"build"

## Unique in its ledger, never reused; 0 means none.
var id := 0
var owner_kind := Owner.PLAYER
var owner_id := 0
## Which of its owner's funds this is: empty for a wallet or a treasury.
var fund := &""
## Credits, whole and never negative.
var balance := 0


func to_data() -> Dictionary:
	return {"id": id, "owner_kind": owner_kind, "owner_id": owner_id, "fund": fund,
			"balance": balance}


static func from_data(data: Dictionary) -> Account:
	var a := Account.new()
	a.id = data.get("id", 0)
	a.owner_kind = data.get("owner_kind", Owner.PLAYER)
	a.owner_id = data.get("owner_id", 0)
	a.fund = StringName(data.get("fund", &""))
	a.balance = data.get("balance", 0)
	return a
