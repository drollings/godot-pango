extends RefCounted

## Canonical ArcadeBot seed registry for legal bot plays (3 lives, no forced
## invulnerability). Single source shared by the determinism suite, the bot
## seed search driver and the gameplay calibration driver.

const SEED_MAP := {
	1: [800, 853],
	2: [900, 953],
	3: [1053, 1000],
	4: [1153, 1100],
	5: [1253, 1200],
	6: [1300, 1353],
	7: [1506, 1612],
	8: [1500, 1606],
	9: [1428, 1420],
	10: [1408, 1403],
	11: [1402, 1400],
	12: [1415, 1401],
	13: [2064],
	14: [2111],
}


## Deterministic search sequence: per-round base spaced by 53, then +k.
static func search_seed(round_num: int, k: int) -> int:
	return 1400 + (round_num - 1) * 53 + k


static func search_base(round_num: int) -> int:
	return 1400 + (round_num - 1) * 53
