class_name EnemyStateTiming
extends RefCounted

## Reused plain timing view handed to EnemyAIState.time_left queries.

var elapsed: float = 0.0
var telegraph_total: float = 0.0
var patrol_duration: float = 0.0
var chase_duration_total: float = 0.0
var stun_duration_total: float = 0.0
