# Wing leaders, merit and ranks

Slices 1 (names, ranks, crews, saves), 2 (merit), 3 (ship access, allowances), 4 (summoned wings), 5 (menu and list), 6 (combat orders), 7 (wing missions for players) and 8 (NPC wing leaders) are built; the rest is design. Decided by the owner on 2026-12-30, for release 0.5.0. Points marked *(proposed)*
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
  Earthforce and Babylon 5 (owner, 2026-12-31), both from Ensign. So Babylon 5's players too have a fighter assigned, and
  need the rank for a console: `any_console_systems` doesn't count for a military. Its new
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

### As built (slice 4)

Points marked *(chosen)* were settled while building it. The owner settled those marked (owner) on 2026-12-31.

**Who**: the Sandbox's Earthforce, Babylon 5 and Raiders, and the Testbox's Babylon 5, by `ScenarioFaction.wing_rules`
(`WingRules`). It isn't passed on to child factions. A rank that isn't listed gets as many as the one below it: a Captain gets 9.

**Summoning**

- The home base is the station or carrier whose air group the player is in *(chosen)*.
- **Free pilots** (owner) are fighter pilots aboard with nothing to do. Patrols and promised reinforcements keep theirs, and so
  do the cargo shuttles (`WingRules.kept_wings`). They can be of another faction on the same side, as Earthforce's are at the
  Jovian stations. Fewer than the rank's number is fine. Each needs a fighter, which `LaunchReserve` then keeps for them.
- A player leads one wing at a time, and has a wing or an escort but not both *(chosen)*: they would fly in the same places.
- Rank counts only at the summons: a demoted leader keeps the wing until it ends.

**Flying**

- NPC pilots hold one `LED_WING` order and fly the escort tree with the leader's ship as the charge: beside it, through gates,
  and after it on their own if left behind. Near a friendly station (about 3 km from its bay's way in), or with the leader aboard
  any station or carrier, they wait outside it. **Launched from a cobra bay** (owner), the leader has them once 400 m from its
  arm, until they ask to dock or have been 3 km away.
- **Form up means hold formation, don't fight** (owner), whatever happens. The other orders: slice 6 below. A pilot whose
  hull is below the doctrine's retreat line goes home and isn't replaced.
- **Return to base** ends the wing when given to all of it. Given to one wingman, only they go. They dock, their fighter
  is back in the hangar, and they are free again.
- Nine have been flown through a gate together once, in a test: all came through, the nearest two 44 m apart.

**Players in a wing** join by the leader's name and leave when they like. They hold no order, cost nothing, and read the
leader's orders as a line on their HUD.

**Money**: paid ahead. Each NPC pilot's first 5 minutes are paid as they launch (owner), so a wing sent back from the hangar
costs nothing. Then every 5 minutes from the first launch for all still in it, all or nothing *(chosen)*. The payer must be able to
pay for everyone at the summons. Nothing is given back when it ends early. Wages leave the world (`Ledger.sink`).

**It goes home** when the leader orders it, is shot down, changes sides, or is away for 2 minutes; when nobody can pay; when no
NPC pilot is left; when its base is gone (its pilots then dock at another). **Away** (owner) is disconnected or docked, or aboard
a capital ship without flying it. So a leader who summons from the ready room has 2 minutes to launch.

**A restart** (owner): the wing goes on with the same pilots and the same time to the next wages. Its leader is away until
their player logs in.

**Secrecy**: every answer goes to the one who asked, and nobody outside a wing is told of it. Whoever asks to join a wing of
another side, by true factions, reads the same as for a wing that doesn't exist, or it would give away a Raider under cover.

**The console** (the ` key) has `wing summon`, `wing form|attack|engage|cover|hold|home [pilot]`, `wing join <leader>`
and `wing leave`. They send the requests the menu sends (`LedWings.request_*`), so they work for joined players too. Joining has
no other way yet. The host's `player_rank <player> <rank>` gives a rank, with its merit, for playtests.

**Worlds saved before this** keep the crews they have: no reserve pilots at the Testbox's Babylon 5, and four pilots on a Raider
carrier that is there already. Carriers that arrive later have eight.

**Known gaps**

- The wing of a Raider under cover who docks at a hostile station waits outside it for up to 2 minutes. It is shot at, and
  anyone watching can guess whose it is.
- Joining and leaving over and over fills the leader's HUD with messages: there is no rate limit.

Code: `led_wings/`. Tests: `test_led_wings.gd`, `test_led_wings_flight.gd`, `test_led_wings_save.gd`.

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

### As built (slice 7): missions for players

Patrol and escort. Points marked *(chosen)* were settled while building it.

**Offered**: in the objectives panel of players based there, by each base of Earthforce's or Babylon 5's side that has launch bays.

- One patrol per base at a time, and one escort nobody leads yet. Each cargo ship is offered once *(chosen)*; again only if
  its wing never set out.
- A cargo ship that turns back and docks where it set out from ends the escort without merit (owner, 2026-12-31). Running for another
  station is as good as its own.
- An offer nobody took goes when its reason does: the threat is over, or the cargo ship has docked, jumped or been lost.

**Taken**

- "Lead" is for a player of Lieutenant or higher who is based there, in the ready room or within 50 km. Then it reads "Join", for
  players of any rank on that side.
- Below that rank the panel shows an offer without a button, "needs a Lieutenant" (owner, 2027-01-01).
- Another side hears nothing back, as for a mission that isn't there.
- It is refused if the treasury can't pay everybody's first 5 minutes *(chosen)*. With no free NPCs it can be flown alone *(chosen)*.
- The wing is an ordinary one: all six orders work. "Return to base" to the whole wing calls the mission off *(chosen)*.

**Time and pay**

- A patrol's 10 minutes count from its leader's first flight *(chosen)*, in game time.
- NPCs' wages are as for a summons: ahead. Those out before the leader are paid as they launch, and next 5 minutes after the
  mission starts, so a patrol costs two wages each however long they waited. Players get their 100 cr at the end of each 5 minutes, if out flying then and in it for at
  least half of them *(chosen)*: paid ahead, joining and leaving over and over would empty the treasury.
- A treasury that runs dry ends the mission.
- After a wing patrol a player docks before taking another patrol, as after the solo one *(chosen)*.

**Merit**: 20 for each player with it at the end who joined in its first half *(chosen)*. "With it" is flying within 50 km of the base,
or 20 km of the cargo ship. The leader's 10 is split by the time each led in flight; an NPC's part is nobody's. What guarding a cargo
ship pays by itself (`combat_pay.md`) comes on top.

**Who leads next**

- First a player of Lieutenant or above, then an NPC of Lieutenant or above, then any player, then any NPC; of those, the highest
  rank. So a player who is a Lieutenant goes before an NPC Lieutenant Commander (owner, 2026-12-31).
- Only those out flying are picked. When the leader is shot down or drops it with nobody out yet, somebody aboard gets it, with 2
  minutes to launch *(chosen)*.
- One who leads for now makes way once somebody of the rank is out *(chosen)*. An old leader stays in the wing.
- An NPC who leads flies a patrol's route itself; on an escort all of them keep beside the cargo ship. What it orders: slice 8, below.

**How it is kept**: a mission is a `WING_MISSION` objective that players claim. Its NPCs hold the wing's `LED_WING` order as in any
wing, so nothing in their flying had to change. `LedWing.objective_id` ties the two together.

**Trying it** (Testbox, in the host's console):

1. `player_rank <your name> Lieutenant`. Be in Babylon 5's ready room.
2. `wing_mission patrol 3` offers a patrol of 3 minutes, threat or not. Press Lead in the objectives panel, then launch.
3. `npc_raiders` brings something to fight; G then 1 to 6 gives the orders.
4. For an escort: dock first, then `npc_cargo` sends a cargo ship, then `wing_mission escort` once it is out.
5. To see the lead pass on: press Drop, or stay docked for 2 minutes.

**Known gaps**

- Idling within 50 km of the base for 10 minutes earns a patrol's pay and merit. For the balance playtest (slice 10).
- An escort has no time limit: a cargo ship that never docks costs wages until the treasury is empty.
- After a server restart the leader has 2 minutes to come back, but players who had joined are out of it at once. They can join
  again, as if they had just come.
- No entry in the wing menu: joining is by the panel, or `wing join <name>`.

Code: `led_wings/wing_missions.gd` (`WingMissions`), `ai/tasks/command/post_wing_missions.gd`, `ai/tasks/wing/fly_wing_patrol.gd`. Numbers:
`WingRules.mission_pilots`, `MeritRules.mission` and `mission_leader`. Tests: `test_wing_missions.gd`, `test_wing_missions_flight.gd`,
`test_wing_missions_save.gd`.

### As built (slice 8): NPC wing leaders

An NPC wing commander takes a mission no player took, and leads it by simple rules. Points marked *(chosen)* were settled while
building it.

**Who takes one**

- 25 seconds after it is offered, also with no player about *(chosen)*, and only while hostiles are remembered: in the base's system,
  or where the cargo ship goes. A patrol the host offers without a threat (`wing_mission patrol`) waits for a player.
- An escort before a patrol *(chosen)*, as the cargo ship won't wait.
- With at least one other pilot and at most 3 (`WingRules.mission_pilots`), if the treasury can pay everybody's first 5 minutes.
- The base's ordinary patrol keeps its places. A commander flying on it leaves it if somebody else can take the place *(chosen)*.
- Not one with other orders, in a fight, or with less than half its hull.

**Instead of ordinary escorts** (owner, 2027-01-01): a cargo ship gets a wing or the ordinary pair (`npc_escorts.md`), never both.

- The wing, if a commander could lead one now. The cargo ship sets out alone meanwhile, as players have first pick, then waits near
  home and at the gate for its wing. Seen in the Testbox: 6 km behind as it launched, in its place a minute later.
- The pair, at once, if no commander is free or the treasury can't pay. Also for a second cargo ship while one offer is open, and
  once a wing was called off.
- Both only if a player takes the offer after the pair has gone: that wing keeps beside the player. Should an NPC lead it later, it
  keeps beside the cargo ship, outside the pair's places.

**What the leader orders**, looking twice a second. It obeys its own orders to the whole wing.

| When | Order |
| --- | --- |
| Half the wing is lost: shot down, or gone home damaged | Return to base, which calls the mission off |
| On an escort, throughout | Cover (the cargo ship): attacking would draw them off it |
| On a patrol, one hostile near | Attack it |
| On a patrol, several near | Engage at will, until none is left *(chosen)* |
| On a patrol, none near | Form up, and fly the route |
| Somebody under half hull, a hostile near them | The nearest sound wingman covers them until it is over |

- "Near" is within the doctrine's `intercept_range` (5 km) of any ship of the wing, and for one they are after already 7.5 km
  *(chosen)*. On a patrol never further than 50 km from the base *(chosen)*.
- They form up once nothing has been near for 3 seconds *(chosen)*: sensors lose a ship now and then for a moment.
- A player flying with them makes up for one pilot lost *(chosen)*. Pilots a player who led before sent home aren't lost.
- A ship of a side they aren't at war with counts as hostile once it has hit one of them. If it hit the leader, all attack it; if only a
  wingman, the order is engage at will, and that wingman fights back.
- On an escort nobody covers the leader in particular *(chosen)*, and no player is told to cover anybody.
- Hold here is never given: nothing in these rules needs it.
- An order is given only when it changes, as players in the wing read each one.

**Players** of any rank join by the panel or `wing join <name>`. One of Lieutenant or above gets the lead once out flying, as in
slice 7, and the NPC then follows.

**Cost**: a patrol with 4 pilots takes 800 cr in its 10 minutes, and another is offered while the threat lasts. A leader still waiting
for the launch bay isn't counted as lost; a pilot who is out leads until then.

**Trying it** (Testbox, in the host's console):

1. As a Crewman, who can't take the lead, launch from Babylon 5. `npc_raiders 2 12` brings Raiders 12 km ahead.
2. The commander offers a patrol: "needs a Lieutenant". After 25 seconds it gets a "Join" button and Lt Rhys Calder's name, unless
   he took an escort first: then that does. In the Sandbox more than one can lead.
3. Join, and read the orders on the HUD as the wing meets the Raiders.
4. `player_rank <your name> Lieutenant`, then join: the lead is yours.
5. An escort: with Raiders about, `npc_cargo Babylon Io machined_parts 20`. Cargo ships that leave by themselves may get the wing first.
6. Half the wing lost: `npc_raiders 8`.

**Server time per tick**, Testbox, mean of three runs of 9,600 ticks each: 5.03 ms before (31 ships out), 5.65 ms with an NPC's wing
on patrol (34 ships), 5.70 ms with the same wing sent out by hand on the old code. So the three more ships cost it, not the leader, whose
rules take 0.3 to 0.4 ms twice a second.

**Known gaps**

- In the Testbox only Babylon 5's wing commander (one) can lead. In the Sandbox all can but those of Io and Proxima Station. The
  others are of factions without `wing_rules` of their own (the Jovian Colonies, Proxima Colony; in the Testbox Europa's, Ganymede's and
  Callisto's too). Their bases still offer missions, to players, and their cargo ships get the ordinary pair.
- An escort through the gates keeps a commander for a quarter of an hour, and what comes up meanwhile gets no NPC's wing if there is no
  other.
- The threat is over once the last attacker is destroyed, so a patrol nobody took yet is withdrawn.

Code: `ai/wing_leader.gd` (`WingLeader`, the orders), `ai/trees/lead_wing.tres` and `ai/tasks/wing/`; `WingMissions.take_as_npc` and
`sends_wing`. Tests: `test_npc_wing_leaders.gd`, `test_npc_wing_leaders_flight.gd`.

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

### As built (slice 5)

Points marked *(chosen)* were settled while building it.

**Keyboard** (`WingMenu`, action `wing_menu`): G opens the menu for the whole wing, G again goes to wingman 1, 2 and so on, then
back to all. An order closes it, and so does 0 *(chosen)*: G is taken for going on. Without a wing, 1 summons one, or the line
says which rank it takes. In somebody else's wing, 1 leaves it. The keys work with Shift or Ctrl held *(chosen)*: those are
thrust.

**Controller** (`RadialMenu`): the wheel always opens on comms. LB turns to the wing page and back, RB picks whom the order is
for. The orders go clockwise from the top in the order of the numbers, so return to base is up left. On the comms page RB is
still the next target. They are whatever the player has on next and previous target, as at the trade screen, so a flight stick with
those bound has the wing page too.

**No order goes astray** *(chosen)*: when the wingman picked leaves the wing, the orders go grey instead of going to
everybody, and when the wing ends, the menu closes, or 1 would summon another.

**The list** (`WingList`, in the left column) has a number, name with title, distance, hull and order for each. In somebody
else's wing its leader comes first, as "L". Their ships carry a chevron with the same number over the usual mark, and off screen
the number stands by the arrow: shape and figure, not colour.

**What a client is told** (`WingRoster`, `Galaxy.wing_roster`): who is in the wing and their orders, sent only to its leader
and members, and never where anyone is. Hull and distance come from the ships the client sees anyway *(chosen)*. So a wingman
beyond the side's sensors, in another system, or more than 30 km off in hyperspace reads "no contact", and one inside a station or
carrier in sight reads "aboard". It goes by pilot ID, so launches, jumps and joining again don't lose it.
A listen host's machine has every ship, and outside hyperspace shows them all (`network/CLAUDE.md`), so there its player also
reads the hull and distance of a wingman beyond the sensors.

**Known gaps**

- Joining a wing has no menu entry: it needs the console.

Tests: `test_wing_menu.gd`.

### As built (slice 6): combat orders

Points marked *(chosen)* were settled while building it. The owner settled those marked (owner) on 2026-12-31.

| Order | Whom they fight | Where they fly |
| --- | --- | --- |
| Form up | Nobody, even when hit: it also means break off (owner) | Beside the leader |
| Attack | The target, however far off in the system *(chosen)* | After it |
| Engage at will | Hostiles within the doctrine's `intercept_range` of their own ship, 5 km *(chosen)* | Beside the leader between fights |
| Cover | Hostiles within 5 km of the ship covered (`EscortDuty.LEASH`) | Beside that ship, 150 m above its escorts' places |
| Hold here | Hostiles within 5 km of the spot (owner) | The spot, and back to it after a fight |

- They fight only what their side sees, and a pilot whose hull is below the doctrine's retreat line goes home whatever the order.
- **The whole wing or one wingman**: an order to everybody replaces what each was told before, and whoever joins later
  gets it too *(chosen)*.
- **Players in the wing** read the order and do as they like. The ship is named only to those whose side sees it; to others
  it is "my target", and "a contact" in the list.

**The target is gone** (destroyed, jumped, inside a hangar, or hostile no more): they cover the leader, who is told
(owner). It counts as gone after 5 seconds unseen (`LedWings.LOST_SECONDS`) *(chosen)*, as sensors lose a ship now and
then for a moment; they cover the leader meanwhile. A covered ship isn't followed through a vortex *(chosen)*.

**Cover** without a target, or with a hostile one, is "Cover me" *(chosen)*: in a fight the selected ship is mostly an enemy.
Two wingmen can't cover each other, as each would follow the other.

**Hold here**

- When the leader leaves the system, those holding stay, and any order reaches them in any system (owner). A leader away for
  2 minutes still ends the wing.
- The place is kept relative to the body it is near, as a bare point would be left behind on its orbit.
- Near a station they wait off its bay, as an escort does *(chosen)*. Not in hyperspace, where currents carry everything off, and
  only from a ship out flying *(chosen)*.
- One without a way to its place, or to the ship it covers, goes home *(chosen)*.

**What a client may ask** (`LedWings.request_order`): the ship ID is the client's word. The server looks only among the ships
the leader's side sees in the leader's system. For any other the answer is "No contact with that target", the same for a ship that
is hidden, elsewhere or made up. Whether it is hostile goes by what it shows (`Hostility.hostile_to`), so a Raider under
cover "is not hostile", like any friend. A neutral that shot the leader's ship is hostile for a minute
(`documentation/factions.md`, Fighting back): the wing may be told to attack it, and goes for it that long, or longer if it
hits them too.

**To adjust**: what each order means is in `ai/wing_duty.gd` (`WingDuty`), and what ends one in `LedWings._look_for_targets`. The
flying is `ai/trees/led_wing.tres`; `Engagement.nearest_hostile` picks the target.

**Trying it**: the Testbox has a side called Raiders with nobody in it. The host's `npc_raiders [how many] [km ahead]` brings
some fighters that attack the host's ship.

**Known gaps**

- Pilots who attack the same ship can still hit each other, rarely, as the owner wants. They hold fire while any working gun has
  a friend on its line (`GunAim.guns_clear`), and keep about 120 m between hulls across their line to the enemy
  (`GunFight.SPACING`). Simulated attacks with five pilots: friendly hits in 11 of 30 fights before, none of 50 after; with eight,
  1 of 20. True of all NPC fighters, not only wings.
- A listen host's machine shows ships its side doesn't see, so there an attack can be refused with "No contact with that target".

Tests: `test_wing_orders.gd` (rules), `test_wing_orders_flight.gd` (each order flown), `test_wing_commands.gd`.

## Saves

Worlds from before this are refused, with a message that says why; the file is left as it is. The format changes once for the
whole feature: format 23.

| Kept for | Where | Used from |
| --- | --- | --- |
| Ranks' short titles, wing commanders | `faction_ranks.short_title`, `object_crew.wing_commander` | Slice 1 |
| Merit, and what of it is since the last docking | `player_merit`, by player and faction name | Slice 2 |
| Who gives a stipend | `faction_payments.stipend_from_id` (0: the parent) | Slice 3 |
| Wings, their members, how long each led | `led_wings`, `led_wing_members` | Slice 4 |
| Orders, to the wing or to one pilot | `led_wing_orders` | Slice 6 |
| Missions offered, and their goals | `objectives`, as they are | Slice 7 |

`led_wing_orders` has a row for each order given, its kind by name; form up is what a wing does without any. `led_wing_members.led_seconds`
splits the leader's merit. A row with a negative `place` is no member: the leader, or one who led and left. A wing out flying goes on after a restart. Not settled:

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
