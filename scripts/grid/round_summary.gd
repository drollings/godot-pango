class_name RoundSummary
extends RefCounted

## Typed summary of one cleared round. Dictionary serialization happens only at
## persistence/UI/telemetry boundaries for backward-compatible payload keys.

var round_number: int = 1
var round_name: String = ""
var round_time: float = 0.0
var enemies_crushed: int = 0
var quota: int = 0
var crush_points: int = 0
var shatter_points: int = 0
var diamond_points: int = 0
var diamond_bonuses: int = 0
var best_chain: int = 0
var blocks_shattered: int = 0
var clear_bonus: int = 0
var time_bonus: int = 0
var total_bonus: int = 0
var score_before_bonus: int = 0
var score_after_bonus: int = 0


func to_dictionary() -> Dictionary:
	return {
		"round": round_number,
		"round_name": round_name,
		"round_time": round_time,
		"enemies_crushed": enemies_crushed,
		"quota": quota,
		"crush_points": crush_points,
		"shatter_points": shatter_points,
		"diamond_points": diamond_points,
		"diamond_bonuses": diamond_bonuses,
		"best_chain": best_chain,
		"blocks_shattered": blocks_shattered,
		"clear_bonus": clear_bonus,
		"time_bonus": time_bonus,
		"total_bonus": total_bonus,
		"score_before_bonus": score_before_bonus,
		"score_after_bonus": score_after_bonus,
	}


static func from_dictionary(d: Dictionary) -> RoundSummary:
	var s := RoundSummary.new()
	s.round_number = int(d.get("round", 1))
	s.round_name = String(d.get("round_name", ""))
	s.round_time = float(d.get("round_time", 0.0))
	s.enemies_crushed = int(d.get("enemies_crushed", 0))
	s.quota = int(d.get("quota", 0))
	s.crush_points = int(d.get("crush_points", 0))
	s.shatter_points = int(d.get("shatter_points", 0))
	s.diamond_points = int(d.get("diamond_points", 0))
	s.diamond_bonuses = int(d.get("diamond_bonuses", 0))
	s.best_chain = int(d.get("best_chain", 0))
	s.blocks_shattered = int(d.get("blocks_shattered", 0))
	s.clear_bonus = int(d.get("clear_bonus", 0))
	s.time_bonus = int(d.get("time_bonus", 0))
	s.total_bonus = int(d.get("total_bonus", 0))
	s.score_before_bonus = int(d.get("score_before_bonus", 0))
	s.score_after_bonus = int(d.get("score_after_bonus", 0))
	return s
