extends Area2D

const AudioManagerScript = preload("res://autoload/AudioManager.gd")
const CombatFeedbackScript = preload("res://autoload/CombatFeedback.gd")
const HIT_FLASH_SHADER: Shader = preload("res://shaders/hit_flash.gdshader")
const AUDIO_MANAGER_NODE_NAME: String = "AudioManager"
const COMBAT_FEEDBACK_NODE_NAME: String = "CombatFeedback"

signal damaged(amount: int, remaining_hp: int, enemy_position: Vector2)
signal died(xp_value: int, enemy_position: Vector2)

@export var max_hp: int = 20
@export var xp_value: int = 10
@export var visual_node: CanvasItem = null
@export_range(0.02, 0.4, 0.01) var hit_flash_duration: float = 0.08
@export var hit_flash_color: Color = Color(1.0, 1.0, 1.0, 1.0)

var hp: int = 0

var _is_dead: bool = false
var _base_modulate: Color = Color(1.0, 1.0, 1.0, 1.0)
var _flash_material: ShaderMaterial = null
var _flash_tween: Tween = null
var _audio_manager: AudioManagerScript = null
var _combat_feedback: CombatFeedbackScript = null


func _ready() -> void:
	if hp <= 0:
		hp = maxi(max_hp, 1)
	_is_dead = false
	_resolve_visual_node()
	_setup_hit_flash_material()


func _exit_tree() -> void:
	_reset_hit_flash()
	_audio_manager = null
	_combat_feedback = null


func take_damage(amount: int, hit_position: Vector2 = Vector2.INF) -> void:
	if amount <= 0 or _is_dead or is_queued_for_deletion():
		return

	hp = maxi(hp - amount, 0)
	var impact_position: Vector2 = hit_position if hit_position.is_finite() else global_position

	if hp <= 0:
		_is_dead = true
		_reset_hit_flash()
		died.emit(xp_value, global_position)
		queue_free()
		return

	_play_hit_flash()

	var audio_manager: AudioManagerScript = _get_audio_manager()
	if audio_manager != null:
		audio_manager.play_sfx(AudioManagerScript.SFX_HIT)

	var combat_feedback: CombatFeedbackScript = _get_combat_feedback()
	if combat_feedback != null:
		combat_feedback.play_hit_impact(impact_position)

	damaged.emit(amount, hp, impact_position)


func reset_for_reuse() -> void:
	_is_dead = false
	hp = maxi(max_hp, 1)
	_reset_hit_flash()


func _resolve_visual_node() -> void:
	if not is_instance_valid(visual_node):
		var color_rect: Node = get_node_or_null("ColorRect")
		if is_instance_valid(color_rect) and color_rect is CanvasItem:
			visual_node = color_rect as CanvasItem
		else:
			var sprite: Node = get_node_or_null("Sprite2D")
			if is_instance_valid(sprite) and sprite is CanvasItem:
				visual_node = sprite as CanvasItem
			else:
				var animated_sprite: Node = get_node_or_null("AnimatedSprite2D")
				if is_instance_valid(animated_sprite) and animated_sprite is CanvasItem:
					visual_node = animated_sprite as CanvasItem

	if is_instance_valid(visual_node):
		_base_modulate = visual_node.modulate
	else:
		push_warning("Enemy: No visual CanvasItem node found (expected ColorRect, Sprite2D, or visual_node export); hit-flash disabled.")


func _setup_hit_flash_material() -> void:
	if not is_instance_valid(visual_node):
		return

	if visual_node.material == null:
		var mat: ShaderMaterial = ShaderMaterial.new()
		mat.shader = HIT_FLASH_SHADER
		mat.set_shader_parameter(&"flash_color", hit_flash_color)
		mat.set_shader_parameter(&"flash_amount", 0.0)
		visual_node.material = mat
		_flash_material = mat
	elif visual_node.material is ShaderMaterial:
		var existing: ShaderMaterial = visual_node.material as ShaderMaterial
		if existing.shader == HIT_FLASH_SHADER:
			var unique_mat: ShaderMaterial = existing.duplicate() as ShaderMaterial
			if unique_mat != null:
				unique_mat.set_shader_parameter(&"flash_color", hit_flash_color)
				unique_mat.set_shader_parameter(&"flash_amount", 0.0)
				visual_node.material = unique_mat
				_flash_material = unique_mat


func _play_hit_flash() -> void:
	if not is_inside_tree() or not is_instance_valid(visual_node):
		return

	var combat_feedback: CombatFeedbackScript = _get_combat_feedback()
	if combat_feedback != null and not combat_feedback.is_hit_flash_enabled():
		return

	if _flash_tween != null and _flash_tween.is_valid():
		_flash_tween.kill()
	_flash_tween = null

	var duration: float = maxf(hit_flash_duration, 0.02)
	if _flash_material != null:
		_flash_material.set_shader_parameter(&"flash_color", hit_flash_color)
		_flash_material.set_shader_parameter(&"flash_amount", 1.0)
		_flash_tween = create_tween()
		_flash_tween.tween_method(_set_flash_amount, 1.0, 0.0, duration)
	else:
		visual_node.modulate = Color(2.0, 2.0, 2.0, _base_modulate.a)
		_flash_tween = create_tween()
		_flash_tween.tween_property(visual_node, "modulate", _base_modulate, duration)


func _set_flash_amount(value: float) -> void:
	if _flash_material != null:
		_flash_material.set_shader_parameter(&"flash_amount", clampf(value, 0.0, 1.0))


func _reset_hit_flash() -> void:
	if _flash_tween != null and _flash_tween.is_valid():
		_flash_tween.kill()
	_flash_tween = null

	if _flash_material != null:
		_flash_material.set_shader_parameter(&"flash_amount", 0.0)
	if is_instance_valid(visual_node):
		visual_node.modulate = _base_modulate


func _get_audio_manager() -> AudioManagerScript:
	if is_instance_valid(_audio_manager):
		return _audio_manager
	var tree: SceneTree = get_tree()
	if tree == null or tree.root == null:
		return null
	var audio_node: Node = tree.root.get_node_or_null(AUDIO_MANAGER_NODE_NAME)
	if is_instance_valid(audio_node) and audio_node is AudioManagerScript:
		_audio_manager = audio_node as AudioManagerScript
		return _audio_manager
	return null


func _get_combat_feedback() -> CombatFeedbackScript:
	if is_instance_valid(_combat_feedback):
		return _combat_feedback
	var tree: SceneTree = get_tree()
	if tree == null or tree.root == null:
		return null
	var feedback_node: Node = tree.root.get_node_or_null(COMBAT_FEEDBACK_NODE_NAME)
	if is_instance_valid(feedback_node) and feedback_node is CombatFeedbackScript:
		_combat_feedback = feedback_node as CombatFeedbackScript
		return _combat_feedback
	return null
