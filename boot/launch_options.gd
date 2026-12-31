class_name LaunchOptions
extends RefCounted
## How this process was asked to run, parsed from the command line.
##
## Kept free of nodes and engine state so it can be unit tested: entry.gd passes
## in the arguments and what it knows about the display server.

enum Mode {
	CLIENT,  ## Title screen and main menu. Single player and host-and-play start here.
	DEDICATED,  ## Headless server, no local player.
	TEST_SERVER,  ## Hosts "Test Server" and plays (developer shortcut).
	TEST_PLAYER,  ## Joins the local test server after a delay (developer shortcut).
}

const DEFAULT_PORT := 2258
const DEFAULT_HOST := "127.0.0.1"

var mode: Mode = Mode.CLIENT
## --config=PATH: the server.cfg a dedicated server reads (ServerConfig). Empty:
## the default place; entry.gd fills it in.
var config_path := ""
var game_name := "default"
var password := ""
var port := DEFAULT_PORT
## --max-rewind=MS (server): how far back, in milliseconds, a player's shots are
## checked against where they saw their target (favour the shooter). 0 to 1000.
var max_rewind_ms := 250
## --pause-when-empty=on|off (dedicated server): the world stands still while
## no player is connected (EmptyPause). On by default, off for test runs.
var pause_when_empty := true
## --quiet-ticks=N (hosting): star systems without a player take one step every N ticks
## (ZoneStepper); 1: every system runs every tick.
var quiet_ticks := ZoneStepper.QUIET_TICKS
const MAX_QUIET_TICKS := 6
## --merit-rate=X (hosting): multiplies all merit players earn (Merit.rate); 0: none.
var merit_rate := 1.0
const MAX_MERIT_RATE := 100.0
## --host=ADDRESS: the server a test player joins (IP or hostname). Defaults to
## this machine; set it when the test player runs on another device, e.g. a
## Steam Deck joining a --testserver on the dev machine.
var host := DEFAULT_HOST
var xr := false
## Where a dedicated server and the menu keep worlds' saves when not given --save-dir.
const DEFAULT_SAVE_DIR := "user://saves"
## --save-dir=DIR: the folder of world saves, one database per world
## (WorldSave). A dedicated server and the main menu (worlds_dir) use
## DEFAULT_SAVE_DIR without it; the test modes save only when given it.
## Empty: no saves, except the menu's.
var save_dir := ""
## --no-save: nothing is saved or continued, whatever else is given, for
## playtests that aren't about saves: every world starts new and is gone at the
## end. The menu can't continue saved worlds then.
var no_save := false
## --world=NAME: the world's save, NAME.sqlite in save_dir; letters, digits,
## _ and - only. Players see --game, not this. A world hosted from the menu is
## named after its game (WorldList.name_for).
var world := "default"
## --dump-save=WORLD|PATH: print that save as text (SaveDump) and quit; a
## world name is looked up in save_dir (or DEFAULT_SAVE_DIR), anything with a
## "/" or ending ".sqlite" is a path. Empty: no dump.
var dump_save := ""
## --autosave=MINUTES: how often the world is saved while it runs; 0 for never
## (it is still saved on a clean shutdown).
var autosave_minutes := 10.0
## --absent-players=dock|ai: after a restart, what happens to a player character
## whose player hasn't logged back in after the grace (AbsentPlayers, #41).
var absent_players := AbsentPlayers.Mode.DOCK
## --absent-grace=MINUTES: how long, in game time, they wait first.
var absent_grace_minutes := 5.0
## --ledger-days=N: how many real days of money transfers (and faction audit)
## a save keeps; older ones become one summary per account (WorldSaver.ledger_days).
## 0: all of them, for good.
var ledger_days := 0
## The most --ledger-days takes (100 years): far below where the cutoff's seconds wrap.
const MAX_LEDGER_DAYS := 36_500
## Discord bot (dedicated server): the token and webhook live in files, so no
## secret is on the command line or in the process list. See documentation/command_line.md.
var discord_token_file := ""
## --discord-guild=ID: the Discord server (guild) the bot works in, by numeric ID.
var discord_guild := ""
## --discord-admins=ID,ID: Discord user IDs allowed to run admin commands.
var discord_admins := PackedStringArray()
## --discord-webhook-file=PATH: a file holding a webhook URL that events are posted to.
var discord_webhook_file := ""
## --public-address=ADDRESS: the address players connect to (a domain or IP, with the port),
## shown by /status and the start message. Never the password.
var public_address := ""
## The test server's scenario when none is given (owner, 2026-12-12: Testbox
## is the default for gameplay testing).
const TEST_SCENARIO := &"b5:testbox"

## --scenario=ID: the scenario a hosted world starts from (content ID, e.g.
## b5:pvp); empty for Galaxy's default (b5:sandbox). The test server's
## default is TEST_SCENARIO.
var scenario: StringName = &""
## --faction=NAME: a test player (or the test server's host) spawns in this faction as soon as it joins,
## instead of waiting in the join menu (for automated two-process tests).
var faction := ""
## --wing=NAME: with --faction, the wing of the spawn ship's air group to join,
## where the scenario lets players pick (PvE); the server checks it. Empty: the
## server puts them in the smallest.
var wing := ""
## --spawn-at=NAME: with --faction, the spawn point (a ship with launch bays,
## e.g. "EASS Hyperion") to spawn at, in any star system (the first system
## offering it); empty means the first one offered.
var spawn_at := ""
## --name=NAME: the name a test player logs in as (two at once need two names:
## the server refuses a second login by one name).
var player_name := "Test Player"
## --launch: once aboard, a test player presses Launch by itself (for automated
## two-process tests of a remote pilot flying).
var launch := false
## --fire: once flying, a test player holds the trigger (automated weapons tests).
var fire := false
## --fly: once flying, a test player thrusts and turns in a fixed pattern
## (automated prediction tests: corrections while steering).
var fly := false
## --gun: once aboard, a test player takes the first turret console
## (Consoles/Turret1) and traverses it, reversing every 2 s; with --fire it
## also holds the trigger (lag runs of turret prediction).
var gun := false
## --trade: with --launch, before launching, a test player buys one unit into
## the last stored ship the ready room lists, from the market of the station
## it is aboard (hangars #49: Market.request_trade with that ship's ID), and
## logs the server's answer.
var trade := false
## --dock: after --launch, a test player asks the carrier it left to dock
## (deck control slice 3) and logs what it is told.
var dock := false
## --jump: after --launch, a test player asks the nearest jump gate to open and
## flies into its vortex by itself (JumpRunPilot; lag runs of a jump).
var jump := false
## --fly-out: after --launch, a test player thrusts straight ahead and never
## turns (lag runs that cross the edge of Babylon 5's 300 km frame).
var fly_out := false
## --frame-log: print other ships' and shots' offsets from Babylon 5, as the
## server has them and as a client draws them (FrameProbe; frame_run.sh).
var frame_log := false
## --log-detail[=CATEGORY,...]: log routine detail too, of these categories
## (Log.Category names in lower case) or, with none named, all of them.
var log_detail: Array[Log.Category] = []
## The display server is "headless": no window, nothing on screen.
var headless := false
## True when a developer's test flags are set (--testserver, --testplayer or
## any automation flag below): no music, so test runs stay quiet.
var testing := false
## Flags that only the automated tests use; any of them makes [member testing] true.
const TEST_FLAGS := ["testserver", "testplayer", "faction", "wing", "spawn-at", "launch", "fire", "fly", "gun", "dock", "jump", "fly-out", "frame-log", "trade"]
## Arguments that were not recognised, kept for logging.
var unknown: PackedStringArray = []


## Parses [param args] (as from [method OS.get_cmdline_args]).
## [param headless] is true when the display server is "headless".
## [param dedicated_feature] is true for exports with the dedicated_server feature.
static func parse(args: PackedStringArray, headless := false, dedicated_feature := false) -> LaunchOptions:
	var options := LaunchOptions.new()
	options.headless = headless
	var flags := {}
	for argument in args:
		if not argument.begins_with("--"):
			options.unknown.append(argument)
			continue
		var key := argument.substr(2)
		var value := ""
		var equals := key.find("=")
		if equals > -1:
			value = key.substr(equals + 1)
			key = key.substr(0, equals)
		flags[key] = value

	options.config_path = flags.get("config", "")
	if flags.has("server") or dedicated_feature:
		options.mode = Mode.DEDICATED
	elif flags.has("testserver"):
		options.mode = Mode.TEST_SERVER
	elif flags.has("testplayer"):
		options.mode = Mode.TEST_PLAYER
	elif headless:
		# There is no screen to show a menu on, so the only useful thing to be is a server.
		options.mode = Mode.DEDICATED

	if flags.has("game") and flags["game"] != "":
		options.game_name = flags["game"]
	if flags.has("password"):
		options.password = flags["password"]
	if flags.has("port"):
		var p: String = flags["port"]
		if p.is_valid_int() and int(p) > 0 and int(p) < 65536:
			options.port = int(p)
		else:
			options.unknown.append("--port=" + p)
	if flags.has("max-rewind"):
		var m: String = flags["max-rewind"]
		if m.is_valid_int() and int(m) >= 0 and int(m) <= 1000:
			options.max_rewind_ms = int(m)
		else:
			options.unknown.append("--max-rewind=" + m)
	if flags.get("host", "") != "":
		options.host = flags["host"]
	options.xr = flags.has("xr_mode")
	options.faction = flags.get("faction", "")
	options.scenario = StringName(flags.get("scenario", ""))
	if options.scenario.is_empty() and options.mode == Mode.TEST_SERVER:
		options.scenario = TEST_SCENARIO
	options.discord_token_file = flags.get("discord-token-file", "")
	options.discord_webhook_file = flags.get("discord-webhook-file", "")
	options.public_address = str(flags.get("public-address", "")).strip_edges()
	if flags.has("discord-guild"):
		var guild: String = flags["discord-guild"]
		if _is_snowflake(guild):
			options.discord_guild = guild
		else:
			options.unknown.append("--discord-guild=" + guild)
	if flags.has("discord-admins"):
		var admins: PackedStringArray = flags["discord-admins"].split(",", false)
		var valid := true
		for admin in admins:
			valid = valid and _is_snowflake(admin)
		if valid and not admins.is_empty():
			options.discord_admins = admins
		else:
			options.unknown.append("--discord-admins=" + flags["discord-admins"])
	options.spawn_at = flags.get("spawn-at", "")
	options.wing = flags.get("wing", "")
	if flags.get("name", "") != "":
		options.player_name = flags["name"]
	options.launch = flags.has("launch")
	options.fire = flags.has("fire")
	options.fly = flags.has("fly")
	options.gun = flags.has("gun")
	options.dock = flags.has("dock")
	options.trade = flags.has("trade")
	options.jump = flags.has("jump")
	options.fly_out = flags.has("fly-out")
	options.frame_log = flags.has("frame-log")
	if flags.has("log-detail"):
		var names: PackedStringArray = flags["log-detail"].split(",", false)
		if names.is_empty():
			options.log_detail.assign(Log.Category.values())
		for category in names:
			if Log.Category.has(category.to_upper()):
				options.log_detail.append(Log.Category[category.to_upper()])
			else:
				options.unknown.append("--log-detail=" + category)
	for test_flag in TEST_FLAGS:
		if flags.has(test_flag):
			options.testing = true
	if flags.get("save-dir", "") != "":
		options.save_dir = flags["save-dir"]
	elif options.mode == Mode.DEDICATED:
		options.save_dir = DEFAULT_SAVE_DIR
	options.no_save = flags.has("no-save")
	if flags.has("world"):
		var w: String = flags["world"]
		if WorldList.valid_name(w):
			options.world = w
		else:
			options.unknown.append("--world=" + w)
	if flags.get("dump-save", "") != "":
		options.dump_save = flags["dump-save"]
	if flags.has("autosave"):
		var a: String = flags["autosave"]
		if a.is_valid_float() and float(a) >= 0.0:
			options.autosave_minutes = float(a)
		else:
			options.unknown.append("--autosave=" + a)
	if flags.has("absent-players"):
		match flags["absent-players"]:
			"dock":
				options.absent_players = AbsentPlayers.Mode.DOCK
			"ai":
				options.absent_players = AbsentPlayers.Mode.AI
			var bad:
				options.unknown.append("--absent-players=" + bad)
	if flags.has("absent-grace"):
		var g: String = flags["absent-grace"]
		if g.is_valid_float() and float(g) >= 0.0:
			options.absent_grace_minutes = float(g)
		else:
			options.unknown.append("--absent-grace=" + g)
	if flags.has("ledger-days"):
		var d: String = flags["ledger-days"]
		if d.is_valid_int() and int(d) >= 0 and int(d) <= MAX_LEDGER_DAYS:
			options.ledger_days = int(d)
		else:
			options.unknown.append("--ledger-days=" + d)
	options.pause_when_empty = not options.testing
	if flags.has("pause-when-empty"):
		match flags["pause-when-empty"]:
			"on", "":
				options.pause_when_empty = true
			"off":
				options.pause_when_empty = false
			var bad:
				options.unknown.append("--pause-when-empty=" + bad)

	if flags.has("quiet-ticks"):
		var q: String = flags["quiet-ticks"]
		if q.is_valid_int() and int(q) >= 1 and int(q) <= MAX_QUIET_TICKS:
			options.quiet_ticks = int(q)
		else:
			options.unknown.append("--quiet-ticks=" + q)

	if flags.has("merit-rate"):
		var r: String = flags["merit-rate"]
		if r.is_valid_float() and float(r) >= 0.0 and float(r) <= MAX_MERIT_RATE:
			options.merit_rate = float(r)
		else:
			options.unknown.append("--merit-rate=" + r)

	for key in flags:
		if key not in ["server", "testserver", "testplayer", "game", "password", "port", "host", "xr_mode", "faction", "wing", "scenario", "spawn-at", "launch", "fire", "fly", "gun", "dock", "jump", "fly-out", "frame-log", "trade", "max-rewind", "name", "pause-when-empty", "quiet-ticks", "merit-rate", "save-dir", "no-save", "world", "autosave", "dump-save", "absent-players", "absent-grace", "ledger-days", "log-detail", "config", "discord-token-file", "discord-guild", "discord-admins", "discord-webhook-file", "public-address"]:
			options.unknown.append("--" + key)
	return options


## The world's save file (save_dir/world.sqlite), or "" when it isn't saved.
func save_path() -> String:
	return save_dir.path_join(world + ".sqlite") if save_dir and not no_save else ""


## The folder of world saves: the menu's list, and where a bare --dump-save name is.
func worlds_dir() -> String:
	return save_dir if save_dir else DEFAULT_SAVE_DIR


## The save file --dump-save names, or "" when none.
func dump_path() -> String:
	if dump_save.is_empty():
		return ""
	if "/" in dump_save or dump_save.ends_with(".sqlite"):
		return dump_save
	return worlds_dir().path_join(dump_save + ".sqlite")


## True when a Discord bot should run: a dedicated server with a token file set.
func wants_discord_bot() -> bool:
	return mode == Mode.DEDICATED and not discord_token_file.is_empty()


## A Discord ID (snowflake): digits only, and not empty.
static func _is_snowflake(text: String) -> bool:
	return not text.is_empty() and text.length() <= 25 and text.lstrip("0123456789").is_empty()


## Arguments for restarting the game with XR on or off (the in-game VR setting).
## OpenXR can only start with the engine, so switching means a restart.
## [param current] is [method OS.get_cmdline_args]: the engine has already
## removed its own flags from it (--xr-mode, --path), so they are added back.
## [param project_path] is needed when running from source, not when exported.
static func restart_args(current: PackedStringArray, xr_on: bool, project_path: String,
		exported: bool) -> PackedStringArray:
	var args := PackedStringArray()
	if not exported:
		args.append_array(["--path", project_path])
	for argument in current:
		# The old game flag would restart into the "start with --xr-mode on" hint.
		if argument != "--xr_mode":
			args.append(argument)
	if xr_on:
		args.append_array(["--xr-mode", "on"])
	return args


## True when this process shows menus and a game view.
func has_ui() -> bool:
	return mode != Mode.DEDICATED


## True when the soundtrack should play: a screen is shown and no test flag is set.
func wants_music() -> bool:
	return has_ui() and not testing


## True when Discord rich presence should run: someone is playing on a screen.
## Not on servers or headless runs (tests, the smoke test, test players), nor
## when the Discord GDExtension failed to load ([param extension_loaded]), e.g.
## because a system library it links against is missing.
func wants_discord(extension_loaded := ClassDB.class_exists(&"DiscordClient")) -> bool:
	return extension_loaded and has_ui() and not headless


## The game window's title once this process hosts or joins: [param app] with
## the [param role] ("Host" or "Client") and the local player's name, so a host
## and clients side by side (tests, screenshots) can be told apart.
static func window_title(app: String, role: String, player_name: String) -> String:
	if player_name.is_empty():
		return "%s [%s]" % [app, role]
	return "%s [%s: %s]" % [app, role, player_name]


func _to_string() -> String:
	return "LaunchOptions(mode=%s game=%s port=%d xr=%s)" % [
		Mode.keys()[mode], game_name, port, xr]
