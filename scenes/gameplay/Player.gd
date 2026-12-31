extends Area2D

const RunStateScript = preload("res://scripts/core/RunState.gd")
const AudioManagerScript = preload("res://autoload/AudioManager.gd")
const CombatFeedbackScript = preload("res://autoload/CombatFeedback.gd")
const HIT_FLASH_SHADER: Shader = preload("res://shaders/hit_flash.gdshader")
const RUN_STATE_NODE_NAME: String = "RunState"
const AUDIO_MANAGER_NODE_NAME: String = "AudioManager"
const COMBAT_FEEDBACK_NODE_NAME: String = "CombatFeedback"

signal damaged(amount: int, current_hp: int, max_hp: int)
signal health_changed(current_hp: int, max_hp: int)
signal died()

@export var bullet_scene: PackedScene
@export var fire_interval: float = 0.3
@export var fire_rate_bonus_per_level: float = 0.15
@export var min_fire_interval: float = 0.08
@export var base_max_hp: int = 100
@export var side_margin: float = 50.0
@export var touch_y_offset: float = 140.0 # Reserved for future vertical touch offset
@export var visual_node: CanvasItem = null
@export_range(0.02, 0.4, 0.01) var hit_flash_duration: float = 0.1
@export var hit_flash_color: Color = Color(1.0, 0.85, 0.85, 1.0)

@onready var shoot_timer: Timer = get_node_or_null("ShootTimer") as Timer
@onready var muzzle: Marker2D = get_node_or_null("Muzzle") as Marker2D

var max_hp: int = 100
var current_hp: int = 100

var _is_dragging: bool = false
var _screen_width: float = 1080.0
var _damage_bonus: int = 0
var _fire_rate_level: int = 0
var _max_hp_bonus: int = 0
var _run_state: RunStateScript = null
var _audio_manager: AudioManagerScript = null
var _combat_feedback: CombatFeedbackScript = null
var _base_modulate: Color = Color(1.0, 1.0, 1.0, 1.0)
var _flash_material: ShaderMaterial = null
var _flash_tween: Tween = null

func _ready() -> void:
	_screen_width = get_viewport_rect().size.x
	max_hp = maxi(base_max_hp, 1)
	current_hp = max_hp

	if bullet_scene == null:
		bullet_scene = load("res://scenes/gameplay/Bullet.tscn") as PackedScene

	_setup_shoot_timer()

	if muzzle == null:
		push_warning("Player: Muzzle node not found. Falling back to Player position.")

	_resolve_visual_node()
	_setup_hit_flash_material()
	_connect_run_state()
	_apply_run_state_modifiers(true)

func _exit_tree() -> void:
	_reset_hit_flash()
	if is_instance_valid(_run_state) and _run_state.stats_updated.is_connected(_on_run_state_stats_updated):
		_run_state.stats_updated.disconnect(_on_run_state_stats_updated)
	_run_state = null
	_audio_manager = null
	_combat_feedback = null

func get_effective_fire_interval() -> float:
	var clamped_min: float = maxf(min_fire_interval, 0.05)
	var base_interval: float = maxf(fire_interval, clamped_min)
	var rate_multiplier: float = 1.0 + float(maxi(_fire_rate_level, 0)) * maxf(fire_rate_bonus_per_level, 0.0)
	return maxf(base_interval / rate_multiplier, clamped_min)

func get_damage_bonus() -> int:
	return _damage_bonus

func take_damage(amount: int) -> void:
	if amount <= 0 or current_hp <= 0:
		return

	current_hp = maxi(current_hp - amount, 0)

	var audio_manager: AudioManagerScript = _get_audio_manager()
	if audio_manager != null:
		audio_manager.play_sfx(AudioManagerScript.SFX_PLAYER_DAMAGE)

	var combat_feedback: CombatFeedbackScript = _get_combat_feedback()
	if combat_feedback != null:
		combat_feedback.play_player_damage(global_position)

	if current_hp > 0:
		_play_hit_flash()
	else:
		_reset_hit_flash()

	damaged.emit(amount, current_hp, max_hp)
	health_changed.emit(current_hp, max_hp)
	if current_hp <= 0:
		if is_instance_valid(shoot_timer):
			shoot_timer.stop()
		died.emit()

func _get_run_state() -> RunStateScript:
	if is_instance_valid(_run_state):
		return _run_state
	var tree: SceneTree = get_tree()
	if tree == null or tree.root == null:
		return null
	var run_state_node: Node = tree.root.get_node_or_null(RUN_STATE_NODE_NAME)
	if is_instance_valid(run_state_node) and run_state_node is RunStateScript:
		_run_state = run_state_node as RunStateScript
		return _run_state
	return null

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
		push_warning("Player: No visual CanvasItem node found (expected ColorRect, Sprite2D, or visual_node export); hit-flash disabled.")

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

func _connect_run_state() -> void:
	var run_state: RunStateScript = _get_run_state()
	if run_state != null:
		if not run_state.stats_updated.is_connected(_on_run_state_stats_updated):
			run_state.stats_updated.connect(_on_run_state_stats_updated)
	else:
		push_warning("Player: RunState autoload is unavailable; using base stats.")

func _on_run_state_stats_updated() -> void:
	_apply_run_state_modifiers(false)

func _apply_run_state_modifiers(is_initial: bool = false) -> void:
	var run_state: RunStateScript = _get_run_state()
	if run_state != null:
		_damage_bonus = run_state.damage_bonus
		_fire_rate_level = maxi(run_state.fire_rate_level, 0)
		_max_hp_bonus = run_state.max_hp_bonus
	else:
		_damage_bonus = 0
		_fire_rate_level = 0
		_max_hp_bonus = 0

	var previous_max_hp: int = max_hp
	var target_max_hp: int = maxi(base_max_hp + _max_hp_bonus, 1)
	max_hp = target_max_hp

	if is_initial:
		current_hp = max_hp
	else:
		var max_hp_delta: int = max_hp - previous_max_hp
		if max_hp_delta > 0 and current_hp > 0:
			current_hp = clampi(current_hp + max_hp_delta, 0, max_hp)
		else:
			current_hp = clampi(current_hp, 0, max_hp)

	health_changed.emit(current_hp, max_hp)
	_update_shoot_timer_interval()

func _setup_shoot_timer() -> void:
	if shoot_timer == null:
		# Search recursively in case ShootTimer was placed under another child node.
		var found: Node = find_child("ShootTimer", true, false)
		if found is Timer:
			shoot_timer = found as Timer

	var initial_interval: float = get_effective_fire_interval()
	if shoot_timer == null:
		# Create a runtime fallback timer so shooting still works during tests.
		shoot_timer = Timer.new()
		shoot_timer.name = "ShootTimer"
		shoot_timer.wait_time = initial_interval
		shoot_timer.autostart = true
		add_child(shoot_timer)
		push_warning("Player: ShootTimer missing in scene; created runtime fallback Timer.")
	else:
		shoot_timer.wait_time = initial_interval

	if not shoot_timer.timeout.is_connected(_shoot):
		shoot_timer.timeout.connect(_shoot)

	if shoot_timer.is_stopped():
		shoot_timer.start()

func _update_shoot_timer_interval() -> void:
	if not is_instance_valid(shoot_timer):
		return

	var effective_interval: float = get_effective_fire_interval()
	shoot_timer.wait_time = effective_interval
	if not shoot_timer.is_stopped() and shoot_timer.time_left > effective_interval:
		shoot_timer.start(effective_interval)

func _notification(what: int) -> void:
	if (
		what == NOTIFICATION_PAUSED
		or what == NOTIFICATION_APPLICATION_PAUSED
		or what == NOTIFICATION_APPLICATION_FOCUS_OUT
	):
		_is_dragging = false

func _input(event: InputEvent) -> void:
	# Always clear drag state on finger release even if lifted over a UI Control.
	if event is InputEventScreenTouch:
		var touch_event: InputEventScreenTouch = event as InputEventScreenTouch
		if not touch_event.pressed:
			_is_dragging = false

func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventScreenTouch:
		var touch_event: InputEventScreenTouch = event as InputEventScreenTouch
		_is_dragging = touch_event.pressed
		if touch_event.pressed:
			_move_to(touch_event.position.x)
	elif event is InputEventScreenDrag and _is_dragging:
		var drag_event: InputEventScreenDrag = event as InputEventScreenDrag
		_move_to(drag_event.position.x)

func _move_to(target_x: float) -> void:
	position.x = clampf(target_x, side_margin, _screen_width - side_margin)

func _shoot() -> void:
	if bullet_scene == null:
		return

	var instance: Node = bullet_scene.instantiate()
	var bullet: Node2D = instance as Node2D
	if bullet == null:
		if is_instance_valid(instance):
			instance.free()
		push_warning("Player: bullet_scene did not instantiate a Node2D.")
		return

	if bullet.has_method("set_damage_bonus"):
		bullet.call("set_damage_bonus", _damage_bonus)

	var spawn_pos: Vector2 = muzzle.global_position if is_instance_valid(muzzle) else global_position + Vector2(0.0, -50.0)
	bullet.global_position = spawn_pos

	var tree: SceneTree = get_tree()
	if tree == null:
		bullet.queue_free()
		return

	var parent: Node = tree.current_scene
	if is_instance_valid(parent):
		parent.add_child(bullet)
	elif tree.root != null:
		tree.root.add_child(bullet)
	else:
		bullet.queue_free()
		return

	var audio_manager: AudioManagerScript = _get_audio_manager()
	if audio_manager != null:
		audio_manager.play_sfx(AudioManagerScript.SFX_SHOOT)
