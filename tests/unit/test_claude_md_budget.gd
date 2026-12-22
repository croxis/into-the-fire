extends GutTest
## Keeps the CLAUDE.md files small. The top-level one loads into every Claude
## session and a folder's loads whenever Claude works there, so each byte is
## paid for again in every session. When one grows past its budget, move
## feature detail into the CLAUDE.md of the folder its code lives in (or trim)
## rather than raising the budget.

const TOP_LEVEL_BUDGET := 10 * 1024
const FOLDER_BUDGET := 10 * 1024  # Owner, 2026-12-08: raised from 8 KB.
## Not ours, or not code we work in.
const SKIPPED_FOLDERS := ["addons", "demo"]  # And hidden ones (.git, .claude/worktrees).
## One topic of a big folder each, loaded for the files its `paths:` list.
const RULES_FOLDER := "res://.claude/rules"


func test_top_level_claude_md_is_within_budget() -> void:
	var size := _size("res://CLAUDE.md")
	assert_gt(size, 0, "res://CLAUDE.md should exist")
	assert_lte(size, TOP_LEVEL_BUDGET,
		"CLAUDE.md is %d bytes, over its %d byte budget" % [size, TOP_LEVEL_BUDGET])


func test_folder_claude_md_files_are_within_budget() -> void:
	var paths := _claude_md_files_below("res://")
	assert_has(paths, "res://ship_systems/workstations/CLAUDE.md", "nested folders are checked too")
	for path in paths:
		_assert_within_folder_budget(path)


func test_rules_files_are_within_budget() -> void:
	var names := DirAccess.get_files_at(RULES_FOLDER)
	assert_gt(names.size(), 0, "%s should have rules files" % RULES_FOLDER)
	for file_name in names:
		if file_name.ends_with(".md"):
			_assert_within_folder_budget(RULES_FOLDER.path_join(file_name))


func _assert_within_folder_budget(path: String) -> void:
	var size := _size(path)
	assert_lte(size, FOLDER_BUDGET,
		"%s is %d bytes, over its %d byte budget" % [path, size, FOLDER_BUDGET])


## Every CLAUDE.md in the folders below [param folder], at any depth.
func _claude_md_files_below(folder: String) -> Array[String]:
	var found: Array[String] = []
	for child in DirAccess.get_directories_at(folder):
		if child.begins_with(".") or child in SKIPPED_FOLDERS:
			continue
		var below := folder.path_join(child)
		var path := below.path_join("CLAUDE.md")
		if FileAccess.file_exists(path):
			found.append(path)
		found.append_array(_claude_md_files_below(below))
	return found


func _size(path: String) -> int:
	var file := FileAccess.open(path, FileAccess.READ)
	if file == null:
		return 0
	return file.get_length()
