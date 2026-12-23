extends GutTest
## Every resource a content manifest names by uid:// carries that UID in its own
## file (an imported one, in its .import file). Without it the UID resolves only
## while .godot/uid_cache.bin remembers it: the content is gone after an --import
## or in a fresh clone. Saving a scene from a script outside the editor drops it;
## ResourceSaver.set_uid puts it back.
##
## The files are read by hand: outside the editor ResourceLoader.get_resource_uid
## answers from that same cache.

const MANIFEST := "res://content/babylon5.cfg"
## The binary format's flag for "this file has UIDs" (FORMAT_FLAG_UIDS).
const BINARY_FLAG_UIDS := 2


func test_every_manifest_uid_is_in_its_file() -> void:
	var registry := ContentRegistry.new()
	assert_gt(registry.load_manifest(MANIFEST), 0)
	for id in registry.ids():
		var uid := registry.path_of(id)
		var uid_id := ResourceUID.text_to_id(uid)
		if not ResourceUID.has_id(uid_id):
			fail_test("%s: no file is known for %s" % [id, uid])
			continue
		var path := ResourceUID.get_id_path(uid_id)
		assert_eq(_uid_in_file(path), uid, "%s: the UID inside %s" % [id, path])


## The uid:// written in the file at [param path], or "" if it has none.
func _uid_in_file(path: String) -> String:
	if FileAccess.file_exists(path + ".import"):
		var import := ConfigFile.new()
		import.load(path + ".import")
		return import.get_value("remap", "uid", "")
	if path.get_extension() == "gd":  # A script's is in a file beside it (a content migration).
		return FileAccess.get_file_as_string(path + ".uid").strip_edges()
	var file := FileAccess.open(path, FileAccess.READ)
	if file == null:
		return ""
	var magic := file.get_buffer(4).get_string_from_ascii()
	if magic == "RSRC":
		return _uid_in_binary_header(file.get_buffer(4096))
	if magic == "RSCC":
		return _uid_in_binary_header(_first_block(file))
	file.seek(0)
	var found := RegEx.create_from_string('^\\[gd_(?:scene|resource)[^\\n]* uid="([^"]+)"').search(file.get_line())
	return found.get_string(1) if found else ""


## The first decompressed block of a compressed file (Godot's FileAccessCompressed),
## read from just after its magic: mode, block size, total size, each block's
## compressed size, then the blocks.
func _first_block(file: FileAccess) -> PackedByteArray:
	var mode := file.get_32()
	var block_size := file.get_32()
	var total := file.get_32()
	var first_size := file.get_32()
	var block_count := total / block_size + 1
	file.seek(16 + 4 * block_count)
	return file.get_buffer(first_size).decompress(mini(block_size, total), mode)


## The UID in a binary resource's header (ResourceFormatSaverBinary), from just
## after its magic: endianness, real64, version (3), type name, metadata offset,
## flags, UID.
func _uid_in_binary_header(header: PackedByteArray) -> String:
	var type_length := header.decode_u32(20)
	var flags_at := 24 + type_length + 8
	if not header.decode_u32(flags_at) & BINARY_FLAG_UIDS:
		return ""
	var uid := header.decode_s64(flags_at + 4)
	return ResourceUID.id_to_text(uid) if uid != ResourceUID.INVALID_ID else ""
