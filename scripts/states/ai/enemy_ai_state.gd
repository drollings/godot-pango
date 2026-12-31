class_name EnemyAIState
extends State

## Polymorphic AI state base carrying per-state timing/hostility metadata
## queries so controllers never switch on state identity for those.


func time_left(_t: EnemyStateTiming) -> float:
	return 0.0


func is_hostile() -> bool:
	return false
