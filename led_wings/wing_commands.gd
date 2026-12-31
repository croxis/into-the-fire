class_name WingCommands
extends RefCounted
## Console commands (LimboConsole, the ` key) for wings (LedWings). "wing" stands in for the
## wing menu until slice 5 of documentation/wing_leaders.md: it sends the server the same requests, so a
## joined player may use it too, and the answers come on the HUD. "player_rank" is the host's, for playtests.

var _galaxy: Galaxy


func _init(galaxy: Galaxy) -> void:
	_galaxy = galaxy


## Adds the commands to the console (once per run: entry.gd).
func register() -> void:
	LimboConsole.register_command(wing, "wing",
			"Lead a wing: wing summon | form [pilot] | home [pilot]. Fly in one: wing join <leader> | leave")
	LimboConsole.register_command(player_rank, "player_rank",
			"Give a player a rank, for playtests: player_rank Anna Lieutenant (host only)")


func wing(action: String, who := "") -> void:
	var asks := _galaxy.led_wings
	match action:
		"summon":
			asks.request_summon.rpc_id(1)
		"form", "home":
			var pilot := _pilot_called(who) if who else null
			if who and pilot == null:
				LimboConsole.warn("No pilot called %s in sight" % who)
				return
			asks.request_order.rpc_id(1, LedWings.Order.FORM_UP if action == "form" else LedWings.Order.RETURN_TO_BASE,
					pilot.pilot_id if pilot else 0)
		"join":
			asks.request_join.rpc_id(1, who)
		"leave":
			asks.request_leave.rpc_id(1)
		_:
			LimboConsole.warn("wing summon | form [pilot] | home [pilot] | join <leader> | leave")


## False when refused.
func player_rank(player: String, rank: String) -> bool:
	if not _galaxy.multiplayer.is_server():
		LimboConsole.warn("Only the host can give ranks")
		return false
	for c in _galaxy.zones.characters():
		if c.is_player() and not c.is_queued_for_deletion() and String(c.name).nocasecmp_to(player) == 0:
			if _galaxy.merit.set_rank(c, rank):
				LimboConsole.info("%s is a %s now" % [c.name, rank])
				return true
			LimboConsole.warn("Ranks: %s" % ", ".join(c.faction.get_ranks() if c.faction else PackedStringArray()))
			return false
	LimboConsole.warn("No player called %s in the world" % player)
	return false


## An NPC or player this machine knows of whose name, or a word of it, begins with [param who]:
## one beside us sooner than somebody further off, as only the server knows who is in the wing.
func _pilot_called(who: String) -> Character:
	var me := _galaxy.zones.player_character(LocalGameManager.player_id)
	var best: Character = null
	var nearest := INF
	for c in _galaxy.zones.characters():
		if c.is_queued_for_deletion():
			continue
		for part in [String(c.name)] + Array(String(c.name).split(" ")):
			if part.to_lower().begins_with(who.to_lower()):
				var away := 1e12  # In another system, or none: still found when nobody is nearer.
				if me and me.current_ship and c.current_ship \
						and System.find_for(me.current_ship) == System.find_for(c.current_ship):
					away = me.current_ship.global_position.distance_to(c.current_ship.global_position)
				if away < nearest:
					nearest = away
					best = c
	return best
