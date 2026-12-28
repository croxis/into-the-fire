extends Node
## The game's log (autoload Log), from Liblast. Lines go to the standard output.
##
## There are three levels:
## - [b]Warnings and errors[/b] (ALWAYS_SHOWN) show whatever the settings.
## - [b]Ordinary lines[/b], from [method log], show too. Use it for what someone
##   reading a server's log wants to know, and for lines the smoke tests wait for.
## - [b]Detail[/b], from [method detail], is hidden unless its Category is in
##   [member shown_detail] (--log-detail). Use it for routine steps that every
##   crew member or ship goes through, which would bury the rest.
##
## Only detail has a category: a line that always shows needs no switch.

## What a line is, which picks its symbol.
enum MessageType {NONE, INFO, WARNING, QUESTION, ERROR, SUCCESS, PANIC, MAX}

## The kinds of detail, each switched on by its name in lower case
## (--log-detail=crew,ships).
enum Category {
	CREW,  ## Characters appearing, sitting down and taking up their work.
	SHIPS,  ## Steps of adding and launching a ship that a later line sums up.
	NETWORK,  ## Traffic reports while nobody is connected.
}

## Types that show even when logged as hidden detail.
const ALWAYS_SHOWN: Array[MessageType] = [MessageType.WARNING, MessageType.ERROR, MessageType.PANIC]

## The categories whose detail shows. entry.gd sets it from the launch options
## in its _ready, so detail logged before then (by an autoload, or the _ready
## of a node in entry.tscn) is always hidden.
var shown_detail: Array[Category] = []

## Multiplayer API override; GameState should set this
var _multiplayer : MultiplayerAPI

## Generate a unique color from a network peer id
func _get_color_from_pid(pid : int) -> Color:
	var color : Color
	var hue = roundf(fmod(float(pid) / 10000.0, 1) * 16) / 16.0;
	color = Color.from_ok_hsl(hue, 1, 0.85)
	return color

## Set multiplayer API override
func set_multiplayer(new_multiplayer: MultiplayerAPI):
	_multiplayer = new_multiplayer


func get_message_type_symbol(message_type : MessageType) -> String:
	match message_type:
		MessageType.NONE:
			return "·" #nbsp;
		MessageType.INFO:
			return "ℹ"
		MessageType.WARNING:
			return "❕"
		MessageType.QUESTION:
			return "❔"
		MessageType.ERROR:
			return "❌"
		MessageType.SUCCESS:
			return "✅"
		MessageType.PANIC:
			return "🔥"
		_:
			return " "

		# Other possibly useful symbols: ❎❌❌🕱✅☑🗹🛈ℹ❗❕◉◎⌁⚡


## Who logged a line ([param role]: "SERVER", a client's peer id, or "" offline)
## and, when [param tick] is 0 or more, "@tick" as netfox writes it. Each machine
## logs its own tick: a client's is kept close to the server's, not equal to it.
static func prefix(role: String, tick: int) -> String:
	if tick < 0:
		return role
	return "%s @%d" % [role, tick]


## The date, time and time zone of this machine, for the top of a log: its lines have only
## the time, and players' logs come from other zones. [param at] is a datetime dictionary,
## [param utc_minutes] how far it is ahead of UTC.
static func clock_line(at: Dictionary, utc_minutes: int) -> String:
	return "Clock: %s, UTC%s%02d:%02d" % [Time.get_datetime_string_from_datetime_dict(at, true),
			"-" if utc_minutes < 0 else "+", absi(utc_minutes) / 60, absi(utc_minutes) % 60]


## Logs routine detail: [method log], but only when [param category] is in
## [member shown_detail], or for a warning or an error.
func detail(category: Category, what: Variant, message_type := MessageType.INFO) -> void:
	if category in shown_detail or message_type in ALWAYS_SHOWN:
		self.log(what, message_type)


## Logs a line. [param what] is its text, or an array of parts to join.
func log(what : Variant, message_type := MessageType.NONE) -> void:
	var pid : int

	# No peer (the game quitting, its network gone) logs as offline.
	var api: MultiplayerAPI = _multiplayer if is_instance_valid(_multiplayer) else multiplayer
	if is_instance_valid(api) and api.has_multiplayer_peer():
		pid = api.get_unique_id()
	else:
		pid = -1

	var log_color : Color
	var log_prefix : String

	match pid:
		-1: # OFFLINE
			log_color = Color.WHITE_SMOKE
			log_prefix = ""
		1: # SERVER
			log_color = Color.MEDIUM_VIOLET_RED
			log_prefix = "SERVER"
		_: # CLIENT
			log_color = _get_color_from_pid(pid)
			log_prefix = str(pid).left(6)

	# The tick lines this log up with the other machine's and with netfox's own
	# [@tick] lines. Before a game is hosted or joined (and in tests, which run
	# ticks by hand) NetworkTime isn't active and the tick means nothing.
	# _is_active() is netfox's own check; it has no public one. The clock time matches it
	# to screen recordings and players' notes (#101).
	var tick := NetworkTime.tick if NetworkTime._is_active() else -1

	# Convert the log message to a string, trying to do a clean job
	var args : Array = []
	args.append(log_color.to_html(false)) # color
	args.append(get_message_type_symbol(message_type))
	args.append(Time.get_time_string_from_system())
	args.append(prefix(log_prefix, tick))
	var msg : String = ''
	if what is Array:
		for i in what:
			msg += str(str(i).strip_edges()) + ' '
	else:
		msg = str(what)
	msg.strip_edges()

	args.append(msg)

	_write("[color=%s]%c %s [b]%s[/b] [i]%s" % args)


## Where finished lines go. Tests override it to read them.
func _write(line: String) -> void:
	print_rich(line)
