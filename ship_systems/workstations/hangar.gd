class_name HangarCapability
extends ConsoleCapability
## A console you launch from: a carrier's ready room (consoles slice 1, owner
## 2026-11-29: the Launch button becomes a console holding any number of
## characters). Pilots sitting at it launch with ShipLaunch, as passengers did:
## leaving the carrier vacates their seat. A deck-control console regulating
## busy launch and recovery traffic comes later (after turrets).


## Server: launches [param character], sitting at this console, from its
## carrier in a new fighter (ShipLaunch.launch). Returns why not, "" when
## launched.
func launch(character: Character, ids: WorldIds) -> String:
	var console := get_parent() as Console
	var carrier := console.ship() if console else null
	if carrier == null or character.current_console != console:
		return "not in this hangar"
	return ShipLaunch.launch(carrier, character, ids)
