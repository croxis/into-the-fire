class_name ServerInfo
extends RefCounted
## The text a dedicated server posts to Discord: the /b5info block and the start,
## join, leave and pause messages. Pure text, so it is unit tested without Discord.
##
## The public address is shown as the server.cfg sets it (public_address). The
## password is never part of any of this.


## Seconds as "HH:MM:SS", with "D days" in front from a day on. Negative counts as 0.
static func duration_text(seconds: int) -> String:
	var total := maxi(seconds, 0)
	var days := total / 86400
	var clock := "%02d:%02d:%02d" % [(total % 86400) / 3600, (total % 3600) / 60, total % 60]
	return "%d day%s %s" % [days, "" if days == 1 else "s", clock] if days > 0 else clock


## The block /b5info and the start message show. [param uptime_seconds] is how long
## the server has run; [param world_seconds] is the game time the world has counted
## (its ticks, which a save keeps and a pause stops).
static func status_block(game: String, world: String, address: String, players: int,
		uptime_seconds: int, world_seconds: int, paused: bool) -> String:
	var connect := address if not address.is_empty() else "not set (public_address in server.cfg)"
	return "\n".join([
		"**%s**, world %s" % [game, world],
		"Connect: %s" % connect,
		"Players online: %d" % players,
		"Uptime: %s" % duration_text(uptime_seconds),
		"World time: %s" % duration_text(world_seconds),
		"Server: %s" % ("paused, nobody is connected" if paused else "running"),
	])


## The message for a player who has just logged in. [param returning]: their name
## was already in the world, so they are back, not new.
static func joined_text(player_name: String, returning: bool) -> String:
	return "%s is back." % player_name if returning else "%s joined for the first time." % player_name


static func left_text(player_name: String) -> String:
	return "%s left." % player_name


static func paused_text() -> String:
	return "Server paused: nobody is connected."
