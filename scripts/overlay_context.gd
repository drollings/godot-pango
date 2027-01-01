class_name OverlayContext
extends RefCounted

## Data handed to an overlay before it enters the tree: typed round summary and
## the preflighted next round config (if any).

var summary: RoundSummary = null
var next_config: LevelConfig = null


func _init(p_summary: RoundSummary = null, p_next_config: LevelConfig = null) -> void:
	summary = RoundSummary.from_dictionary(p_summary.to_dictionary()) if p_summary != null else RoundSummary.new()
	next_config = p_next_config
