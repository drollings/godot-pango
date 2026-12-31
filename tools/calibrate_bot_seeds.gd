extends SceneTree

## Searches deterministic legal bot seeds for handcrafted rounds missing
## registry entries (and backup seeds) under the calibrated budget cap.
## Usage: --rounds=13,14 --budget=64 --band=0
## Prints RESULT lines: round, k, seed, cleared, time, lives, score.

const Bot := preload("res://tools/arcade_bot.gd")
const BotSeeds := preload("res://tools/bot_seeds.gd")
const Harness := preload("res://tools/test_harness.gd")


func _initialize() -> void:
	call_deferred("_run")


func _arg_value(name: String, fallback: String) -> String:
	for a in OS.get_cmdline_user_args():
		if str(a).begins_with("--" + name + "="):
			return str(a).substr(name.length() + 3)
	return fallback


func _play_wave(gm: Node, cfg: LevelConfig, bot_seed: int, max_seconds: float) -> Dictionary:
	gm.call("reset_game")
	gm.call("start_playing")
	gm.call("set_lives", 3)
	var scene := load("res://scenes/grid_board.tscn") as PackedScene
	var board := scene.instantiate() as GridBoard
	root.add_child(board)
	board.self_driven = false
	board.effects_enabled = false
	board.load_round(cfg)
	var bot = Bot.new(bot_seed)
	bot.reset_for_wave()
	board.player.use_virtual_input = true
	var sim_s: float = 0.0
	while sim_s < max_seconds and not board.round_over and int(gm.get("lives")) > 0 and gm.get("game_state") != &"game_over":
		bot.drive(board, 1.0 / 60.0)
		board.advance_sim(1.0 / 60.0)
		sim_s += 1.0 / 60.0
	var out := {"cleared": board.round_over, "time": sim_s, "lives_left": int(gm.get("lives")), "score": int(gm.get("score"))}
	board.get_parent().remove_child(board)
	board.free()
	return out


func _run() -> void:
	var h := Harness.new()
	h.backup_user_files()
	var gm: Node = root.get_node_or_null("GameManager")
	var rounds_arg: String = _arg_value("rounds", "13,14")
	var budget: int = int(_arg_value("budget", "64"))
	var band: int = int(_arg_value("band", "0"))
	var wanted: int = int(_arg_value("wanted", "2"))
	for part in rounds_arg.split(","):
		var rn: int = int(part)
		var cfg: LevelConfig = LevelCatalog.get_round_config(rn)
		var cap: float = minf(200.0, cfg.par_time_seconds * 2.0)
		var found: int = 0
		for k in range(budget):
			if found >= wanted:
				break
			var seed: int = BotSeeds.search_seed(rn, band * 100000 + k)
			var res: Dictionary = _play_wave(gm, cfg, seed, cap)
			if bool(res["cleared"]):
				found += 1
				print("RESULT round=%d k=%d seed=%d cleared=true time=%.1f lives=%d score=%d" % [rn, band * 100000 + k, seed, float(res["time"]), int(res["lives_left"]), int(res["score"])])
		print("ROUND_DONE round=%d found=%d bedget=%d band=%d" % [rn, found, budget, band])
	h.restore_user_files()
	quit(0)
