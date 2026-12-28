class_name PlayerRecords
extends RefCounted
## Server: the players a world knows, by name: their player ID (kept for good,
## so a returning player is the same player) and a salted password hash.
## World data (part of WorldState), so saves keep it. The Player nodes under
## Galaxy/Players are only this session's view of who is online, replicated
## to clients without any password.
##
## The hash is a salted SHA-256, enough to keep plain passwords out of saves
## and logs; a slow key-derivation function is still to do before servers
## hold real players' passwords.

## log_in's answer for a known name with the wrong password.
const REFUSED := 0

var _records := {}  # name -> {"player_id": int, "salt": String, "hash": String}
var _next_id := 1  # 0 is reserved for NPCs.


func size() -> int:
	return _records.size()


## [param player_name]'s player ID, registering them first if the name is new;
## REFUSED when the name is known and [param password] is wrong.
func log_in(player_name: String, password: String) -> int:
	if _records.has(player_name):
		var r: Dictionary = _records[player_name]
		return r.player_id if _hash(r.salt, password) == r.hash else REFUSED
	var salt := Crypto.new().generate_random_bytes(16).hex_encode()
	_records[player_name] = {"player_id": _next_id, "salt": salt, "hash": _hash(salt, password)}
	_next_id += 1
	return _records[player_name].player_id


## [param player_name]'s record (a copy), or an empty dictionary.
func record(player_name: String) -> Dictionary:
	return _records.get(player_name, {}).duplicate()


## The names [param player_name] may mean: itself if known, else every name that differs
## only in case, sorted.
func names_like(player_name: String) -> PackedStringArray:
	if _records.has(player_name):
		return [player_name]
	var names := PackedStringArray()
	for known: String in _records:
		if known.to_lower() == player_name.to_lower():
			names.append(known)
	names.sort()
	return names


## Player [param player_id]'s login as [method to_data] lists it, or an empty
## dictionary. Holds a hash: never log it.
func login_of(player_id: int) -> Dictionary:
	for player_name: String in _records:
		if _records[player_name].player_id == player_id:
			return _login(player_name)
	return {}


## Every record as plain data, for a save: {"next_id", "players": [{name,
## player_id, salt, hash}]} in player ID order. Holds hashes, never passwords;
## never log it.
func to_data() -> Dictionary:
	var list: Array[Dictionary] = []
	for player_name: String in _records:
		list.append(_login(player_name))
	list.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return a.player_id < b.player_id)
	return {"next_id": _next_id, "players": list}


## Records from [method to_data] output. A player ID already taken is never
## handed out again, whatever next_id says.
static func from_data(data: Dictionary) -> PlayerRecords:
	var records := PlayerRecords.new()
	var highest := 0
	for r: Dictionary in data.get("players", []):
		records._records[String(r.name)] = {"player_id": int(r.player_id), "salt": String(r.salt),
				"hash": String(r.hash)}
		highest = maxi(highest, int(r.player_id))
	records._next_id = maxi(int(data.get("next_id", 1)), highest + 1)
	return records


func _login(player_name: String) -> Dictionary:
	var r: Dictionary = _records[player_name]
	return {"name": player_name, "player_id": r.player_id, "salt": r.salt, "hash": r.hash}


static func _hash(salt: String, password: String) -> String:
	return (salt + password).sha256_text()
