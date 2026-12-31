# Wing leaders, merit and ranks

Slices 1 (names, ranks, crews, saves), 2 (merit) and 3 (ship access, allowances) are built; the rest is design. Decided by the owner on 2026-12-30, for release 0.5.0. Points marked *(proposed)*
are Claude's and were not put to the owner one by one.

A player rises to Lieutenant by earning merit, then leads wings: by accepting a wing mission, or by summoning one.

## Ranks and names

- **Leading goes by rank, not by a post.** Any Lieutenant or higher may lead a wing.
- **NPC wing commanders** are NPCs with a flag. They claim wing missions after 25 seconds; players come first.
- **NPC ranks**: one flagged Lieutenant in each wing, the rest Ensigns with some Petty Officers.
- **Names**: a character's name is only the name. The rank is put in front when shown, in short form: "Lt Rhys Calder",
  "PO Ines Halloran". Players have it too. Each faction's ladder gives its own short forms; a trading company can leave
  them out. Someone under cover shows the lowest title of the faction they pose as, never their own.
- **Lieutenants keep the seats they have today**: the Hyperion's helm, and the Raider carrier's helm and deck control.
- NPC promotions wait until NPCs can die for good.

## Merit

| Source | Merit |
| --- | --- |
| Patrol waypoint | 2, and 1 from Ensign up |
| Fighter or shuttle destroyed | 10, split by damage |
| Capital ship destroyed | 100, split by damage |
| Guarding a cargo ship | 1 a minute |
| Hyperspace patrol circuit | 10 for a Petty Officer, 5 from Ensign up |
| Wing mission completed | 20, and 10 more for its leader |
| Raiders: stolen cargo sold to the carrier | 1 per 100 cr |

| Rank | Merit | Meant to take |
| --- | --- | --- |
| Petty Officer | 25 | 15 minutes |
| Ensign | 100 | 1 hour |
| Lieutenant | 300 | 3 hours of mixed play, 6 or more on patrols alone |
| Raider (Raiders) | 50 | |
| Lieutenant (Raiders) | 300 | |

- The times are estimates. Nobody has timed a patrol: the balance playtest must.
- Values and ranks are scenario data, by faction. A server setting multiplies all merit.
- Merit is kept by player and faction. It takes the place of the promotion for 3 waypoints in one patrol.
- **Promotion** is automatic, on docking, once the total reaches the rank.
- Raider Captain stays closed to players.

**Shot down**: the merit earned since the last docking is lost, and a further 10% of that amount, rounded up. With 320, of
which 20 is new: 300, then 298. The total never falls below 0 *(proposed)*.

**Demotion** is immediate, when the total falls below the rank's merit. A demoted leader keeps their wing until it ends.

### As built (slice 2)

Points marked *(chosen)* were settled while building it.

- **Who**: the Sandbox's Earthforce, Babylon 5 (Earthforce's numbers; owner, 2026-12-30) and Raiders, by
  `ScenarioFaction.merit` (`MeritRules`). It isn't passed on to child factions: each needs its own.
- **Fractions** *(chosen)*: only whole points are kept and saved. A part of a point waits in memory for the next award, so
  three players who share a kill get 3.33 each, and 10 after three. A restart loses less than one point.
- **Docked** *(chosen)* means aboard any capital ship or station. Merit earned aboard one, by a turret gunner say, is safe
  at once. Any way of losing a small craft counts as shot down.
- **Waypoints** *(chosen)*: the same one twice running earns once, or going to and fro over its edge would be enough. The
  pay still counts each.
- **Kills**: a shot that lands after its shooter was lost still earns its part. Hull lost to a vortex, or shot off before a cover was blown, earns nobody anything, as with the pay
  (`combat_pay.md`). Unlike it, merit needs no money in the treasury.
- **Guarding** *(chosen)*: given when the cargo ship docks, 20 minutes a trip at most, nothing if it is destroyed. A guard
  shot down loses the minutes until then.
- **Stolen cargo** *(chosen)*: what a sale to the Raiders' own carrier fetches, less what was paid for the goods. Loot cost
  nothing, so all of it counts. Bought goods sell there at a loss, so they earn none. A lot has one average cost: loot
  mixed with bought goods of the same kind counts for less.
- **A rank from before merit**: whoever holds an earned rank with less merit than it takes gets that much, each time a world
  is continued (`Merit.world_loaded`).
- **Setting**: `--merit-rate=2`, or `merit_rate` in `server.cfg`, 0 to 100.
- **Crashes**: merit and ranks are written at each docking and each loss, and with every save. Cargo only with the save, so
  after a crash loot sold since the last one can be sold, and earn, again.
- Room for slice 7: mission merit is one more `Merit.award` and a value in `MeritRules`.

Code: `factions/merit.gd` (`Merit`, `Galaxy.merit`), `factions/merit_rules.gd`, `ui/hud/merit_label.gd`. Tests: `test_merit.gd`,
`test_promotion.gd`.

## Ships

- Crewmen and Petty Officers fly only their assigned fighter.
- From Ensign up: also any unassigned small craft of any faction on their side, cargo shuttles too, but none reserved for a
  pilot about to launch.
- Raiders keep today's rule.

### As built (slice 3)

Points marked *(chosen)* were settled while building it.

- **Who**: players of a faction with `military` set; `ScenarioFaction.any_craft_rank` names the rank. In the Sandbox that is
  Earthforce and Babylon 5 (owner, 2026-12-31), both from Ensign. So Babylon 5's players too have a fighter assigned, are
  offered a random start, and need the rank for a console: `any_console_systems` doesn't count for a military. Its new
  players can't fly a cargo shuttle until Ensign, unless they buy one.
- **Checked by the server** (`AccessRules`) for the ready room's list, at the request, when a waiting launch goes, and when
  trading with a stored shuttle's hold.
- **Reserved** (`LaunchReserve`) *(chosen)*: the craft a waiting pilot picked, a cargo run's shuttle, and one craft for each
  NPC aboard with orders to fly. An NPC without orders reserves nothing: players come first. Only players of rank are
  refused a reserved craft; NPCs and other factions' players take turns as before.
- **Launch with nothing picked** takes a military player's own fighter first.
- **Trading companies'** ships stay for their own members.
- **Demotion** *(chosen)*: it only comes with losing a craft, so nobody is demoted in flight. The lower rank counts from the
  next launch or trade. Cargo left in a stored shuttle waits there. If someone else takes the shuttle, the station pays them for what its
  market buys and can afford; the rest goes with the shuttle, unpaid.

Tests: `test_craft_by_rank.gd`.

## A wing

- It has a leader, NPCs who obey, and players who may follow an order or ignore it. It exists for one mission or one summons.
- Players of any rank on that side may join, in extra places on top of the NPCs.
- NPCs still retreat when badly damaged, whatever the order.

**Orders**, to the whole wing or to one wingman:

1. Form up on me
2. Attack my target
3. Engage at will
4. Cover my target (or me, with none selected)
5. Hold here
6. Return to base

**Summoning**: free NPC pilots of the leader's rank or lower, from their home base. From the ready room, or within 50 km
of the base. The base's own patrol keeps its pilots. A Raider carrier gets 4 more pilots, 8 in all.

| Rank | Pilots |
| --- | --- |
| Lieutenant | 3 |
| Lieutenant Commander | 5 |
| Commander | 9 |

**The leader is lost** (shot down, or away for 2 minutes):

- On a mission, the highest-ranked member of Lieutenant or above takes over, a player before an NPC.
- With nobody qualified, a player of the highest rank there leads for now, picked at random among equals; with no players, an NPC.
- The leader's 10 merit is split by how long each led.
- A summoned wing goes home.

## Wing missions

| Mission | Offered | Ends |
| --- | --- | --- |
| Patrol | While the threat is raised (`CommanderPatrol.is_threatened`) | After 10 minutes |
| Escort | A cargo ship leaves | It docks |
| Hunt | Hostiles seen earlier, now lost | Found and destroyed, or after 10 minutes of searching |
| Intercept | 3 or more hostile craft, or any capital ship | They are destroyed or gone |
| Raid (Raiders) | As raids today (`raids.md`) | As today |

- NPC wing commanders claim one only while hostiles are remembered. Players may always take what is offered.
- A mission takes 3 NPCs besides its leader, fewer where the base has no more.
- Ordinary intercepts, and the players' own patrol, stay as they are.
- The solo patrol pays as today, from the station's fund.

**NPC leaders** give the same six orders, by simple rules: form up in transit, attack when hostiles are near, cover a badly
hit wingman, go home when half the wing is lost. LimboAI trees over rule classes, as the station commander; no strategic AI.

## Money

- A pilot of a wing costs 100 cr for every 5 minutes. NPCs' wages are spent; a player on a wing mission is paid
  the same *(proposed)*. A player who summons a wing isn't paid for leading it *(proposed)*.
- **Earthforce** pays from its own treasury for its missions and summons. **Babylon 5** pays for its own.
- Missions from the Jovian Colonies' and Proxima's stations are Earthforce's to pay *(proposed)*: only the military flies them.
- **Raiders** pay for summons from their own wallet. Unpaid, the wing goes home.
- When a treasury can't pay, no new wing goes out, and one that is out goes home *(proposed)*.

**Allowances**, from the Earth Alliance's treasury every hour of game time, the first at the first tick. What isn't spent is
kept. The amounts are to cover the expected cost (owner); the estimate is Claude's:

| An hour of play | Earthforce | Babylon 5 |
| --- | --- | --- |
| Summons, 3 pilots for 30 minutes each | 2: 3,600 cr | 1: 1,800 cr |
| Missions led by players, 4 pilots for 10 minutes | 2: 1,600 cr | 1: 800 cr |
| Missions led by NPCs, 4 pilots for 40 minutes under threat | 2 bases: 6,400 cr | 3,200 cr |
| Total | 11,600 cr | 5,800 cr |
| **Allowance** | **12,000 cr** | **6,000 cr** |

**As built (slice 3)**. The code calls an allowance a *stipend*: in `Economy`, "allowance" is a member's spending limit.

- `ScenarioFaction.stipend` and `stipend_from`. The giver is named because Babylon 5's parent is Earthforce, not the Earth
  Alliance.
- **The first** is paid as the world is built, the next at each full hour of world time (`Economy.run_period`).
- **Never twice**: `Economy.open_stipend` sets a stipend the world doesn't have yet and pays it in the same call. The saved
  stipend is therefore the record that the first was paid.
- **A format 23 world from before this** *(chosen)* gets its first when next continued. A changed amount in the scenario
  counts from the next hour.
- **A giver short of money** *(chosen)* pays what it has, in the scenario's order (Earthforce first). The rest isn't made
  up later.
- Any member of Babylon 5 may spend its treasury in the Sandbox (2,000 cr an hour, and 5,000 cr in cargo), so purchases can
  use up the money meant for wings. Known and accepted.

Tests: `test_stipends.gd`.

## Controls and HUD

- **Keyboard**: G opens the wing menu, 1 to 6 give an order. G again goes from the whole wing to one wingman, then the next.
- **Gamepad**: hold Y as now; LB changes between the comms and the wing page, RB picks who the order is for.
- **Wing list**: each wingman's name, hull, order and distance, and a marker on their ship.
- **Merit** (built, `MeritLabel`): "+10 merit" in flight, and how much would be lost. Aboard a base: rank, merit, and what
  the next rank needs.
- A tactical map comes later, not in this feature.

## Saves

Worlds from before this are refused, with a message that says why; the file is left as it is. The format changes once for the
whole feature: format 23.

| Kept for | Where | Used from |
| --- | --- | --- |
| Ranks' short titles, wing commanders | `faction_ranks.short_title`, `object_crew.wing_commander` | Slice 1 |
| Merit, and what of it is since the last docking | `player_merit`, by player and faction name | Slice 2 |
| Who gives a stipend | `faction_payments.stipend_from_id` (0: the parent) | Slice 3 |
| Wings, their members, how long each led | `led_wings`, `led_wing_members` | Slice 4 |
| Orders, to the wing or to one pilot | `led_wing_orders` | Slice 4 |
| Missions offered, and their goals | `objectives`, as they are | Slice 7 |

What slice 4 uses is empty until then. Not settled:

- Whether a wing out flying goes on after a restart. The tables allow it.
- What a Hunt looks for: the memory of hostiles seen earlier isn't saved, so an offered Hunt ends with a restart unless its
  objective holds enough by itself.

A table that turns out wrong can still get a format step, which keeps worlds of format 23.

## Slices

1. Names and ranks
2. Merit
3. Ship access and allowances
4. Wings: membership, leader, summons, wages, form up and return to base
5. Wing menu and HUD list
6. Combat orders, then a playtest
7. Wing missions for players
8. NPC wing leaders
9. Hunt, wing intercept and Raider raids
10. Balance playtest, help panel, release notes
