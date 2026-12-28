class_name DiscordAdmin
extends Node
## The dedicated server's Discord bot: admins run commands from a Discord server
## (guild) and the server answers. Started by entry.gd when LaunchOptions
## wants_discord_bot(), i.e. a token file is set.
##
## Commands today: /status. Every command is checked here, on the server, against
## the admin list from server.cfg (discord_admins). Discord's own permissions are
## not relied on. The token is read from a file and never logged.
##
## The bot is discord.gd (addons/discord_gd), which runs on the main thread and
## needs no extra process. Pure helpers are static, so tests need no network.

const STATUS_COMMAND := "status"
const DESCRIPTION := "Show the server's status (admins only)"

var bot: DiscordBot
var _guild_id := ""
var _admins := PackedStringArray()
## () -> String: the status line /status shows. Read when the command runs.
var _status: Callable


## The bot token from [param path], without surrounding whitespace. Empty when the
## file is missing or unreadable. Never logged.
static func read_token(path: String) -> String:
	if path.is_empty() or not FileAccess.file_exists(path):
		return ""
	var file := FileAccess.open(path, FileAccess.READ)
	if file == null:
		return ""
	return file.get_as_text().strip_edges()


## True when [param user_id] is one of [param admins]. An empty ID is never an admin.
static func is_admin(user_id: String, admins: PackedStringArray) -> bool:
	return not user_id.is_empty() and user_id in admins


## The reply to a slash command, as discord.gd's reply() takes it. Only /status is
## known; anything else, a DM, or a non-admin gets a refusal. [param user_id] is the
## member who ran it.
static func command_reply(command: String, in_guild: bool, user_id: String,
		admins: PackedStringArray, status: String) -> Dictionary:
	if command != STATUS_COMMAND:
		return {"content": "Unknown command.", "ephemeral": true}
	if not in_guild:
		return {"content": "Use /status in a server.", "ephemeral": true}
	if not is_admin(user_id, admins):
		return {"content": "Only server admins can use this.", "ephemeral": true}
	return {"content": status, "ephemeral": true}


## The one-line status: the game, its world, players connected, and whether the world is paused.
static func status_text(game: String, world: String, players: int, paused: bool) -> String:
	return "%s, world %s: %d player%s connected, %s." % [
		game, world, players, "" if players == 1 else "s", "paused" if paused else "running"]


## Connects the bot with [param token] and serves [param guild_id] (empty: global
## commands, slow to appear). [param status] supplies the /status line.
func start(token: String, guild_id: String, admins: PackedStringArray, status: Callable) -> void:
	_guild_id = guild_id
	_admins = admins
	_status = status
	if admins.is_empty():
		Log.log(["Discord bot: no discord_admins set, so every command is refused"], Log.MessageType.WARNING)
	bot = DiscordBot.new()
	bot.TOKEN = token
	add_child(bot)
	bot.interaction_create.connect(_on_interaction)
	# Commands are registered once READY has given the application ID. The bot's own
	# handler is connected first, so it has run by the time this one does.
	bot.gateway.dispatch_event_received.connect(_on_dispatch)
	bot.login()


func _on_dispatch(event_name: String, _data: Dictionary) -> void:
	if event_name == "READY":
		_register_commands()


func _register_commands() -> void:
	var command := ApplicationCommand.new({"name": STATUS_COMMAND, "description": DESCRIPTION})
	var result = await bot.register_commands([command], _guild_id)
	if typeof(result) == TYPE_ARRAY:
		Log.log(["Discord bot: commands registered", " in guild " + _guild_id if _guild_id else " (global)"],
				Log.MessageType.INFO)
	else:
		Log.log(["Discord bot: could not register commands: ", result], Log.MessageType.WARNING)


func _on_interaction(_bot: DiscordBot, interaction: DiscordInteraction) -> void:
	if not interaction.is_command():
		return
	var user_id := ""
	if interaction.in_guild():
		user_id = str(interaction.member.get("user", {}).get("id", ""))
	var name := str(interaction.data.get("name", ""))
	var status: String = _status.call() if _status.is_valid() else ""
	var reply := command_reply(name, interaction.in_guild(), user_id, _admins, status)
	if not is_admin(user_id, _admins) and interaction.in_guild():
		Log.log(["Discord bot: refused /", name, " from user ", user_id], Log.MessageType.WARNING)
	elif name == STATUS_COMMAND and interaction.in_guild():
		Log.log(["Discord bot: /", name, " from admin ", user_id], Log.MessageType.INFO)
	await interaction.reply(reply)
