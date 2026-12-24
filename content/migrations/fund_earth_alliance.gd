extends ContentMigration
## The Earth Alliance's treasury starts at a trillion credits, which pay for Io's
## grants (StationGrants, #73; owner, 2026-12-24). A world from before gets it too: starting
## money is only given to an account that isn't open yet.

const CREDITS := 1_000_000_000_000


func _init() -> void:
	scenarios = [&"b5:sandbox", &"b5:testbox"]


func migrate(world: WorldSave.Saved) -> void:
	var alliance := world.factions.find_by_name("Earth Alliance")
	if alliance:
		world.economy.ledger.mint(world.economy.treasury(alliance), CREDITS, "starting money")
