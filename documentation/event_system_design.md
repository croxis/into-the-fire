# Story events: design proposal

Status: approved by the owner on 2026-12-30; the signals (#120) and the shared score with its war steps (#121) are built, and scores can change during play (#122). Issues #120-#129 (Groundwork).

Goal: a second Sandbox with the same starting situation, where events from the series start from triggers in the
world, can end differently than on the show, and leave marks that change later events and the simulation.

## Recommendation

1. **Build a small event layer of our own.** No Godot addon found does most of this (see Addons).
2. **An event is data**: a trigger, a cast of ships, stages and outcomes, written as a plain text file that needs neither
   Godot nor programming (Writing events). X4's Mission Director works on the same model.
3. **Events say what should happen; existing systems do it.** An event asks for "a Vorlon fleet at Babylon 5". Arrivals
   bring it, objectives order it, LimboAI flies it.
4. **Do the groundwork first.** Four pieces are useful without any event, and need no new factions or models.

## Decided

### Standing and war (owner, 2026-12-30)

War comes from the score alone, in steps. There is no separate declared state. Each pair of factions **shares one
score**, so both are always on the same step.

| Standing | What it means |
| --- | --- |
| 0 | Fully neutral |
| -10 or lower | Attacks that faction's ships in systems it controls, never in neutral space or another faction's systems |
| -20 or lower | Border skirmishes too, where the two share a border |
| -30 or lower | Full war, everywhere |

Built (#121): `documentation/factions.md`, Hostility and relations. Raids into another system are still to come.

What follows from it:

- Whether two factions fight now depends on **where they are**, so `Hostility` needs the system as well as the sides.
  About 30 places in the game ask it today.
- A scenario already says who controls a system (`claimed_systems`). Ran is claimed by nobody, so at -10 nobody is
  attacked around Babylon 5. Hyperspace counts as neutral.
- Two factions **share a border** when a tachyon beam runs directly between a system one controls and a system the
  other controls (owner). A neutral system between them, such as Ran, means no border. Borders move when a system
  changes hands.
- A **skirmish** (owner): both sides patrol the beam between them and attack each other on sight there, and small groups
  cross into the other side's border system to attack ships. The crossings, "raids" here, wait until the Narn and
  Centauri are in the game. NPCs cannot plan an attack in another system yet, and today's hyperspace patrols turn
  back after 50 km, so on a long beam two sides might never meet.
- Relations are stored one way per faction today (`Faction.relations`), and either side's can start a fight. That
  becomes one number per pair. A one-sided grudge can still be kept as a fact.
- Scenarios allow -10 to 10 today. The scale must go beyond -30.
- The Raiders' -10 must become -30 or lower in the scenarios **and in saved worlds** (a content migration), or they and
  Earth would stop fighting in hyperspace and Ran.

### What moves a score (owner, 2026-12-30)

- **Events.**
- **Everyday play**: destroying ships, trading and finishing missions. Each player can move a pair's score by at most 1
  point per hour of game time, up or down. Shooting back at an attacker never counts. NPCs following orders don't move
  scores, or fighting at -10 would feed itself up to full war.
- **Babylon 5's peace**: as long as the station exists, scores improve very slowly, **up to +20**, where the
  docking discount begins. Not for some, such as the Shadows and
  the Vorlons, nor for pairs an ongoing event has locked. Speed: 1 point every 4 hours of game time.
- Most pairs will sit near +20 on a long-running server, so an event meant to cause trouble there must cost over 30.
- **No drift.** A score stays where it was left; nothing pulls it back to a usual level.
- **Locked pairs** never move. The Raiders are locked as enemies of the Earth Alliance, the Centauri, the Narn, the Minbari
  and some others. Other factions can improve their standing with the Raiders.

### Docking and trade (owner, 2026-12-30)

- **Docking fees** follow the standing, not the prices of goods: the normal fee from 0 to +20, rising steadily from 0
  down to -10, and reduced past +20.
- The fee is **flat**: every visiting ship with a cargo hold pays the same at the same standing, whatever its size.
  It starts at 25 credits. It is 5 times that at -10 and half at +30. Small ships of the station's own side still dock
  free.
- A station refuses docking and trade exactly where its side would attack: from -10 in systems it controls, from -30
  everywhere. Babylon 5, in unclaimed Ran, stays open until full war.
- Fees need widening first. Today only capital ships with a cargo hold pay (25 credits), and they
  may dock only with their own side. So no foreign ship pays one yet.
- NPC traders must count the fee when they choose where to sell.

### Battles nobody sees (owner, 2026-12-30)

They are **real fights**. The event sets the size of the fleets so that the expected side usually wins, and players who
turn up change the result by fighting. Systems without a player are already simulated, in coarser steps.

- Every battle has a time limit. When it runs out, the attack has failed.
- "Usually" needs testing with real fleets, and depends on how well NPC pilots and capital ships fight.
- **Capturing a station**: it surrenders once its hull is down to a quarter, no defenders are left flying and attackers are
  still there. It then changes hands, damaged. NPC attackers must learn to hold fire in time. Later, a troop ship must
  also dock to finish the job. Nothing can change a station's owner in play yet.

### Timing (owner, 2026-12-30)

Events **never wait for players**. One starts on the clock, in game time, whoever is there. Babylon 5 may be hit with nobody
near, so every event needs an outcome for that. A dedicated server with nobody connected is paused, as today.

### How players hear of an event (owner, 2026-12-30)

- An **alert** to the factions concerned as it happens, saying only what they could really know.
- **Objectives** for those who can act on it.
- One **news line** to everyone once it is over.
- News lines are saved from the start, so a full ISN screen with past stories can be added later.

### For later: expelled from a faction (owner, 2026-12-30)

Recorded only, not part of this work. It needs the strategy layer, where factions get diplomatic and strategic objectives.

A character, player or NPC, who acts against their faction's objectives enough is thrown out. They choose between
founding their own faction, which starts at -10 with the one they left, and joining the Raiders.

## What Godot gives us

| Tool | Use it for | Limit |
| --- | --- | --- |
| Signals | "This just happened": docked, destroyed, arrived | Keep no history, so outcomes must also be recorded |
| `RegEx`, `String.similarity` | Reading event files, and suggesting what a mistyped word meant | |
| LimboAI | Flying and commanding the ships an event brings | Cannot be saved partway through a tree |
| `await` | Nothing here | A waiting function cannot be saved |

A message bus addon adds little over typed signals on one object.

LimboAI is the natural first thought, as we already have it. But a composite's current child is private C++, and a
task's status and wait time can be read but not set, so a "wait 5 minutes" would start again after every server restart.
Saving running trees is LimboAI's issue 2, open since 2023.

## The parts

```
Game systems --signals--> WorldHappenings --> StoryDirector --actions--> arrivals, objectives,
(docks, ships, gates)                          |        ^                 relations, effects
                                               v        |
                                          WorldState: facts + running events (saved)
```

### WorldHappenings (`Galaxy.happenings`)

One server-only object with typed signals: `ship_destroyed`, `ship_attacked`, `ship_docked`, `ship_launched`,
`ship_arrived`, `gate_opened`, `objective_closed`, `standing_changed`, `station_captured`. Built (#120, #122) but for the
last, which comes with its feature.

- A child of `Galaxy`, not an autoload: state belongs to a world, and tests build their own.
- It passes **IDs, not nodes**. A small ship's node is freed when it docks, but its `ship_id` lives on.

### Facts (`WorldState.facts`)

Named values kept with the world for good, such as `b5:gathering.outcome = "ambassador_lost"`. The director writes each
event's outcome by itself. Later events read facts, never another event's internals.

### StoryEvent (the definition)

| Field | Meaning |
| --- | --- |
| `id` | Permanent, such as `b5:soul_hunter`. Never renamed or reused |
| `trigger` | Conditions to start: time, a fact, a standing |
| `cast` | Named roles ("derelict", "second_hunter") and what fills each |
| `stages` | Each has actions on entry, and exits: a condition leading to another stage or an outcome |
| `outcomes` | Each has a name and its lasting actions |

This is what an event file is read into. Conditions and actions are **phrases**: one short GDScript each, reused by every
event (Writing events).

### StoryInstance (the running event)

Plain data in the save: event ID, stage, game time left in it, which ship ID fills each role and **what became of it**
(alive, docked, destroyed, left), and the effects it holds.

Keeping each role's fate makes conditions questions about the present ("is the derelict docked?") rather than moments to
catch. Signals only prompt a fresh look. An event can then never miss its moment, whether through a restart or because
something happened before the stage began.

### Effects

Temporary changes owned by an event: "alien ships avoid Babylon 5", "Raiders hunt closer to Ran", "this fleet may fire
on launched Earth ships". The affected system asks which effects apply. When the event ends in any way, its
effects go with it, so trade cannot stay broken by an event that went wrong.

## Your examples

### Soul Hunter

```
# Soul Hunter, season 1 episode 2
event b5:soul_hunter
start 20 to 30 minutes after b5:gathering ends

ship derelict is a b5:soul_hunter_ship of "Soul Hunters"
ship second_hunter is a b5:soul_hunter_ship of "Soul Hunters"

stage adrift
    bring derelict through "Babylon 5 Jump Gate" tumbling at 100 m/s toward "Babylon 5"
    alert "Babylon 5": "Unidentified ship out of control. Any available Starfury, respond."
    objective for "Earthforce": catch derelict
    when derelict docked -> aboard
    when derelict hits "Babylon 5" -> end impact
    when derelict destroyed -> end derelict_lost
    after 15 minutes -> end drifted_away

stage aboard
    while here, ships not of "Earth Alliance" avoid "Babylon 5"
    after 5 minutes -> hunter

stage hunter
    bring second_hunter through "Babylon 5 Jump Gate"
    order second_hunter to dock at "Babylon 5"
    when second_hunter docked -> talks
    when second_hunter destroyed -> end no_second_hunter
    after 15 minutes -> end no_second_hunter

stage talks
    after 5 minutes -> end resolved

ending resolved
    order derelict to leave
    order second_hunter to leave
    standing "Minbari Federation" with "Earth Alliance" +3
    news "Two Soul Hunter ships have left Babylon 5."

ending no_second_hunter
    standing "Minbari Federation" with "Earth Alliance" -3

ending impact
    damage "Babylon 5" by 40%
    news "Babylon 5 badly damaged in a collision."

ending derelict_lost
ending drifted_away
```

Players get first go at catching the derelict: Babylon 5's commander waits **30 seconds** before giving the job to an NPC
(owner). NPC pilots must therefore be able to do it too, and the derelict's speed has to be playtested so that the
commander has a good chance.

**Catching it (owner):** a Starfury matches its place, speed and spin and holds that for some seconds. The two then lock
together, the spin dies down, and the Starfury flies both to the dock. It is a feature of its own, useful for wrecks and
stranded ships too: flying as a pair must be smooth online, NPCs must learn to dock while towing, and the pair must be
allowed into a bay.

The last two outcomes are not in your description. The derelict can be shot, or miss the station.

### The Gathering

```
# The Gathering
event b5:gathering
start 0 minutes into the game

ship ambassador is a b5:vorlon_transport of "Vorlon Empire"
fleet warfleet is 4 b5:vorlon_cruiser of "Vorlon Empire"

stage ambassador_travels
    bring ambassador from "Vorlon Homeworld"
    order ambassador to dock at "Babylon 5"
    when ambassador docked -> fleet_travels
    when ambassador destroyed -> end ambassador_lost
    after 60 minutes -> end ambassador_lost

stage fleet_travels
    bring warfleet from "Vorlon Homeworld"
    order warfleet to hold near "Babylon 5"
    when warfleet arrives near "Babylon 5" -> fleet_watches
    after 60 minutes -> end fleet_never_came

stage fleet_watches
    alert "Earth Alliance": "Vorlon fleet at Babylon 5. All ships, hold your fire!"
    when "Earth Alliance" hits warfleet -> retribution
    after 2 minutes -> end peace

stage retribution
    while here, warfleet attacks launched ships of "Earth Alliance" near "Babylon 5"
    when no launched ships of "Earth Alliance" are near "Babylon 5" -> end vengeance
    after 10 minutes -> end vengeance

ending peace
    order warfleet to leave

ending vengeance
    order warfleet to leave
    news "Vorlon fleet destroys Earth fighters at Babylon 5."

ending ambassador_lost
    news "Vorlon ambassador lost on the way to Babylon 5."

ending fleet_never_came
```

What counts as an attack:

**Any hit** (owner). One hit on a Vorlon ship by an Earth Alliance ship, accident or not, and the fleet destroys every
launched Earth ship near Babylon 5, leaves the station alone, and goes. An alert should say so beforehand, as the Vorlons
arrive, since players get no second chance.

### What each example still needs

| Event | Exists today | Missing |
| --- | --- | --- |
| The Gathering | Arrivals through gates, travel and dock orders, saved ship IDs | Vorlons and their space; "stay 2 minutes, then leave"; noticing an attack by a side that isn't at war; hostility limited to launched ships |
| Midnight on the Firing Line | Raids on cargo, a standing per faction, changing it in play | Narn, Centauri, Ragesh 3; capturing a station; moving where raids happen |
| Soul Hunter | Arrivals, docking, trade | Drifting ships that arrive tumbling; matching and towing; collision damage; station damage and paid repair; trade avoidance; Minbari |

## Writing events (owner, 2026-12-30: text first, code later)

Goal (owner, 2026-12-30): other people can write events without an LLM or even Godot.

**Decided:** events are text files first. SafeGDScript events are added later, beside them, for what phrases cannot say.
Both use the same stages, saves and game systems, so the director must not assume that every event came from a text file.

**Two layers:**

1. **Event files**: plain text, one event each, made of phrases like those in the Soul Hunter above. Any text editor will
   do. Our own events are written the same way, so the format is proved by use.
2. **Phrases**: small GDScript classes that give the text its vocabulary. Each has its wording with blanks
   (`order {ship} to dock at {station}`), the check for each blank, and what it does. A mod that needs something new
   adds a phrase, and from then on every author can use it.

| Option | Without Godot | Safe to share | Notes |
| --- | --- | --- | --- |
| **Phrases in plain text** | Yes | Yes: it can only say what phrases allow | We own the wording and must keep old files working |
| Events in GDScript | Runs without the editor, but is programming | **No.** Godot itself cannot sandbox GDScript, so a file can do anything to the host's computer | Best kept for phrases |
| `.tres` resources | In practice needs the editor | **No**: they can carry scripts | Our scenarios use these |
| XML, as in X4 | Yes, with autocomplete from a schema | Yes | Long-winded, and unforgiving of a missing bracket |
| JSON or INI | Yes; Godot reads both | Yes | Easy for us, tiresome by hand: quotes, commas, nesting |
| Lua or SafeGDScript | Yes | Yes, once set up with care | Still programming, and a native addon to build for our engine (below) |

**Existing languages and addons** (checked 2026-12-30; none was built or run on our engine)

| Candidate | What it is | Fit |
| --- | --- | --- |
| [Godot Sandbox](https://github.com/libriscv/godot-sandbox), SafeGDScript | A GDScript dialect run in a sandbox with time limits; the host chooses which classes and methods it may use. BSD, active (December 2026) | The best way to let strangers write **code**. A native addon we would build for double precision (its build script allows for it). No way found to save a script waiting in `await` |
| [Lua GDExtension](https://github.com/gilzoide/lua-gdextension) | Lua 5.4, with a choice of which libraries and Godot classes each script gets. MIT, active (November 2026) | As above, in a language many modders know. Its build script stops at the Godot 4.7 API. Saving a waiting script needs an extra library; none found for 5.4 |
| [Gherkin](https://cucumber.io/docs/gherkin/reference/) (Given/When/Then), by [gogotte](https://github.com/corolla-johnson/gogotte) | A known language of phrases that programmers define, exactly our idea | Made for tests: steps run in order, with no branches, time limits or endings. The addon is for unit tests and needs Python |
| [DinoSource](https://github.com/JekSun97/DinoSource) | A language written in 4,000 lines of GDScript. MIT | Runs on our engine as it is, but it is one more programming language, known to few, and no safety claims found |
| Ink, Yarn Spinner | Dialogue languages for writers | Made for conversations. godot-ink needs .NET, and Yarn does not save its place in a script |

Nothing found is readable by a non-programmer, safe, saveable and built around waiting for things to happen. The
programming languages are safe or familiar, but an author must still program. What we would own is small, too: a list of
phrases and a reader, with no expressions, loops or functions.

**SafeGDScript later (owner).** For events that need their own logic, such as "forgive the first two hits unless they came
from one pilot". The host hands a script one object with the event functions, the only thing it can reach. Two traps: an
ordinary variable in a script is lost at a restart, so counters must be kept through that object, and a misspelled ship
name is valid code, so names must be checked when the script asks for them. It could also run phrases that people share.

**What other games teach**

- *I've Found Her* (its extracted missions): text blocks such as `ArrivalCue Arrived:"EAS_Monolith" Delay:"22"`. About 25
  cue words, with `and`, `or` and `Not`, carried its whole campaign. Its own files mix the spellings `EndOfDialog` and
  `EndOfDIalog`, so reading must not care about capitals.
- *X4*: XML cues, with schema files that give autocomplete in an editor. Egosoft warns not to rely on the absence of
  schema errors, so our checker must check meaning as well as form.
- *X3*: mission scripts had no editor of their own and were written as XML. How its in-game script editor compares
  was not established.

**What makes it usable without help**

- `--check-event FILE` on the ordinary game: every mistake at once, with its line and a suggestion.
- `--try-event FILE`: plays it on paper. "The derelict docks after 6 minutes" gives the stages and the ending, no game
  needed.
- The phrase list in the documentation is generated from the phrases, so it cannot fall behind.
- A console command reads the files again without a restart.

**Rules**

- Events run only on the server. A host drops a file in a folder, and players need nothing. An event with new ships
  still needs a mod everyone has. Event files must therefore stay out of the login content check.
- The text has no loops or arithmetic. Something that needs them is a phrase.
- Stage names are what saves hold. An event whose saved stage no longer exists ends as "abandoned", with a warning.
- Changing a phrase's wording breaks files, so the old wording keeps working.

**Tried 2026-12-30:** a throwaway reader of 127 lines of GDScript, run on our engine outside the game. It read the Soul
Hunter file above, dry-ran it to three endings, and reported every mistake planted in a broken file, such as `line 6: there
is no ship "derelikt". Did you mean "derelict"?`. The Gathering above was read and dry-run too. The suggestions need work:
with two mistakes on one line it pointed to the wrong phrase. Not tried: `and`/`or`, facts from other events, saving, or
doing anything in the game.

## Traps found in our code

- (Fixed by #121.) **Any standing below 0 is war today.** `Hostility.hostile` tests for less than 0 and an unset standing is 0, so
  "Minbari relations drop a little" would mean war with Earth at once. The steps under Decided replace this rule, and
  must be built before any event touches relations.
- (Fixed by #122.) **Relations are fixed after start.** Nothing sets them in play. They are saved, but clients only get them on joining,
  so a HUD would keep showing the old friend or foe.
- **Attacks on neutrals are only words.** `DamageLog.note` keeps who fired as data only when the sides are hostile. A
  Starfury firing on the Vorlons is just a line of text for the server's log, and nothing is told of it.
- **Docking, launching and gate openings have no signal.**
- **Ships are brought in three separate ways**: `WaveDirector` (through a gate, not saved), `ShipArrivals` (into
  hyperspace, timer saved), and the scenario itself.

## Groundwork, in order

Each piece is its own reviewable change. The first four need no new assets.

1. **Happenings.** Add the signals above and the attack record for neutrals. Existing direct calls can stay.
2. **Standings in play.** The steps under Decided, one shared score per pair, locked pairs, one function to change scores,
   and updates sent to clients. The largest of the four. Fees, everyday play and Babylon 5's peace can follow separately.
3. **Group arrivals.** One saved service: these ships, this faction, this gate, these orders, then leave. It must wait
   for a gate that is recharging. Waves can move onto it later.
4. **Story core.** Event file reader and checker, first phrases, facts, director, instances, saves (new tables, the next
   save format), console commands and the `--check-event` and `--try-event` tools. Proved with a throwaway event in
   Testbox from ships we have: a Hyperion visits Babylon 5 for 2 minutes and leaves, or is attacked.
5. **The second scenario**, with alerts and news lines.
6. **SafeGDScript events**, once authors want logic that phrases cannot say.
7. **Systems the episodes need**, when their factions and models exist: effects, towing, station damage and repair,
   station capture, skirmish raids, shipyards. Each is a feature for the plain Sandbox too.

Starts after 0.3.0 (owner). Issues: 1 is #120; 2 is #121 to #124; 3 is #125; 4 is #126 and #127; 5 is #128 and #129. The
rest have none yet.

## Two Sandboxes without two files

`sandbox.tres` is 895 lines and scenarios cannot share, so a copy would drift. Options:

- **A. A scenario based on another.** A short file: title, `based_on = b5:sandbox`, and its list of events.
- **B. A "Story events" checkbox** when hosting, stored in the save. No second scenario at all.
- **C. A full copy.** No code, but every change is made twice.

Chosen: **A** (owner). It keeps the two entries you described, and mods can use it too. Names to consider: "Sandbox" and
"Sandbox: Living History", or "Open Sandbox" and "Story Sandbox".

## Rules for every event

- Every stage has a time limit, and every role an answer to "what if it is destroyed?".
- It must work with no player involved. An empty dedicated server already pauses, so nothing is missed overnight.
- Waits count game time, never real time.
- No outcome should give players a reason to want failure. Guild Wars 2 had players begging others to lose an event.
- IDs of events and stages are permanent. Editing a stage's content is safe; removing one needs a content migration.
- Tools come with the core: list running events, start one, jump to a stage, skip a wait, and **say why an event
  hasn't started**. A unit test checks every event for dead ends and unknown names.
- No visual editor at first. Valve built one for its rule system and reported that it was never used. A form in a web page
  that writes the text file could come later.

The design doc's "god director" would later sit on top, choosing which event suits the moment. This layer only
runs them.

## Addons

Checked 2026-12-30 from their repositories. None was run on our engine. The first four are MIT.

| Addon | Fit | Why not |
| --- | --- | --- |
| [Quest Weaver](https://github.com/undomick/godot_nexus_quest_weaver) | About half | The closest: graph editor, branches, timers, debugger. But its Wait nodes never resume after a load, and restored timers fire their start output again, which could spawn a fleet twice. State lives in three autoloads. We would be maintaining a fork |
| [Godot State Charts](https://github.com/derkork/godot-statecharts) | About a third | Solid, and does save partway, remaining delays included. But it covers only stages; delays run on frame time, not our ticks; and a save is refused if any state was added, removed or renamed |
| [Questify](https://github.com/TheWalruzz/godot-questify) | About a third | Clean and small, but made of quest objectives, with no timers or actions seen |
| [GameSpice Logic](https://github.com/gamespice-platform/logic) | Close in idea | Data-driven with a clock we would control, but weeks old and called "not ready yet" by its author |
| Dialogic, Yarn Spinner, Dialogue Manager | Poor | Dialogue tools. Dialogue Manager may suit conversations later |

Fits are estimates. No storylet or event director addon for Godot turned up.

**What would change this:** if you want a graph editor above all, a Quest Weaver fork is the way. If stages turn out to
need nesting or running side by side, State Charts could replace our stage list and leave the rest as it is.

## Sources for the design

- [X4 Mission Director guide](https://wiki.egosoft.com/X%20Rebirth%20Wiki/Modding%20support/Mission%20Director%20Guide/):
  the closest model. State saved by name, delays, and missions stuck on dead ships.
- [Valve's rule database talk](https://cdn.fastly.steamstatic.com/apps/valve/2012/GDC2012_Ruskin_Elan_DynamicDialog.pdf):
  facts, and the unused visual editor.
- [Failbetter on narrative engineering](https://www.failbettergames.com/dont-poke-that-narrative-engineering-principles-part-1):
  one stage value per story, not a pile of flags.
- [Guild Wars 2's losing event](https://pcgamer.com/guild-wars-2-players-cant-stop-winning-a-group-event-they-desperately-want-to-lose).
- [LimboAI issue 2](https://github.com/limbonaut/limboai/issues/2): saving running trees.

## Smaller decisions (confirmed by the owner, 2026-12-30)

1. Docking fee: 125 credits at -10 and about half past +30. A station's own side's small ships dock free.
2. Babylon 5's peace: 1 point every 4 hours of game time.
3. A battle that runs out of time counts as the attack failing.
4. The second Sandbox is a scenario based on the first (option A). Its name is still to be chosen.
5. The work starts after 0.3.0.
