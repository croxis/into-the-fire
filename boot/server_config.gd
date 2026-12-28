class_name ServerConfig
extends RefCounted
## server.cfg: the settings a dedicated server (--server) starts with. Command-line
## flags override it.
##
## The file is a Godot ConfigFile with one [server] section. Each key is a flag
## name with "_" in place of "-": port = 2258 is --port=2258. Lines starting with
## ";" are comments; "#" is not a comment in this format. The server writes the
## defaults the first time it starts with no file there (see [method default_text]).
##
## Where the file lives: next to the exported game's executable, or in the project
## folder when running from the editor or from source. --config=PATH overrides that.
##
## Kept free of nodes so it can be unit tested with temporary files.

const FILE_NAME := "server.cfg"
const SECTION := "server"

## The keys the file may set. Each one becomes the flag of the same name.
const KEYS: Array[String] = [
	"game", "password", "port", "max_rewind", "pause_when_empty", "quiet_ticks",
	"save_dir", "no_save", "world", "scenario", "autosave", "absent_players",
	"absent_grace", "ledger_days",
	"discord_token_file", "discord_guild", "discord_admins", "discord_webhook_file",
	"public_address",
]


## Where the server's file is when --config is not given: next to the exported
## executable, else in the project folder ([param project_dir], with a trailing slash).
static func default_path(exported: bool, executable_path: String, project_dir: String) -> String:
	return (executable_path.get_base_dir() if exported else project_dir).path_join(FILE_NAME)


## The flags [param path] sets, as command-line arguments, and what it could not
## use: {"flags": PackedStringArray, "problems": PackedStringArray}. A missing file
## gives no flags and no problems. Values are passed on as text, so
## [method LaunchOptions.parse] checks them as it does command-line values.
static func read(path: String) -> Dictionary:
	var flags := PackedStringArray()
	var problems := PackedStringArray()
	if not FileAccess.file_exists(path):
		return {"flags": flags, "problems": problems}
	var cfg := ConfigFile.new()
	var err := cfg.load(path)
	if err != OK:
		problems.append("cannot read the file: %s" % error_string(err))
		return {"flags": flags, "problems": problems}
	for section in cfg.get_sections():
		if section != SECTION and section != "":
			problems.append("unknown section [%s]" % section)
	if not cfg.has_section(SECTION):
		return {"flags": flags, "problems": problems}
	for key in cfg.get_section_keys(SECTION):
		if key not in KEYS:
			problems.append("unknown setting %s" % key)
			continue
		var value = cfg.get_value(SECTION, key)
		var flag := "--" + key.replace("_", "-")
		if typeof(value) == TYPE_BOOL and key == "pause_when_empty":
			flags.append(flag + ("=on" if value else "=off"))
		elif typeof(value) == TYPE_BOOL:
			if value:
				flags.append(flag)
		elif typeof(value) in [TYPE_NIL, TYPE_ARRAY, TYPE_DICTIONARY]:
			problems.append("%s must be a single value" % key)
		else:
			flags.append("%s=%s" % [flag, str(value)])
	return {"flags": flags, "problems": problems}


## Writes [method default_text] to [param path] if there is no file there. Returns
## the error when it could not write (the server then starts on its defaults).
static func write_default_if_missing(path: String) -> Error:
	if FileAccess.file_exists(path):
		return OK
	var file := FileAccess.open(path, FileAccess.WRITE)
	if file == null:
		return FileAccess.get_open_error()
	file.store_string(default_text())
	return OK


## The file written when none exists. Its values are the defaults the server uses
## without a file, so they parse to the same options. Optional settings are
## commented out.
static func default_text() -> String:
	return "\n".join([
		"; Settings for a dedicated server (--server). Written with these defaults the",
		"; first time the server starts without this file. Command-line flags override it.",
		"; Each key is a flag without the dashes, with _ for -: port = 2258 is --port=2258.",
		"; Lines starting with ';' are comments. '#' is not a comment here.",
		"",
		"[server]",
		"",
		"; Name of the hosted game, as players see it in the list.",
		"game = \"default\"",
		"",
		"; Password clients must give to join. Commented out: anyone may join.",
		"; password = \"\"",
		"",
		"; UDP port to host on, 1 to 65535.",
		"port = 2258",
		"",
		"; How far back, in milliseconds, shots are checked against what a player saw: 0 to 1000.",
		"max_rewind = 250",
		"",
		"; true: the world stands still while nobody is connected. false: it runs on by itself.",
		"pause_when_empty = true",
		"",
		"; Star systems with no player in them take one step every N ticks: 1 to 6.",
		"quiet_ticks = 4",
		"",
		"; Folder of world saves. Commented out: user://saves.",
		"; save_dir = \"user://saves\"",
		"",
		"; Save nothing: every world starts new and is gone at quit. Commented out: saves are kept.",
		"; no_save = true",
		"",
		"; Name of the world's save file, letters, digits, _ and -.",
		"world = \"default\"",
		"",
		"; Content ID of the scenario a new world starts from. Commented out: b5:sandbox.",
		"; scenario = \"b5:sandbox\"",
		"",
		"; Minutes between autosaves; 0 for never.",
		"autosave = 10",
		"",
		"; After a restart, characters whose players have not come back: dock or ai.",
		"absent_players = \"dock\"",
		"",
		"; Minutes they wait for their players first.",
		"absent_grace = 5",
		"",
		"; Real days of transfer history to keep; 0 keeps all of it.",
		"ledger_days = 0",
		"",
		"; Discord bot. Commented out: no bot. The token and webhook are secrets, so they live in",
		"; files, not here: keep those files readable by the server only.",
		"; File holding the bot token. Setting it turns the bot on.",
		"; discord_token_file = \"/etc/itf/discord_token\"",
		"",
		"; The Discord server (guild) the bot works in, by its numeric ID.",
		"; discord_guild = \"123456789012345678\"",
		"",
		"; Discord user IDs allowed to run admin commands, separated by commas.",
		"; discord_admins = \"111111111111111111,222222222222222222\"",
		"",
		"; File holding a channel webhook URL that game events are posted to. Optional.",
		"; discord_webhook_file = \"/etc/itf/discord_webhook\"",
		"",
		"; The address players connect to, a domain or IP with the port: shown by /b5info and",
		"; the start message. Not the password. Commented out: none shown.",
		"; public_address = \"game.example.org:2258\"",
		"",
	])
