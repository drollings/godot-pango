class_name AppPorts
extends RefCounted

## Composition bundle of the six typed role ports. Built once per
## composition root via for_tree(); legacy test doubles adapt through
## LegacyGameServicesPorts.wrap().

var run: RunStatePort = null
var settings: SettingsPort = null
var audio: AudioPort = null
var effects: EffectsPort = null
var graphics: GraphicsPort = null
var log_port: LogPort = null


static func for_tree(tree: SceneTree) -> AppPorts:
	var ports := AppPorts.new()
	if tree == null or tree.root == null:
		return ports
	var manager: Node = tree.root.get_node_or_null("GameManager")
	var sound: Node = tree.root.get_node_or_null("SoundManager")
	var effects_node: Node = tree.root.get_node_or_null("EffectManager")
	var graphics_node: Node = tree.root.get_node_or_null("GraphicsSettings")
	var svg_node: Node = tree.root.get_node_or_null("SvgManager")
	var audio_port := SoundManagerAudioPort.new(sound as SoundManagerAudioPort.SoundScript, manager as SoundManagerAudioPort.ManagerScript)
	ports.audio = audio_port
	ports.run = GameManagerRunPort.new(manager as GameManagerRunPort.ManagerScript)
	ports.settings = GameManagerSettingsPort.new(manager as GameManagerSettingsPort.ManagerScript, audio_port)
	ports.effects = EffectManagerEffectsPort.new(effects_node as EffectManagerEffectsPort.EffectsScript)
	ports.graphics = GraphicsPlatformPort.new(graphics_node as GraphicsPlatformPort.GraphicsScript, svg_node as GraphicsPlatformPort.SvgScript)
	ports.log_port = DLogLogPort.new(manager as DLogLogPort.ManagerScript)
	return ports
