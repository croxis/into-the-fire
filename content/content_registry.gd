class_name ContentRegistry
extends RefCounted
## Maps content IDs such as [code]b5:aurora_starfury[/code] to the resources that
## implement them.
##
## Game code asks for content by ID instead of by [code]res://[/code] path, so a
## mod can add or replace content without the code knowing where its files live.
## An ID is [code]namespace:name[/code], lowercase, using letters, digits and
## underscores. The namespace is the mod that owns it.
##
## Content is listed in manifests (ConfigFile, see [method load_manifest]).
## Registering an ID that already exists replaces it: later mods override earlier ones.

const _ID_PATTERN := "^[a-z0-9_]+:[a-z0-9_]+$"

## The manifests loaded, in order (signature).
var _manifests: Array[Dictionary] = []
## id (StringName) -> {"kind": StringName, "path": String, "source": String}
var _entries := {}
var _id_regex := RegEx.create_from_string(_ID_PATTERN)
## id -> {node:property -> value}: what scene_property read (content data, not game state).
var _scene_properties := {}


static func is_valid_id(id: StringName) -> bool:
	return RegEx.create_from_string(_ID_PATTERN).search(id) != null


## Adds or replaces [param id]. Returns false (and registers nothing) for a
## malformed ID or an empty path.
func register(id: StringName, kind: StringName, path: String, source := "") -> bool:
	if _id_regex.search(id) == null:
		push_error("Content: malformed id '%s' (expected namespace:name)" % id)
		return false
	if path.is_empty():
		push_error("Content: '%s' has no path" % id)
		return false
	if _entries.has(id):
		Log.log(["Content: ", id, " overridden by ", source if source else path], Log.MessageType.INFO)
	_entries[id] = {"kind": kind, "path": path, "source": source}
	return true


## Loads a manifest file:
## [codeblock]
## [meta]
## namespace="b5"
##
## [ship]
## aurora_starfury="uid://..."
## [/codeblock]
## Every section except [code]meta[/code] is a kind; each key is a name in the
## manifest's namespace. Returns the number of entries registered.
func load_manifest(manifest_path: String) -> int:
	var config := ConfigFile.new()
	var err := config.load(manifest_path)
	if err != OK:
		push_error("Content: cannot read manifest %s (error %d)" % [manifest_path, err])
		return 0
	var namespace_name: String = config.get_value("meta", "namespace", "")
	if namespace_name.is_empty():
		push_error("Content: manifest %s has no [meta] namespace" % manifest_path)
		return 0
	var count := 0
	for kind in config.get_sections():
		if kind == "meta":
			continue
		for content_name in config.get_section_keys(kind):
			var id := StringName(namespace_name + ":" + content_name)
			if register(id, StringName(kind), str(config.get_value(kind, content_name)), manifest_path):
				count += 1
	_manifests.append({"namespace": namespace_name, "hash": FileAccess.get_md5(manifest_path)})
	return count


## The manifests loaded, in order, as plain data a server and a client compare
## at login (network.gd): [{"namespace", "hash" (the manifest file's MD5)}].
## Other mods, other versions of them or another load order (later mods
## override earlier ones) all give a different signature.
func signature() -> Array:
	return _manifests.duplicate(true)


## Why [param theirs] (another machine's signature, from the network, so
## anything at all) doesn't match [param ours], or "" when it does. Named by
## namespace, for the player to read.
static func compare_signatures(ours: Array, theirs: Variant) -> String:
	if not theirs is Array:
		return "no content list"
	for entry in theirs:
		if not entry is Dictionary or not (entry as Dictionary).get("namespace") is String \
				or not (entry as Dictionary).get("hash") is String:
			return "a malformed content list"
	var our_names: Array = ours.map(func(e: Dictionary) -> String: return e["namespace"])
	var their_names: Array = (theirs as Array).map(func(e: Dictionary) -> String: return e["namespace"])
	var problems: PackedStringArray = []
	for n in our_names:
		if not n in their_names:
			problems.append("%s is missing" % n)
	for n in their_names:
		if not n in our_names:
			problems.append("%s is extra" % n)
	for e: Dictionary in ours:
		for t: Dictionary in theirs:
			if t["namespace"] == e["namespace"] and t["hash"] != e["hash"]:
				problems.append("%s is a different version" % e["namespace"])
	if problems.is_empty() and our_names != their_names:
		problems.append("mods load in a different order")
	return "Content differs: " + ", ".join(problems) if problems else ""


func has(id: StringName) -> bool:
	return _entries.has(id)


## The resource path for [param id], or "" if unknown.
func path_of(id: StringName) -> String:
	if not _entries.has(id):
		push_error("Content: unknown id '%s'" % id)
		return ""
	return _entries[id]["path"]


## The ID whose resource is at [param path] (a res:// or uid:// path, such as
## a node's scene_file_path), only of [param kind] if given; &"" if none. What
## a node writes in its record (saves name content by ID, never by path). Two
## IDs naming one scene give the first: give each its own scene.
func id_of(path: String, kind: StringName = &"") -> StringName:
	var wanted := _res_path(path)
	if wanted.is_empty():
		return &""
	for id: StringName in _entries:
		if (kind == &"" or _entries[id]["kind"] == kind) and _res_path(_entries[id]["path"]) == wanted:
			return id
	return &""


## [param path] as a res:// path; empty for a uid:// this project doesn't know.
static func _res_path(path: String) -> String:
	if not path.begins_with("uid://"):
		return path
	var uid := ResourceUID.text_to_id(path)
	return ResourceUID.get_id_path(uid) if ResourceUID.has_id(uid) else ""


func get_kind(id: StringName) -> StringName:
	return _entries[id]["kind"] if _entries.has(id) else &""


## All registered IDs, optionally only those of one [param kind], sorted.
func ids(kind: StringName = &"") -> Array[StringName]:
	var result: Array[StringName] = []
	for id in _entries:
		if kind == &"" or _entries[id]["kind"] == kind:
			result.append(id)
	# StringName.sort() orders by internal pointer, so compare as Strings.
	result.sort_custom(func(a: StringName, b: StringName) -> bool: return String(a) < String(b))
	return result


## The IDs of [param kind] in the order they were first registered: mod load
## order, then manifest order (an override keeps its place). For content whose
## order matters, such as content migrations.
func ids_in_order(kind: StringName) -> Array[StringName]:
	var result: Array[StringName] = []
	for id in _entries:  # A Dictionary keeps insertion order.
		if _entries[id]["kind"] == kind:
			result.append(id)
	return result


## Loads the scene for [param id], or null if it is unknown or not a scene.
func load_scene(id: StringName) -> PackedScene:
	var path := path_of(id)
	if path.is_empty():
		return null
	var scene: PackedScene
	# Loading in the background already (Content preloads ships): wait for that
	# load the documented way. A plain load() of a file in flight on a worker
	# thread can deadlock the main thread.
	var real_path := ResourceUID.ensure_path(path)
	if ResourceLoader.load_threaded_get_status(real_path) == ResourceLoader.THREAD_LOAD_IN_PROGRESS:
		scene = ResourceLoader.load_threaded_get(real_path) as PackedScene
	else:
		scene = load(path) as PackedScene
	if scene == null:
		push_error("Content: '%s' (%s) is not a scene" % [id, path])
	return scene


## The good [param id] (kind "good"), or null with an error if it is unknown
## or not a good.
func good(id: StringName) -> Good:
	return _load_of_kind(id, &"good", Good) as Good


## The recipe [param id] (kind "recipe"), or null with an error.
func recipe(id: StringName) -> Recipe:
	return _load_of_kind(id, &"recipe", Recipe) as Recipe


func _load_of_kind(id: StringName, kind: StringName, type: Script) -> Resource:
	if not _entries.has(id):
		push_error("Content: unknown id '%s'" % id)
		return null
	if _entries[id]["kind"] != kind:
		push_error("Content: '%s' is a %s, not a %s" % [id, _entries[id]["kind"], kind])
		return null
	var resource := load(_entries[id]["path"])
	if resource == null or not is_instance_of(resource, type):
		push_error("Content: '%s' (%s) is not a %s resource" % [id, _entries[id]["path"], kind])
		return null
	return resource


## The value its scene gives the root node's [param property] (an exported
## variable such as max_health), without building the scene: from the scene
## or those it inherits; [param default] when none sets it (the script's own
## default) or [param id] is no scene. Read once per ID and property. Another
## node's, by its path from the root: [param node] (^"CargoHold"), one that these
## scenes list themselves (not one inside a scene instanced below the root).
func scene_property(id: StringName, property: StringName, default: Variant, node := ^".") -> Variant:
	var known: Dictionary = _scene_properties.get_or_add(id, {})
	var key := "%s:%s" % [node, property]
	if not known.has(key):
		var scene := load_scene(id) if has(id) else null
		known[key] = _node_property(scene, node, property, default) if scene else default
	return known[key]


## [param node]'s [param property] in [param scene]: the outermost scene that sets
## it wins, as when it is built. A node that is itself an instance of a scene
## (the CargoHold) can have its value from that one.
static func _node_property(scene: PackedScene, node: NodePath, property: StringName, default: Variant) -> Variant:
	while scene:
		var state := scene.get_state()
		for i in state.get_node_count():
			if NodePath(String(state.get_node_path(i)).trim_prefix("./")) != node:
				continue
			for p in state.get_node_property_count(i):
				if state.get_node_property_name(i, p) == property:
					return state.get_node_property_value(i, p)
			if i > 0 and state.get_node_instance(i):  # Added here: no scene further in has it.
				return _node_property(state.get_node_instance(i), ^".", property, default)
			break
		scene = state.get_node_instance(0)  # The scene this one inherits, if any.
	return default


## Instantiates the scene for [param id], or null.
func instantiate(id: StringName) -> Node:
	var scene := load_scene(id)
	return scene.instantiate() if scene else null
