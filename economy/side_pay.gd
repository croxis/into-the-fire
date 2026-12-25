class_name SidePay
extends RefCounted
## Server: what a side pays its players for (#76: KillPay, EscortPay). Its top faction's
## treasury pays (owner, 2026-12-24): Earthforce's and the Colonies' own are empty. One
## that can't cover it pays nothing, and the player is told. With an empty treasury
## (Raiders, the arenas) no kill pay is on offer, so nothing is said at each kill.


static func treasury(galaxy: Galaxy, side: Faction) -> Account:
	return galaxy.state.economy.treasury(side.top_faction)


## A line on the HUD of player [param player_id], wherever they are.
static func tell(galaxy: Galaxy, player_id: int, text: String) -> void:
	var who := galaxy.zones.player_character(player_id)
	if who and who.current_ship:
		ShipLaunch.tell(who.current_ship, who, text)
