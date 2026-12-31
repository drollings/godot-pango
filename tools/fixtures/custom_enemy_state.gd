extends EnemyAIState

## Test fixture: custom registry state with its own duration/hostility.

var custom_duration: float = 3.0


func time_left(t: EnemyStateTiming) -> float:
	return maxf(0.0, custom_duration - t.elapsed)


func is_hostile() -> bool:
	return true
