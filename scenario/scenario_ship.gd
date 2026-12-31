class_name ScenarioShip
extends Resource
## One ship, station or other object (a jump gate) in a Scenario.

## Content ID of the ship scene, e.g. b5:hyperion.
@export var content_id: StringName
## Node name in the world. Empty keeps the scene's own name.
@export var ship_name := ""
## Content ID of the system it starts in. Must be listed in Scenario.systems.
@export var system: StringName
## Where it starts. Ignored for one on rails (rails_body). With near_body,
## its offset from that body.
@export var position := Vector3.ZERO
## Its turn, in degrees (Euler, as Node3D.rotation_degrees).
@export var rotation_degrees := Vector3.ZERO
## Owning faction's name, or empty for no faction.
@export var faction := ""
@export var crew: Array[ScenarioCrew] = []
## Wings of its air group named before any crew's (ScenarioCrew.wing), so they
## exist with no NPC pilot yet, for players to join (Testbox, owner 2026-12-16).
## Only ships carry an air group.
@export var wings := PackedStringArray()
## Whether players may start there, if its scene has spawn points (Ship.has_spawn_points).
## Off for the smaller Jovian stations (owner, 2026-12-27), whose scene is Io's too. Those
## who lose their ship nearby still come back there, and starts under cover
## (UndercoverStart) are not these.
@export var player_starts := true
## The ship or station it is based at (another's ship_name; ShipOwnership.home_id): players
## who start aboard one with no wings of its own join a wing there, so they fly that
## station's patrols (EAS Tradewind: Io, owner 2026-12-27). Empty: none.
@export var home := ""
## Kept out of its side's shared picture (see Ship).
@export var excluded_from_picture := false
## Shots do it no damage (SpaceObject.invulnerable): Babylon 5 in PvP.
@export var invulnerable := false
## Its hull reaching 0 loses the game, and it is kept, not destroyed
## (SpaceObject.survives_zero_hull, WorldStatus.lose): Babylon 5 in PvE.
@export var loses_game := false
## The body whose Kepler rails it rides (an id in its system's CelestialSystem,
## e.g. babylon_5), for a station or gate with an OrbitRails; empty for free.
## Its rotation_degrees still applies: it keeps that turn as it orbits.
@export var rails_body: StringName
## With rails_body, how far it rides from that body, in metres (world axes,
## fixed: OrbitRails.offset). The Ran gate rides its own body (jump_gate, 50 km
## off Babylon 5 as CelestialBody.offset, so it has its own frame), turned
## 180° about Y so its ships leave (its local +X) toward B5 and the planet at tick 0.
@export var rails_offset := Vector3.ZERO
## A body of its system (e.g. babylon_5) it starts beside, free, not on
## rails: placed at position from where the body is as the world is built,
## moving with the body's velocity, so it coasts along with it (gravity keeps
## it there; star systems step 3). Empty: position is in the zone's frame.
@export var near_body: StringName
## With near_body: that place is its post (ShipPost), kept with the ship, which its
## helmsman can be ordered back to.
@export var is_its_post := false
## Its market (Market, on a station with one): the stock it wants of each good,
## by content ID, which prices it. A good not here isn't traded, unless
## other_goods_target says otherwise.
@export var market_targets: Dictionary[StringName, int] = {}
## The stock it wants of every good there is that market_targets leaves out, a
## mod's too: it deals in everything (Io, owner 2026-12-24). 0: only market_targets.
@export var other_goods_target := 0
## What its cargo hold has in a new world. A continued one has what was saved.
@export var market_stock: Dictionary[StringName, int] = {}
## Credits in its operating fund in a new world: what it buys with.
@export var operating_funds := 0
## The faction (its name) that puts grant_credits in that fund every 4 hours of
## game time, from its treasury (StationGrants). Empty: none.
@export var grant_from := ""
@export var grant_credits := 0
## Goods move between it and the other stations of its system with this set, unseen
## and hours on the way (TimedFreight), which leaves its fund at least kept_credits.
@export var timed_freight := false
@export var kept_credits := 0
## The recipes its Production modules run (content IDs, kind "recipe"), in the
## order of those modules in its scene; a module past the end is idle.
@export var production_recipes: Array[StringName] = []
## The body whose orbital trade station it is (a BodyEconomy.body_id in
## Scenario.bodies, economy slice 5): once an hour what the
## body's population makes and uses comes to and goes from its stock (PlanetMarket). Empty for none.
@export var economy_body: StringName
## Ships its hangars (ShipStorage: each into the first that takes it and has
## room) hold in a new world, by content ID: count. A continued world has what it saved; one saved
## before the hangar existed is stocked as new. Its scene's own stock_count
## comes first. Trade stations: Io's patrol fighters, the Jovian stations'
## cargo shuttles (owner, 2026-12-21).
@export var hangar_stock: Dictionary[StringName, int] = {}
## Types in hangar_stock that carry a hacked transponder (Transponder), by
## content ID: the name of the faction they pass for. All it holds of that type.
@export var hangar_covers: Dictionary[StringName, String] = {}
## Of its own stock, how many of each type (content ID: count) a station keeps
## and won't sell (economy slice 7c, #35; owner 2026-12-22: Babylon 5 keeps 28
## Starfuries and 3 cargo shuttles, trade stations 3 shuttles). The rest of
## what its hangars hold for it is for sale (ShipSales).
@export var keep_in_stock: Dictionary[StringName, int] = {}
