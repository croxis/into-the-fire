# ship_systems/workstations/

Loaded when working here. Project-wide rules are in the top-level `CLAUDE.md`. Owner's design (2026-11-29):
the design doc's "Consoles, crew and access" under AI and orders; my memory notes list the answers.

A `Console` is a place aboard a ship or station where crew work. Its `ConsoleCapability` children (Helm,
Weapons, Command, Turret, Hangar, DeckControl) decide what it does: each may drive a system node
(`system_node_path`) and carry a behaviour tree that an NPC sitting there runs (combined in a `BTParallel` on
the character's `OperatingConsoleState`). Other children (cameras, reticles) are not capabilities.

- **Seats**: `seats` (default 1; 0 = any number, a ready room); `occupants` in seating order, `occupant`
  the first. A character freed without leaving no longer holds a seat (`is_full` prunes).
- **Access** (`refusal`, server): aboard this console's ship, the ship's top-level side, and rank at least
  `min_rank` (a ready room or ship vendor, `is_public`, also seats visitors not hostile to its side, Q6). Ranks: `Faction.ranks` ladders (lowest first, child factions inherit), `Character.rank` an index into
  its faction's; `min_rank` is on the ship faction's ladder, and a child faction with its own ladder is measured by
  rank name (`rank_on`). A higher rank may take a lower console (a commander may man a turret).
  Captain's access (economy 7a, #35; `ShipCaptain`): players only, not those two.
  Play-testing: in a system with `players_use_any_console` (a scenario's `any_console_systems`) players may take any
  console aboard, rank and side aside; not a military's (`Faction.military`, #88), whose rank decides.
- **Taking** (`take`): refusal, then a full console yields only to a player, who displaces the last-seated
  NPC; players never displace players, NPCs never displace anyone. It leaves its old console first.
  `occupy` is the unchecked seat (scenario crew, launches).
- **Leaving** (`vacate(character)`; no argument: everyone): stops its console trees (the `BTPlayer` is kept
  for the next seat; freeing it used to break re-seating) and sends its brain `leave_console`.
  `Crew.remove_passenger` vacates only that character.
  An emptied helm goes neutral and holds its heading (`HelmCapability.let_go`).
- **Requests**: `Ship.crew.request_console(path)` and `Ship.crew.request_leave_console()` are `any_peer` RPCs: the
  sender's character must be aboard that ship, the path relative and leading to a `Console` under its
  `Consoles` (`documentation/netcode.md`, Security). Tested in `test_console_access.gd`.
- **NPC filling** (`ai/crew_consoles.gd`, once a second per system): MAN_CONSOLE orders first (a
  commander's override, `CrewConsoles.order_to`; moves aside an NPC there on no such order, never a
  player), then free seats of `npc_fill` consoles by `priority`, lowest qualifying rank first. Available
  crew: NPCs aboard, no console, no other objective (a pilot waiting to launch keeps its claim), not an
  air group's fighter pilot (they fly: the Hyperion's would take its helm and fly it on their patrol).
- **HUD list** (`ui/hud/console_panel.gd`, top-left in `HudLayer`'s left column, the access panel under it): the ship's consoles, who sits there (from
  characters' replicated seats) and Take/Leave, greyed with `refusal`'s reason. Aboard capitals,
  stations and multi-seat craft only.
- **Targeting HUD** (contact brackets, lead indicator, the way in to a targeted jump gate: `GateApproach`): `Console.targeting_hud_scene`, else the ship's
  `Ship.targeting_hud_scene`, whose default `ui/hud/targeting_hud.tscn` is set in `ships/Ship.tscn`. Shown by
  `HudLayer.update_targeting`; a replacement reads the selected ship from `Galaxy.hud.targets`. Marks are drawn
  on a `HudSurface` (the game window) or a `GlassSurface` (a cockpit window's mesh, via its SubViewport and UVs).
  The Starfury (`starfury_targeting_hud.tscn`) uses its glass from the pilot's camera, else the game window.
- **Lead indicator**: aims the gun the console fires (`LeadIndicator.armed_system`): a turret through its
  `TurretCapability`, else the `WeaponsCapability`'s system (a ship's Guns). Turret gunners get it from the
  ship's targeting HUD.
- **Priority target** (`ui/hud/priority_indicator.gd`, in HudLayer, every crew member): `Ship.priority_target_id`,
  synced on change; set by `Ship.crew.request_priority` from a commander's P key (their selected target, or 0). Crew
  still pick their own targets. On screen only, for now.
- **Ready room** (`ready_room.tscn`: seats 0, `npc_fill` off, `HangarCapability`, HUD = the Launch button
  `ui/capital/capital_ui.tscn` via `bind_console`): `Ship.spawn_crew` seats arriving players there
  (`Ship.ready_room()`); else the old passenger HUD. Launching vacates the seat. Babylon 5 and the
  Hyperion have one; Babylon 5's `StationCommand` needs rank 5 (Commander on the playtest ladder).
  Ship picker (#46): the HUD lists the stored ships the seated player may take (`HangarCapability`:
  `request_ships` answered to that peer only, `request_launch_ship(id)`; `ShipLaunch.choices_for`). Test: `test_ship_picker.gd`.
- **Ship vendor** (`console_ship_vendor.tscn`: `ShipVendorCapability`, HUD `ui/hud/ship_vendor_hud.tscn`; owner 2026-12-26: apart
  from Launch, which confused): buys and sells small ships (`ShipSales`). Whatever sells ships needs one: Babylon 5, the
  trade stations, the Raider carrier. Test: `test_ship_sales.gd`.
- **Trade console** (`console_trade.tscn`: `TradeCapability`, #96): sitting there opens `TradeScreen`, which a docked helm shares, so
  it has no HUD scene of its own. Whatever has a `Market` needs one. `documentation/trading_screen.md`; `test_trade_console.gd`.
- **Hyperion** (added in the editor): `Consoles/Bridge` (`console_command.tscn`, min rank 5, priority 10),
  `Consoles/Helm` (`console_helm.tscn`: a Console with a Helm, min rank 3, priority 8, bound to `Engines`),
  both on the ship's `Camera3D`, switching to `Camera3DChase` and back (`Console.other_cameras`;
  empty: the Starfury cockpit's own three-camera switch), and the ready room. Min ranks are indices into the playtest ladder. Its
  engines and flip-and-burn braking: `ship_systems/flight/CLAUDE.md`.
- **Turret consoles** (`console_turret.tscn`: a `TurretCapability` and a `Weapons`; owner: one per
  turret, fires only with a gunner): the capability's system is a `Turret` (any ship's), which also
  becomes its Weapons' system; the console views through the turret's `camera` (`view_camera`). Each tick
  (`Ship._rollback_tick`) an NPC gunner, on the server, picks the nearest hostile in its picture within
  `RANGE` (4 km) the turret can reach (once a second, or at once when its target dies; never each tick: 24 idle
  Raider carriers' gunners took 17 ms of it), aims at the lead point and fires through its input record
  (`Character._apply_input` takes a helm or a turret); a player's rotation controls turn it, on the
  server and their own client.
- **Turret netcode**: angles ride in the ship's snapshots (`Ship.guns.encode_turret_angles`, u16 each; blended
  the short way, `SnapshotBuffer.blend_turret_angles`), so every client sees turrets turn. A player
  gunner's own turret is predicted (`Turret.predicted_here`, left out of snapshots): the server sends
  its angles and the last applied input tick after each tick loop (`TurretCapability.send_state`), the
  client replays its inputs since, and its lead is steered as a pilot's. The ship's pilot (no snapshots of
  their own ship) gets the angles in `ShipReconciler.send_state`. Logs "Turret prediction for X:
  N corrections" every 5 s. `gunner()` reads `Console.seated()` (replicated seats); `occupants` is
  server-only. Test: `--testplayer --faction=Earthforce --spawn-at="EASS Hyperion" --gun [--fire]` (Sandbox).
- **Deck control** (`console_deck.tscn`: `DeckControlCapability`, `deck_console.gd`; HUD
  `ui/hud/deck_control_hud.tscn`): a player seated here runs the carrier's `DeckControl`
  (`.claude/rules/docking-hangars.md`): approve (nearest free bay), deny (30 s), reorder docking; launches need approval
  only while ships wait to dock. Nobody or an NPC there: automatic; NPCs fill it (owner). Min rank 3,
  priority 6; on B5 and the Hyperion. Playtest crew there: Lt Mara Okafor (B5), Lt Theo Varga (Hyperion). The server sends the controller
  `DeckControl.view()` when it changes; buttons come back as the `command` RPC.
- System health (slice 2): `ship_systems/CLAUDE.md`. Not yet: hardpoints, repairing
  systems in flight.
- **Virtual helm** (`console_virtual_helm.tscn` + `virtual_cockpit.tscn`, for ships with no cockpit model): a `VirtualCockpit`
  child of the ship holds `Eye` and `Chase` cameras (move them in the ship's scene); the console's `camera_path`
  and `other_cameras` already point at them, and the ship's `camera_path` should be `VirtualCockpit/Eye`. Used by the
  EA cargo shuttle (`test_cargo_shuttle.gd`); the Hyperion still has its own `Camera3D`/`Camera3DChase`.
- **Capital helm HUD** (`ui/hud/helm_hud.tscn`, `HelmHud`): the `hud_scene` of `console_helm.tscn` and the Raider fighter's cockpit. Velocity on the
  ship's own axes (`VelocityBars`, shared with the Starfury's outside views) and autobreak/autospin, bottom right;
  cleared for a `CapitalDock`, how to line up with it (`DockingGuide`). Tests: `test_helm_hud.gd`, `test_docking_guide.gd`.
