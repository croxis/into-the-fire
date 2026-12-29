class_name DiscordAdmin
extends Node
## The dedicated server's Discord bot: admins run commands from a Discord server
## (guild) and the server answers. Started by entry.gd when LaunchOptions
## wants_discord_bot(), i.e. a token file is set.
##
## Commands: /status, open to anyone in the guild, and /faction_leader (FactionLeaders),
## for admins (ADMIN_ONLY). An admin command's sender is checked here, on the server, against the admin list from server.cfg (discord_admins);
## Discord's own permissions are not relied on. The token is read from a file and never logged.
##
## The bot is discord.gd (addons/discord_gd), which runs on the main thread and
## needs no extra process. Pure helpers are static, so tests need no network.

const STATUS_COMMAND := "status"
const LEADER_COMMAND := "faction_leader"
## The commands only an admin may run.
const ADMIN_ONLY: Array[String] = [LEADER_COMMAND]
## Each command's description, as Discord shows it. Every command is registered.
const DESCRIPTIONS := {
	"status": "Show the server's address, players online, uptime and world time",
	"faction_leader": "Make a player a faction's leader (admins only); without a player, show who leads it",
}

var bot: DiscordBot
var _guild_id := ""
var _admins := PackedStringArray()
## Command name -> (options: Dictionary) -> String: runs the command and gives the reply text.
## Options are what the sender filled in, by name.
var _texts := {}


func _init() -> void:
	# An empty server pauses the tree. The bot's gateway is polled from _process, so
	# this node must keep running while paused: otherwise /status goes unanswered and
	# heartbeats stop, and Discord shows the bot offline.
	process_mode = Node.PROCESS_MODE_ALWAYS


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


## The reply to a slash command, as discord.gd's reply() takes it. [param text] is the
## command's reply, "" for a command the bot does not know. Outside a server (a DM)
## there is no server to report on, so it is refused.
static func command_reply(command: String, in_guild: bool, text: String) -> Dictionary:
	if text.is_empty():
		return {"content": "Unknown command.", "ephemeral": true}
	if not in_guild:
		return {"content": "Use /%s in a server." % command, "ephemeral": true}
	return {"content": text, "ephemeral": true}


## Connects the bot with [param token] and serves [param guild_id] (empty: global
## commands, slow to appear). [param texts] maps each command name to a Callable that
## gives its reply text from its options (see DESCRIPTIONS for the names).
func start(token: String, guild_id: String, admins: PackedStringArray, texts: Dictionary) -> void:
	_guild_id = guild_id
	_admins = admins
	_texts = texts
	if admins.is_empty():
		Log.log(["Discord bot: no discord_admins set, so admin commands are refused"], Log.MessageType.WARNING)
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


## Every command as Discord is told of it, with its options. Untyped: the addon's
## register_commands puts dictionaries in their place.
static func commands() -> Array:
	var out := []
	for command_name: String in DESCRIPTIONS:
		var command := ApplicationCommand.new({"name": command_name, "description": DESCRIPTIONS[command_name]})
		if command_name == LEADER_COMMAND:
			command.add_option(_text_option("faction", "The faction's name", true))
			command.add_option(_text_option("player", "The player's name in the game", false))
		out.append(command)
	return out


## Without the empty fields the addon adds as null, which Discord's API need not accept.
static func _text_option(option_name: String, about: String, required: bool) -> Dictionary:
	var option := ApplicationCommand.string_option(option_name, about, {"required": required})
	for key: String in option.keys():
		if option[key] == null:
			option.erase(key)
	return option


func _register_commands() -> void:
	var result = await bot.register_commands(commands(), _guild_id)
	if typeof(result) == TYPE_ARRAY:
		Log.log(["Discord bot: commands registered", " in guild " + _guild_id if _guild_id else " (global)"],
				Log.MessageType.INFO)
	else:
		Log.log(["Discord bot: could not register commands: ", result], Log.MessageType.WARNING)


func _on_interaction(_bot: DiscordBot, interaction: DiscordInteraction) -> void:
	if not interaction.is_command():
		return
	var name := str(interaction.data.get("name", ""))
	await interaction.reply(answer(name, user_id_of(interaction.member), interaction.in_guild(),
			options_of(interaction.data)))


## Runs [param command] for Discord user [param user_id] and gives the reply. One they may not
## run, or sent outside a server, does nothing.
func answer(command: String, user_id: String, in_guild: bool, options: Dictionary) -> Dictionary:
	var producer: Callable = _texts.get(command, Callable())
	if not producer.is_valid():
		return command_reply(command, in_guild, "")
	if in_guild and command in ADMIN_ONLY and not is_admin(user_id, _admins):
		Log.log(["Discord bot: /", command, " refused: user ", user_id, " is not an admin"], Log.MessageType.WARNING)
		return {"content": "Only this server's admins can use /%s." % command, "ephemeral": true}
	if not in_guild:
		return command_reply(command, false, "refused")  # Not run: a DM has no server.
	Log.log(["Discord bot: /", command, " run"], Log.MessageType.INFO)
	return command_reply(command, true, producer.call(options))


## The Discord user ID of a guild [param member] (DiscordInteraction.member), or "".
static func user_id_of(member: Dictionary) -> String:
	var user: User = member.get("user")
	return user.id if user else ""


## The options filled in, by name, of an interaction's [param data].
static func options_of(data: Dictionary) -> Dictionary:
	var out := {}
	for option: Dictionary in data.get("options", []):
		out[option.name] = option.get("value")
	return out
