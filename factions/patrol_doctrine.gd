class_name PatrolDoctrine
extends Resource
## How many fighters a base keeps out on patrol, by where it is (owner, 2026-12-30). A
## FactionDoctrine has one for its stations and one for its capital ships; CommanderPatrol
## finds out which number applies.
##
## "Own" system: claimed by a faction of its side (System.claimed_by_id). Any other is
## neutral, somebody else's too. "By a gate": a jump gate or nav beacon in its zone is
## within FactionDoctrine.near_gate_distance.

@export var own_system_by_gate := 0
@export var own_system_remote := 0
@export var neutral_system_by_gate := 0
@export var neutral_system_remote := 0
## While its side remembers hostiles in its system, wherever it is, unless the number for
## peacetime is higher.
@export var under_threat := 0


func fighters(own_system: bool, by_gate: bool, threatened: bool) -> int:
	var peacetime := 0
	if own_system:
		peacetime = own_system_by_gate if by_gate else own_system_remote
	else:
		peacetime = neutral_system_by_gate if by_gate else neutral_system_remote
	return maxi(peacetime, under_threat) if threatened else peacetime
