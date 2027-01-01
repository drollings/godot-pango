class_name BlockCatalog
extends RefCounted

## Instance registry of block-kind capabilities. The shared default is
## immutable; isolated with_builtins() copies accept extension specs.

const BLOCK_SCENE := preload("res://scenes/block.tscn")
const RESERVED_CHARS: Array[String] = ["#", "W", ".", "P", "E"]

var _specs_by_kind: Dictionary = {}
var _spec_by_char: Dictionary = {}
var _ordered_kinds: Array[int] = []
var _shared_default: bool = false

static var _shared: BlockCatalog = null


static func for_config(cfg: LevelConfig) -> BlockCatalog:
	if cfg != null and cfg.block_catalog != null:
		return cfg.block_catalog
	return shared()


static func shared() -> BlockCatalog:
	if _shared == null:
		_shared = BlockCatalog.new()
		_shared._shared_default = true
		_shared._build_builtin_specs()
	return _shared


static func with_builtins() -> BlockCatalog:
	var catalog := BlockCatalog.new()
	catalog._build_builtin_specs()
	return catalog


func _build_builtin_specs() -> void:
	_register_unchecked(
		(
			BlockSpec
			. new(
				Block.Kind.BLOCK,
				["X", "B"],
				true,
				true,
				true,
				true,
				true,
				true,
				true,
				false,
				BlockSpec.CountClass.STANDARD,
				true,
				-1,
				BlockSpec.ImpactClass.STANDARD,
				true,
				2,
				"block",
				BLOCK_SCENE,
			)
		)
	)
	_register_unchecked(
		(
			BlockSpec
			. new(
				Block.Kind.DIAMOND,
				["D"],
				false,
				true,
				false,
				false,
				false,
				false,
				false,
				true,
				BlockSpec.CountClass.DIAMOND,
				false,
				GameTuning.MAX_DIAMOND_BLOCKS_PER_LEVEL,
				BlockSpec.ImpactClass.DIAMOND,
				false,
				3,
				"diamond_block",
				BLOCK_SCENE,
			)
		)
	)


func _register_unchecked(spec: BlockSpec) -> void:
	_specs_by_kind[spec.kind] = spec
	for ch in spec.legend_chars:
		_spec_by_char[ch] = spec
	_ordered_kinds.append(spec.kind)


func register_spec(spec: BlockSpec) -> bool:
	if _shared_default or spec == null:
		return false
	if spec.kind == 0 or _specs_by_kind.has(spec.kind):
		return false
	if spec.legend_chars.is_empty():
		return false
	for ch in spec.legend_chars:
		if ch.length() != 1 or RESERVED_CHARS.has(ch) or _spec_by_char.has(ch):
			return false
	if spec.max_per_level == 0:
		return false
	if spec.sprite_name.is_empty():
		spec.sprite_name = "block"
	if spec.scene == null:
		spec.scene = BLOCK_SCENE
	_register_unchecked(spec)
	return true


func spec_for_kind(kind: int) -> BlockSpec:
	if not _specs_by_kind.has(kind):
		return null
	return _specs_by_kind[kind] as BlockSpec


func spec_for_char(ch: String) -> BlockSpec:
	if not _spec_by_char.has(ch):
		return null
	return _spec_by_char[ch] as BlockSpec


func all_legend_chars() -> Array[String]:
	var out: Array[String] = []
	for ch in _spec_by_char.keys():
		out.append(String(ch))
	return out
