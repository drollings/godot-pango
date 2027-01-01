class_name Utils
extends RefCounted

## Shared deterministic helpers (single implementations, reused everywhere).


## In-place Fisher-Yates shuffle with the caller's seeded RNG.
## Draw order (descending i, randi_range(0, i)) is contractual: layout and
## spawn generation hashes depend on it.
static func shuffle(rng: RandomNumberGenerator, arr: Array) -> void:
	for i in range(arr.size() - 1, 0, -1):
		var j: int = rng.randi_range(0, i)
		var tmp: Variant = arr[i]
		arr[i] = arr[j]
		arr[j] = tmp


## Ring scan: cells in expanding Chebyshev rings (r ascending, then dy, then
## dx), returning the first cell where pure `predicate` returns true, or the
## fallback when no ring up to max_r matches. `predicate` must not mutate scan
## inputs; skipping already-visited interior cells preserves first-match order.
static func ring_scan(origin: Vector2i, max_r: int, fallback: Vector2i, predicate: Callable) -> Vector2i:
	for r in range(0, max_r):
		for dy in range(-r, r + 1):
			for dx in range(-r, r + 1):
				if r > 0 and absi(dx) < r and absi(dy) < r:
					continue
				var c := origin + Vector2i(dx, dy)
				if predicate.call(c):
					return c
	return fallback
