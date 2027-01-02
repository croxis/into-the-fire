# Factions

Factions are the sides in the game: Earth Alliance, Babylon 5, and later player-created factions.
They form a tree. Babylon 5 is a child of Earth Alliance (in the Sandbox, of Earthforce under it).

Factions are political (owner, 2026-12-14). A fighter wing is no faction: it is a unit of the carrier
that flies it, in that carrier's **air group** (below). Wing factions (`is_wing`) were removed on
2026-12-16, once every scenario flew air groups; an older faction record that still says `is_wing`
loads as a plain child faction (`FactionRegistry.from_data` skips keys it doesn't know).

## Where factions live

| Piece | Where | What it is |
| --- | --- | --- |
| `Faction` | `factions/faction.gd` | One faction: name, flags, parent, members. A `Resource`. |
| `FactionRegistry` | `factions/faction_registry.gd` | Every faction in one world, and the IDs that identify them. A plain `RefCounted`. |
| `Galaxy.factions` | `Galaxy.gd` | The registry for the running world. |

There is one registry per world, and `Galaxy` owns it. Factions are not stored in static variables.
Starting a new game or loading a save replaces the registry as a whole, so nothing from the previous
game survives, and each unit test can make its own registry.

## IDs

Every faction has an integer `faction_id`, assigned by the registry when it is created.

- IDs start at **1**. **0 (`FactionRegistry.NO_FACTION`) means "no faction"** and is never assigned.
  Ships and characters default to `faction_id = 0`, so forgetting to set one leaves them with no
  faction instead of silently joining the first faction created.
- IDs are what crosses the network and goes into saves. Ships and characters store and sync only
  `faction_id`. Their `faction` property looks the ID up in the registry each time.
- IDs are never reused. A copy of a registry continues numbering after its highest ID.

## Using factions from code

```gdscript
# Server only: create factions (playtest setup does this in Galaxy).
var ea := galaxy.factions.create("Earth Alliance")
var b5 := galaxy.factions.create("Babylon 5", false, false, ea)  # name, accept_players, accept_children, parent
var ops := galaxy.factions.create("Ops", true, false, b5)       # accepts players

# Look up
galaxy.factions.get_by_id(id)            # null for 0 or an unknown ID
galaxy.factions.find_by_name("Ops")
galaxy.factions.top_level()              # factions without a parent
b5.get_children()                        # direct children
ops.is_a_parent(ea)                      # true: any ancestor counts

# Membership
ops.add_member(pilot)                    # also removes the pilot from its old faction
ops.remove_member(pilot)                 # pilot is left with no faction (ID 0)
ship.faction_id = b5.faction_id          # ship ownership
```

### How a ship or character finds its registry

`ship.faction` and `character.faction` look for the `Galaxy` above them in the scene tree
(`Galaxy.find_for(node)`) and use its registry. A ship sits at
`Galaxy/Zones/<system>/ships/`, and a character sits in a ship's `Crew`, so both are
always under a Galaxy once they are in the world.

Before a node is in the tree there is no Galaxy above it, so `faction` returns null. Logs show
"not in world yet" in that case. Two consequences:

- **Set a ship's `faction_id` after adding it to a system.** The setter records the ship in the
  faction's `owned_ships`, and it can only do that when it can reach the registry. `Galaxy` and
  `Ship.crew.request_launch` both add the ship first.
- **In unit tests, set `faction_registry`** on the ship or character to give it a registry directly.

## Networking

Only the server creates or changes factions. Clients get a copy:

1. When a client connects, `Galaxy._on_peer_connected` (on the server) has the `WorldReplicator`
   (`world/`) send it a world snapshot, `{version, factions: factions.to_data()}`, before anything
   that spawns ships there.
2. The client refuses a snapshot of another version; otherwise it replaces its registry with
   `FactionRegistry.from_data()` and the replicator emits `snapshot_received`.
3. The faction picker (`JoinFlow`, client-only, `ui/join_game/`) is shown only once the copy has arrived
   (`Galaxy.replicator.world_ready()`). It has two tabs (owner, 2026-12-27, #89). Simple: the scenario's
   starts for new players (`Faction.track`, in that order), each with its description, and its first place picked
   already; not where they start under cover, nor at other sides' stations (`starts_at`). Advanced: every faction and place. No tracks (all but the Sandbox): Advanced alone, without tabs.
4. Nothing is sent after that, yet: the copy's `member_ids` go stale as players spawn, but no client
   reads them. A change clients must see would go out as a `WorldReplicator` event.

Why it is built this way:

- **`to_data()` is plain dictionaries.** Objects can't be sent over the network, so the copy holds
  IDs, names and flags, with parents as IDs. `from_data()` rebuilds the tree on the client.
- **The RPC is marked `"authority"`.** Only the server can call it, so a modified client can't push
  its own factions to other players.
- **Clients send IDs, the server checks them.** A spawn request carries a faction ID and a system
  name. `SpawnService.check_spawn_request()` refuses unknown factions, factions that don't accept
  players, and anything that isn't a direct child of `Zones`
  (`Zones.get_system` checks names the same way). (Without that last check, a name like
  `".."` would resolve to a node outside the systems.)

Not sent to clients: the AI doctrine (only the server's AI uses it), the server-only lists of
owned and detected ships, and `excluded_from_picture` (which factions are covert is the server's to know).

## Hostility and relations

Each pair of factions shares **one score** (owner, 2026-12-30, #121): `FactionRegistry.set_score(a, b, score)`, read with
`Hostility.score(a, b)`. 0 is neutral. It covers the factions below both, and one of their own beats it: the entry the
fewest steps up counts, of two as near the lower. War comes from the score alone, in steps:

| Score | Who attacks |
| --- | --- |
| above -10 | Nobody. |
| -10 or lower | Each side, the other's ships in systems it controls (`System.claimed_by_id`, from `Scenario.claimed_systems`). Nowhere else: Ran is nobody's, hyperspace is neutral. |
| -20 or lower | Both, also on a tachyon beam that runs directly between a system of each (`Borders`). Their hyperspace patrols fly that whole beam, not 50 km of it, so that they meet. |
| -30 or lower | Both, everywhere. |

So the question always has a place, a ship or station there, and at the first step a direction:

- `Hostility.attacks(a, b, here)`: whether `a` attacks `b`'s ships there. Commanders, raids, and stations: they refuse
  docking, trade and sales exactly where their side would attack. NPC traders ask it of the station they are bound for.
- `Hostility.hostile(a, b, here)`: either of them does.
- `Hostility.hostile_to(pilot, ship, arena)`: whether this pilot may shoot at it on sight. NPC pilots (`ai/engagement.gd`) and turret
  gunners. `Hostility.threatens(ship, pilot, arena)` is the other way round: cargo shuttles run from those. The HUD's red marks
  (`ContactBrackets`) mean either.
- `Hostility.at_war(a, b)`: the last step, for what has no place (who may claim an objective).

More rules:

- **Fighting back.** Whoever hits a ship may be shot at from it for a minute, whatever the score, and by its escort
  (`DamageLog.was_hit_by`). A stray shot of its own side starts no fight. A player's client is told who
  hit the ship they are aboard (`Guns.announce_attacker`; only of a ship it has, fog of war), so the HUD marks them red and the
  wing menu offers to attack them; not who hit a ship they escort, and it forgets when they jump.
- **Arena.** In a system marked `arena` (by a scenario, as Ran in PvP), the wings of one carrier's air
  group are hostile to each other (`Hostility.is_rival`, by pilot, since wings are no factions; below);
  the carrier and its staff stay neutral to them. A wing pilot at a turret fights the other wings too.
- **Scenarios** set scores by faction name, once a pair (`ScenarioFaction.relations`), never between a faction and one above or
  below it. `locked_relations` lists those that never move (`FactionRegistry.is_locked`), applied on every boot, not saved. The Raiders are
  locked at -30 with the Earth Alliance, the Centauri, the Narn and the Minbari.
- **Clients** get the scores with the faction data, and who claims a system and which sides share a border in the snapshot's
  `system_rules`. Beams are the server's alone (fog of war), so from -20 their HUD marks the other side red all over hyperspace.

### Changing a score during play (#122)

`FactionScores.change_to(galaxy, a, b, score)` is the one way to, on the server; for a change by some points, pass
`Hostility.score(a, b)` plus them. `FactionRegistry.set_score` is for building a world only: it asks nothing and tells nobody.

- It refuses a locked pair, the factions below it, and a change that would move a locked pair from above. Scores stay within
  -100 to 100. It returns why not, or "".
- It stays where it is left: nothing drifts back (owner). It is saved with the factions, by the next autosave.
- `Galaxy.happenings.standing_changed(faction_id, other_id, before, now)` announces it, once, for the pair it was set on, the lower
  ID first. The factions below are covered without a signal of their own. Setting a score it already has is no news.
- Clients are told at once (`WorldReplicator.send_score`), so their HUD marks follow; who joins later has it from the snapshot.

Nearly everything asks `Hostility` anew each time, so fights, trade, docking and orders follow by themselves. What remembers:

- **A truce.** When a score rises past a step, ships forget who hit them in that war. Shots fired up to 3 s after it start no fight
  either (`TRUCE_TICKS`): NPCs look whom they fight twice a second. Without this, fighting back kept every dogfight going for
  good (`test_score_changes_flight.gd`). Clients do the same for their own player's ship.
- **Orders.** A pilot loses an order that war puts out of their reach, such as an Earthforce pilot's patrol for the
  Jovian station they are based at. Players are told.
- **Commanders** forget, within a second, the ships they would no longer attack where they saw them, so they call off intercepts
  and send no help against them.
- **A raid** ends when its prey is no enemy any more.
- **Docking.** A ship whose side becomes an enemy loses its clearance or its place in the queue, and its players are told. A visitor
  aboard by then can't trade or buy ships, but may still use the ready room to leave.

The host's console (the ` key) shows and sets scores. Names with spaces go in quotes:

```
faction_score
faction_score "Babylon 5"
faction_score "Babylon 5" "Narn Regime"
faction_score "Earth Alliance" "Narn Regime" -20
```

Without a number it only shows: every score that is set, all of one faction's, or one pair's, and which pair it comes from if
not their own. After a change it lists the pairs below that moved too, and those that did not, as they have a score of their own. A joined player's
console refuses. A dedicated server has no console, and its Discord bot has no such command yet.

## Ranks and names

A faction's `ranks` are its ladder, lowest first; a faction without one uses its parent's. A character's name is only the
name (owner, 2026-12-30). What players read is `Character.titled_name()`: the rank's short form in front, "Lt Rhys Calder",
from `rank_titles`, one for each of `ranks`. A faction with a ladder and no titles, as a trading company, shows names only.
Logs and records keep the plain name.

Someone under a cover shows the lowest title of the faction they pass for, to everybody. Their real rank is sent to their own
player alone (`CoverBook.own_rank`), not to the rest of their side.

## Carrier air groups

`AirGroups` (`air_groups/air_groups.gd`, `Galaxy.state.air_groups`, server) holds each carrier's air
group: by the carrier's ship ID, its named wings, each a list of pilot IDs. A pilot is in at most one
wing. IDs, not nodes, because a pilot is a new `Character` node each time they launch or dock, and so
the record can be saved as it is (`to_data` / `from_data`; nothing saves `WorldState` yet). A world
restart starts with none. A pilot who dies leaves their wing, so a wing counts living pilots: a crew
member who doesn't come back when their ship is destroyed (`SpawnService.on_ship_destroyed`: no
respawn, no carrier, or a full one). One who respawns keeps their pilot ID, and so their wing, wherever
they respawn (owner, 2026-12-15). A player who spawns again after dying is a new pilot with a new ID.

- **A destroyed carrier's wings** (owner, 2026-12-15): those with living pilots move to the nearest
  carrier on its side in its system (a capital ship or station, as for respawns;
  `SpawnService._carrier_lost`, `AirGroups.relocate`), merging into a wing of the same name there; its
  empty wings go with it. With no carrier left there, its wings with pilots stay under its ID.
- **Off duty** (owner, 2026-12-15): a disconnected player's character stays in the world and in their
  wing, but off duty (`Character.on_duty`, kept through launches and respawns): a new player's choice
  of wing doesn't count them, and they give up their objectives. They are on duty again when they log
  back in. Duty cycles wait for personnel management.

- **Who flies a carrier's patrols and intercepts**: the pilots of the air group of the carrier that
  posted them (the objective's `anchor_ship_id`; `CrewOrders.flies_for`). Being in the carrier's
  faction isn't enough: Babylon 5's staff are in it too. An order given to a pilot outright
  (`CrewOrders.given_to`) needs no air group: whoever gave it chose them (owner, 2026-12-15). PvE's
  Raiders are flown that way: the `WaveDirector` orders the pilots it made (`is_own_pilot`, in the
  Raiders' faction) to attack Babylon 5, an intercept anchored on the target, not on their carrier.
- **How pilots join one**: a scenario names a crew member's `wing` (`ScenarioCrew.wing`), and they join
  that wing of the ship they start aboard (`ScenarioLoader.spawn_crew`). The Sandbox's Babylon 5 has
  four wings (owner, 2026-12-15), all in Babylon 5's faction: Alpha (Rhys Calder, Anya Petrova),
  Beta (Kwame Osei, Lena Marsh), Delta (Tomas Reyes, Hana Sato), the same pilots as PvE's,
  and Zeta (Warren Keffer, Doe John, Susan B. Anntonny). PvE's Babylon 5 has the same four wings of two
  (Zeta: Iris Novak, Dev Kapoor), all in Babylon 5's faction.
- **Wing commanders** (owner, 2026-12-30): in the Sandbox and Testbox, the first pilot of each fighter wing is a
  Lieutenant with `ScenarioCrew.wing_commander` (but for the Sandbox's Zeta, where Warren Keffer starts as an
  Ensign and Doe John leads), the rest are Ensigns and Petty Officers (the Raiders': rank Raider).
  The flag stays with the pilot and is saved. Nothing reads it yet (`wing_leaders.md`).
- **Wings with no pilots yet**: a scenario may name a ship's wings outright (`ScenarioShip.wings`,
  `AirGroups.add_wing`), named before any crew's, so they exist empty for players to join. Testbox's
  Babylon 5 has Alpha, Beta, Delta and Zeta Wing that way, with no NPC pilots (owner, 2026-12-16: it
  plays as before, so its commander's patrol stays unfilled).
- **Players join one** when they spawn aboard a carrier with an air group: its wing with the fewest
  living pilots on duty, the first named on a tie (`SpawnService.join_air_group`, `AirGroups.smallest_wing`;
  owner, 2026-12-15). The server picks, unless the scenario lets players pick.
- **Players pick one** where the scenario says so (`Scenario.players_pick_wing` ->
  `SpawnService.players_pick_wing`; owner, 2026-12-15: PvE; 2026-12-16: Testbox, PvP). The join picker lists each
  spawn ship's wings under it with their pilots on duty (`spawn_wings`, sent with the spawn points), and
  the spawn request names the wing picked (`--wing=NAME` for test players). The name comes from a
  client, so the server checks it is one of that carrier's wings (`check_wing`) and refuses the spawn
  otherwise; no wing named: the smallest. Where players don't pick, a named wing is ignored.
- **In an arena** (`System.arena`: Ran in PvP; owner, 2026-12-16), the wings of one carrier's air group
  fight each other, NPC pilots and players alike (`Hostility.hostile_to`: NPC engagement, turrets and the
  HUD's colours). PvP's Babylon 5 has Alpha, Beta, Delta and Zeta Wing, empty, for players. A ship's wing is
  its fighter pilot's; a carrier or station is no wing's, whoever is docked aboard, so Babylon 5 and its
  staff are neutral to every wing. The wings share their side's sensor picture, as before.
- **Clients know pilots' wings, not air groups**: the server copies each living pilot's carrier ID and
  wing onto their `Character` (`wing_carrier_id`, `wing`; `AirGroups.tag`, called on joining a wing and
  when a lost carrier's wings move), which `CharacterSync` replicates (as shown: none under a cover) and
  `serialize` carries into the new character of a launch, docking or respawn. `AirGroups` stays the
  record that decides; the copy is for the arena rule on clients.

## Coming back

A pilot whose ship is destroyed comes back at once (`SpawnService.on_ship_destroyed`, if the `RespawnRules` allow
it): aboard their air group's carrier in that system, else the nearest carrier or station there on their side. NPCs
stop at that. A player whom nothing there takes in comes back aboard their side's carrier in any system (owner,
2026-12-22): their air group's, else the one their ship was based at, else the first with room. With none anywhere
they are dead, and after 3 seconds get the join picker again (`SpawnService.died`). A faction's `start_ids`
(`ScenarioFaction.starts_at`: Expeditions players at Babylon 5 and Proxima) count as their side's here, for players only.

Nobody is left at the picker without a reason (#89): full ships aren't offered; with none of their own side's left,
`SpawnService.start_info` says why and when the next one comes (`ShipArrivals.next_for`); and a refused
start (the place was lost since) brings the picker back (`SpawnService.spawn_refused`).

## Passing for another faction

A ship with a hacked transponder (`Transponder`, #61; the Sandbox Raiders' two cargo shuttles) is taken for its
cover's faction by everyone but its own side: HUDs, NPCs, docking, trade. `faction` stays the truth on the server;
`faction_to(viewer)` is who somebody takes a ship or pilot for. Its pilot keeps the cover aboard a station they
docked at, but may use only its ready room and ship vendor, as any visitor, and their money and ships stay their own side's.

The cover is blown for everyone when the ship is seen (by another side's sensors, which must see both ships, or the ship and the container)
docking with or leaving one of its own side, or collecting dumped cargo (owner, 2026-12-31), hits another side's ship, or comes within about 500 m of a fighter's or
warship's sensors. Stations can't tell. Docking unseen with its own side's carrier restores it.
A shuttle sold to a station keeps its transponder, so whoever buys it can pass for the cover's faction too.

Players of a faction the scenario lists (`Scenario.undercover_starts`; the Sandbox's Raiders, owner, 2026-12-22) may
also start this way, at any other side's station with a market: they pass for its faction, and a ship lent by their
own waits in its hangar with a transponder hacked to match (`UndercoverStart`).

One tell is left: a side always knows where its own ships are, so an "Earth Alliance" shuttle that drops off
Earth's sensors is not one of theirs.

## Fog of war

A top-level faction's ships share one sensor picture: each player is told about the ships their side
owns or detects (`FogOfWar.view_of`, see the netcode notes in `CLAUDE.md`). In hyperspace players share only
with friends within 30 km of their own ship (`System.share_range_m`). A faction or a ship can be
kept out of it (`excluded_from_picture`, in the scenario or changed in play once a leader is allowed:
`FogOfWar.check_exclusion_change`, only the leader of the owning faction or one above it):

- **An excluded faction** (a covert unit): its ships, and what they detect, are seen by it and the
  factions below it, not by the rest of the side. One-way: it still sees the shared picture.
- **An excluded ship**: only its own crew know where it is and what it detects.

Either way, another side's sensors (or the rest of its own side's) can still detect it.

Changes after joining aren't sent yet, because nothing changes factions during play so far. When
faction creation, reorganising or secession is added, the server should send the change (or a fresh
copy) to every client.

## Tests

- `tests/unit/test_faction_registry.gd`: IDs, lookups, the tree, the network copy, lookups from
  ships and characters, and spawn-request checks.
- `tests/unit/test_faction.gd`: the tree queries on `Faction` and membership changes.
