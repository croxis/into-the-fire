---
paths:
  - "ships/{ship_ownership,ship_captain}.gd"
  - "factions/access_rules.gd"
  - "ships/**/spawner.gd"
  - "ship_systems/docks/**"
  - "ship_systems/hangars/**"
  - "ship_systems/workstations/{hangar,deck_console}.gd"
  - "ui/hud/{comms_menu,deck_control_hud,docking_guide,dock_status_label,access_panel}.gd"
  - "ai/tasks/crew/*dock*.gd"
  - "ai/tasks/crew/hold_off*.gd"
  - "tests/unit/test_{docking,deck_control,capital_docking,main_hangar,ship_captain}.gd"
  - "tests/unit/test_hangar*.gd"
  - "tests/unit/test_npc_docks*.gd"
---
# Docking, deck control and hangars

How each class works is in its doc comment; making bays and docks: `documentation/ships_and_stations.md`.

- **Docking** (`DockingPolicy`, server): a small ship slowly inside a carrier's bay is in: its crew come aboard
  through the carrier's spawner, never reparented. Every check is in `refusal`: speed relative to the carrier,
  not hostile (capitals: own side only), room aboard, the clearance, and whether its hull fits the bay's box
  (`BayApproach.fits`, owner 2026-12-28: a cargo shuttle doesn't fit the Hyperion, nor does a Raider fighter).
- **Capital ships**: `CapitalDock` on a station, `CapitalDocking` on the ship. They stay in the world, held there
  each tick. Players only for now.
- **Bays** (`bays_of`): `Ship.small_craft_bays` (B5: `rotation/Main Docking Bay`; Hyperion: `Spawner/Bay1..3`, which
  launch too), else `Area3DDock*`.
- **Deck control** (`DeckControl`, `Ship.deck`, owner 2026-11-30): one ship per bay; a clearance names it
  (`request_dock`, first come first served; ships over 10 km out only when none nearer waits, and one still out there
  gives its bay up to a nearer one, unless a player controls the deck); the bay rests 3 s
  after a ship leaves; launches wait for a free one (`queue_launch`). A player at a deck console decides
  (`ship_systems/workstations/CLAUDE.md`).
- **A side that turns hostile** (#122) loses its clearances and queue places at the next deck check. Its people already
  aboard may still use the ready room to leave (`Console`), nothing else.
- **Players** ask by comms (C: `Ship.comms.request_docking`, `cancel_docking`; answer `_receive_dock_status`; HUD
  `ui/hud/comms_menu.gd`).
- **AI pilots** ask on a DOCK order and, while queued, hold on rings round the bay's `Approach*` marker, each at its
  own `DeckControl.hold_slot`, off the way in (`AiPilot.hold_off`; tasks in `ai/trees/dock.tres`:
  `ai/CLAUDE.md`).
- **A bay's node is where ships are put when they launch**: keep it in its box, at the opening. The trade station's
  sat at the station's centre, so ships came out inside the hull (`test_trade_station.gd`).
- **Hangars** (`ShipStorage`, #44; not `HangarCapability`, the ready room's Launch button): a docked small ship's
  record is kept and its node freed; `ShipLaunch.launch` builds it again from the hangar's `launch_points` (B5
  main bay: `BayLaunch`), else `Spawner`. Add one as an instance of `ship_systems/hangars/ship_storage.tscn` (owner).
  Upkeep: `HangarUpkeep`. Saves: `saves/CLAUDE.md`.
- **A military's players** (`Faction.military`, #88, owner 2026-12-27; the Sandbox's Earthforce and Babylon 5) fly only the
  fighter assigned to them, and ships they own: `AssignedFighter` finds it, on joining and whenever they look.
  From `Faction.any_craft_rank` up (#112, owner 2026-12-30: Ensign) also any unassigned small craft of their side,
  but none `LaunchReserve` keeps for a pilot about to launch.
- **Who may take a ship**: `Ship.ownership` (`ShipOwnership`, #46) and `AccessRules`. Captain and console access:
  `ShipCaptain` (#35). Buying and selling stored ships at a station's ready room: `ShipSales` (#35).
- Tests: `test_deck_control.gd`, `test_docking.gd`, `test_capital_docking.gd`, `test_main_hangar.gd`,
  `test_hangar_upkeep.gd`, `test_ship_captain.gd`, `test_ship_sales.gd`.
