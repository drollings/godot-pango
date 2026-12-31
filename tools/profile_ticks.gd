extends SceneTree

## Tick-time probe: round-1 board, warmup, then 7200 fixed ticks timed.
## The idle player is kept invulnerable so ticks measure active simulation
## (hatching/chasing bees) rather than the death/respawn branch.
## Run: godot --headless --path . --script res://tools/profile_ticks.gd


func _initialize() -> void:
	call_deferred("_run")


func _run() -> void:
	var scene := load("res://scenes/grid_board.tscn") as PackedScene
	var b := scene.instantiate() as GridBoard
	root.add_child(b)
	b.self_driven = false
	b.effects_enabled = false
	b.profile_enabled = true
	b.load_round(LevelCatalog.get_round_config(1))
	if b.player != null:
		b.player.invuln_timer = 100000.0
	b.step_ticks(1200)
	var t0 := Time.get_ticks_usec()
	var n := 7200
	for i in range(n):
		if i % 120 == 0 and b.player != null:
			b.player.invuln_timer = 100000.0
		b.step_ticks(1)
	var elapsed := Time.get_ticks_usec() - t0
	print("PROFILE ticks=%d total_usec=%d us_per_tick=%.1f board_last_tick_usec=%d bfs_recomputes=%d" % [n, elapsed, float(elapsed) / float(n), int(b.get_debug_stats()["last_tick_usec"]), int(b.get_debug_stats()["bfs_recompute_count"])])
	b.get_parent().remove_child(b)
	b.free()
	quit(0)
