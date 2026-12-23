# NPC cargo runs

How a space station's NPC pilots carry goods to and from other stations in the station's own shuttles. GitLab issue
#63, planned in 7 slices; slice 1, one run within one star system, is built. The code is in `ai/` (`cargo_run.gd`,
`tasks/cargo/`, `trees/cargo_run.tres`), and everything runs on the server.

Not built yet:

- slice 2: a commander picks runs by profit, and buys lost shuttles again;
- slice 3: runs through hyperspace;
- slice 4: a long-distance autopilot;
- slice 5: running from threats;
- slice 6: freighters, which dock as capital ships;
- slice 7: escorts (`npc_escorts.md`; a commander sends none yet).

## Trying one

On the host's console (the ` key, with `--testserver`):

```
npc_cargo Ganymede Callisto foodstuffs 300
npc_cargo Europa Ganymede foodstuffs 200 fetch
```

The first sells 300 foodstuffs from Ganymede's station at Callisto's. The second sends Europa's shuttle to buy at
Ganymede and bring them home. A station's name may be shortened to its beginning, and `b5:` left off the good. The
command says why when it refuses. In the Testbox the stations are 80 to 120 km apart, so a run takes about a quarter
of an hour. The server's log has a line for each step.

## A run

A run is a CARGO_RUN objective assigned to one pilot. Its `step` says what the shuttle does at the next dock:

| Step | Where | What |
| --- | --- | --- |
| BUY | `from_id` | Loads the station's own goods at home, or buys elsewhere |
| SELL | `to_id` | Sells elsewhere, or unloads at home |
| HOME | the pilot's station | Puts anything unsold back in store; the order ends |

- **Aboard**, `WorkCargoRun` (`ai/roles/crew.tres`) does the step on the shuttle's record in the hangar, then the
  pilot launches in that same shuttle. The first launch picks it: the station's own, stored, not private, with the
  most room.
- **In flight**, `ai/trees/cargo_run.tres`: straight out of the bay (`LeaveBay`), to within 3 km of the way in to the next
  station's bay, and no further while its hangar is full (`FlyNearStation`), then the same docking tree as a DOCK order (`ai/trees/dock.tres`).
- **Money.** The home station's operating fund pays and is paid, not the pilot. Its own goods cost it nothing at home.
  A small ship pays no docking fee anywhere, so neither does a shuttle.
- **Saves.** The trade and the step change in one call, and all progress is in the order's parameters. So a save never
  has one without the other, and a run goes on after a restart. The save format did not change.

## When something goes wrong

| What | Then |
| --- | --- |
| Price past the order's limit, stock out, market full, fund short, hold part full | Trades what it can; with nothing loaded it goes home |
| The other station destroyed, hostile, or refuses it | Goes home; the goods go back in store |
| No room or no bay there for 10 minutes | Goes home. For home itself it waits on |
| Home destroyed | Docks at the other station; the goods stay in the shuttle |
| The shuttle destroyed | The order ends; its cargo is lost, or partly dumped (`dumped_cargo.md`) |
| Someone else took the shuttle | Before loading, the pilot takes another; after, the order ends |

An order ends COMPLETED if anything was delivered, else CANCELLED. `spent`, `earned` and `sold` in its parameters say
how it went.

## Traps

- A bay's node is where ships are put when they launch: keep it in its box, at the opening. The trade station's sat at
  the station's centre, so ships came out inside the hull (`test_trade_station.gd`).
- For a tick after docking the old character's tree still runs, on a ship queued for deletion. A task that changes an
  order must check that: a cargo run turned back there.
- Asking renews a clearance. `DockIn` does it once, at the start of the slow way in: a shuttle takes longer than one
  clearance to line up and go in.
- `AiPilot` plans its run up to a bay on the ship's side jets when they are weaker than its brakes. On brakes alone the
  shuttle came in too fast to bend its path, and circled the approach point for good. A Starfury takes about 10 s
  longer to line up for it.
- Measure nearness to a station's bay, not its middle: at Babylon 5 they are 3.9 km apart.

## For slice 2

- `CargoRun.free_pilot` and `CargoRun.assign` are all a commander needs. `limits` (`buy_limit`, `sell_floor`, credits
  a unit) protect a run from prices that move while it flies.
- A station's own faction's pilots are listed first and take its patrols, so cargo runs may find only the others free,
  and a patrol may find none. Decide who is kept for cargo.
- A pilot can be left behind: at the other station when someone takes the shuttle there, or in space when home and
  the other station are both gone. Nothing sends them home, and they can't be given another run.
- A shuttle stored at another station gives up its place in its home hangar meanwhile. `HangarUpkeep` doesn't replace
  one lost on the way back.
