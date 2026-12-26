extends Resource

class_name FactionDoctrine
## How a faction's commanders behave (server only; not sent to clients).

## Fighters a commander wants out on patrol at no threat (CommanderPatrol).
@export var minimum_patrol_fighters: int = 0
## Fighters a commander keeps on patrol in hyperspace, out along each tachyon
## beam from its system's beacon and back (HyperspacePatrol); 0 for none.
@export var hyperspace_patrol: int = 0
## The most fighters a commander sends to help another of its side's systems
## whose own are outnumbered (CommanderReinforce); 0 sends none.
@export var reinforce_fighters: int = 0
## The most fighters a station's commander sends with each of its cargo shuttles
## while its side remembers hostiles in the system (CommanderEscort); 0 sends none.
@export var escort_fighters: int = 0
## Fighters a carrier in hyperspace sends to raid a cargo ship on the beam
## (CommanderRaid); 0 never raids.
@export var raid_fighters: int = 0
## The least time between two raids, of all the faction's carriers together, seconds.
@export var raid_every_seconds: float = 1800.0
## How long into a new world its first raid may start, seconds (owner, 2026-12-25).
@export var first_raid_seconds: float = 600.0
## Extra fighters wanted per unit of threat (ThreatAssessment).
@export var fighters_per_threat: int = 0
## How far from their ship a commander's patrol flies, and fighters within it
## count as out, in metres. Hostile contacts remembered within it draw
## intercepts (CommanderIntercept).
@export var patrol_radius: float = 20000.0
## Fighters a commander sends to intercept each hostile contact; 0 sends none.
@export var fighters_per_contact: int = 0
@export var retreat_when_hull_percent: float = 0
## The farthest its NPCs engage a hostile on their own, in metres from their
## own ship: an NPC pilot takes an intercept only when the contact's last known
## position is this close (CrewOrders.can_do), and breaks off a patrol for it.
## Farther ones are left to players or to an order given outright.
@export var intercept_range: float = 5000
