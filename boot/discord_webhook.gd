class_name DiscordWebhook
extends Node
## Posts the server's events to one Discord channel through a webhook: no bot and
## no channel ID needed. Messages queue and go out one at a time; a rate limit (429)
## waits as long as Discord asks, then goes on. Mentions are off in every message:
## player names come from clients, so a name must not ping @everyone.
##
## The URL is a secret, read from a file (discord_webhook_file). It is never logged.

const URL_PREFIX := "https://discord.com/api/webhooks/"
## Messages kept while Discord is slow. Beyond this, the newest are dropped and logged.
const MAX_QUEUE := 50

var _url := ""
var _queue: Array[String] = []
var _http: HTTPRequest
var _waiting := false  # A request is in flight, or a rate limit is being waited out.


## The webhook URL in [param path], without surrounding whitespace; "" when the file
## is missing or does not hold a Discord webhook URL.
static func read_url(path: String) -> String:
	if path.is_empty() or not FileAccess.file_exists(path):
		return ""
	var url := FileAccess.get_file_as_string(path).strip_edges()
	return url if url.begins_with(URL_PREFIX) else ""


## Sets the URL to post to. Call once, before [method post].
func start(url: String) -> void:
	_url = url
	# The world pauses when nobody is connected, and the leave and pause messages are posted
	# then. A node that follows the tree's pause would never send them.
	process_mode = Node.PROCESS_MODE_ALWAYS
	_http = HTTPRequest.new()
	add_child(_http)
	_http.request_completed.connect(_on_request_completed)


## Queues [param text] to be posted to the channel.
func post(text: String) -> void:
	if _url.is_empty():
		return
	if _queue.size() >= MAX_QUEUE:
		Log.log(["Discord webhook: queue full, message dropped"], Log.MessageType.WARNING)
		return
	_queue.append(text)
	_send_next()


func _send_next() -> void:
	if _waiting or _queue.is_empty():
		return
	_waiting = true
	var body := JSON.stringify({"content": _queue[0], "allowed_mentions": {"parse": []}})
	if _http.request(_url, ["Content-Type: application/json"], HTTPClient.METHOD_POST, body) != OK:
		Log.log(["Discord webhook: request could not be sent"], Log.MessageType.WARNING)
		_finish_head()


func _on_request_completed(result: int, code: int, _headers: PackedStringArray,
		body: PackedByteArray) -> void:
	if code == 429:  # Rate limited: keep the message, wait as long as Discord says.
		var wait := 1.0
		var reply: Variant = JSON.parse_string(body.get_string_from_utf8())
		if reply is Dictionary:
			wait = float(reply.get("retry_after", wait))
		get_tree().create_timer(wait, true).timeout.connect(_resume_after_limit)  # Also while paused.
		return
	if result != HTTPRequest.RESULT_SUCCESS or code < 200 or code >= 300:
		Log.log(["Discord webhook: message not posted (HTTP ", code, ")"], Log.MessageType.WARNING)
	_finish_head()


func _resume_after_limit() -> void:
	_waiting = false
	_send_next()


func _finish_head() -> void:
	if not _queue.is_empty():
		_queue.remove_at(0)
	_waiting = false
	_send_next()
