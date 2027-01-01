class_name BlockSpec
extends RefCounted

## Capability description for one block kind. Hot predicates read these
## fields directly (cached on each Block) with zero dictionary lookups.

enum CountClass { STANDARD, DIAMOND, OTHER }
enum ImpactClass { STANDARD, DIAMOND }

var kind: int = 0
var legend_chars: Array[String] = []
var scene: PackedScene = null
var sprite_name: String = ""
var slow_pushable: bool = false
var kickable: bool = false
var crackable: bool = false
var enemy_diggable: bool = false
var enemy_chewable: bool = false
var respawn_clearable: bool = false
var hatch_capable: bool = false
var diamond_rule_member: bool = false
var count_class: int = CountClass.OTHER
var scales_durability: bool = false
var max_per_level: int = -1
var impact_class: int = ImpactClass.STANDARD
var counts_shatter_stat: bool = false
var legacy_tile_type: int = 0


func _init(
	p_kind: int = 0,
	p_legend_chars: Array = [],
	p_slow_pushable: bool = false,
	p_kickable: bool = false,
	p_crackable: bool = false,
	p_enemy_diggable: bool = false,
	p_enemy_chewable: bool = false,
	p_respawn_clearable: bool = false,
	p_hatch_capable: bool = false,
	p_diamond_rule_member: bool = false,
	p_count_class: int = CountClass.OTHER,
	p_scales_durability: bool = false,
	p_max_per_level: int = -1,
	p_impact_class: int = ImpactClass.STANDARD,
	p_counts_shatter_stat: bool = false,
	p_legacy_tile_type: int = 0,
	p_sprite_name: String = "",
	p_scene: PackedScene = null,
) -> void:
	kind = p_kind
	for ch in p_legend_chars:
		legend_chars.append(String(ch))
	slow_pushable = p_slow_pushable
	kickable = p_kickable
	crackable = p_crackable
	enemy_diggable = p_enemy_diggable
	enemy_chewable = p_enemy_chewable
	respawn_clearable = p_respawn_clearable
	hatch_capable = p_hatch_capable
	diamond_rule_member = p_diamond_rule_member
	count_class = p_count_class
	scales_durability = p_scales_durability
	max_per_level = p_max_per_level
	impact_class = p_impact_class
	counts_shatter_stat = p_counts_shatter_stat
	legacy_tile_type = p_legacy_tile_type
	sprite_name = p_sprite_name
	scene = p_scene
