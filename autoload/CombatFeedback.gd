extends Node

const RunStateScript = preload("res://scripts/core/RunState.gd")
const RUN_STATE_NODE_NAME: String = "RunState"
const ANDROID_VIBRATE_PERMISSION: String = "android.permission.VIBRATE"

signal screen_shake_enabled_changed(enabled: bool)
signal particles_enabled_changed(enabled: bool)
signal hit_flash_enabled_changed(enabled: bool)
signal haptics_enabled_changed(enabled: bool)

const MIN_PARTICLE_POOL_SIZE: int = 1
const MAX_PARTICLE_POOL_SIZE: int = 24
const MIN_HAPTIC_DURATION_MS: int = 5
const MAX_HAPTIC_DURATION_MS: int = 100
const DEFAULT_HAPTIC_COOLDOWN_MS: int = 80
const PARTICLE_LAYER_Z_INDEX: int = 50

@export_group("Feature Toggles")
@export var screen_shake_enabled: bool = true
@export var particles_enabled: bool = true
@export var hit_flash_enabled: bool = true
# Defaults to false so builds without android.permission.VIBRATE stay quiet and opt-in.
@export var haptics_enabled: bool = false

@export_group("Screen Shake")
@export_range(0.0, 40.0, 0.5) var max_shake_offset_px: float = 18.0
@export_range(0.5, 10.0, 0.1) var shake_decay_rate: float = 3.5
@export_range(0.0, 1.0, 0.05) var enemy_explosion_shake_trauma: float = 0.55
@export_range(0.0, 1.0, 0.05) var player_damage_shake_trauma: float = 0.85

@export_group("Particle Pools")
@export_range(1, 24, 1) var hit_particle_pool_size: int = 10
@export_range(1, 24, 1) var explosion_particle_pool_size: int = 8
@export_range(1, 12, 1) var player_damage_particle_pool_size: int = 4

@export_group("Haptics")
@export_range(5, 100, 5) var player_damage_haptic_ms: int = 35
@export_range(5, 100, 5) var level_up_haptic_ms: int = 25
@export_range(0, 500, 10) var haptic_cooldown_ms: int = DEFAULT_HAPTIC_COOLDOWN_MS

var _run_state: RunStateScript = null
var _rng: RandomNumberGenerator = RandomNumberGenerator.new()

var _fallback_camera: Camera2D = null
var _shake_camera: Camera2D = null
var _using_fallback_camera: bool = false
var _shake_trauma: float = 0.0
var _applied_shake_offset: Vector2 = Vector2.ZERO

var _particle_layer: Node2D = null
var _hit_particle_pool: Array[CPUParticles2D] = []
var _explosion_particle_pool: Array[CPUParticles2D] = []
var _player_damage_particle_pool: Array[CPUParticles2D] = []
var _next_hit_particle_index: int = 0
var _next_explosion_particle_index: int = 0
var _next_player_damage_particle_index: int = 0

var _shared_scale_curve: Curve = null
var _hit_color_ramp: Gradient = null
var _explosion_color_ramp: Gradient = null
var _player_damage_color_ramp: Gradient = null

var _last_haptic_msec: int = -1
var _warned_keys: Dictionary[String, bool] = {}


func _ready() -> void:
	# Keep shake decay and reset handling active even while gameplay is paused (e.g., UpgradeSelector).
	process_mode = Node.PROCESS_MODE_ALWAYS
	set_process(false)
	_rng.randomize()
	_build_fallback_camera()
	_build_particle_resources()
	_build_particle_pools()
	_connect_run_state()


func _exit_tree() -> void:
	_disconnect_run_state()
	reset_feedback()
	_shake_camera = null
	_fallback_camera = null
	_particle_layer = null
	_hit_particle_pool.clear()
	_explosion_particle_pool.clear()
	_player_damage_particle_pool.clear()


func _process(delta: float) -> void:
	if not screen_shake_enabled or _shake_trauma <= 0.0:
		_clear_camera_shake_offset()
		set_process(false)
		return

	var safe_decay: float = maxf(shake_decay_rate, 0.1)
	_shake_trauma = maxf(_shake_trauma - safe_decay * delta, 0.0)
	if _shake_trauma <= 0.0:
		_clear_camera_shake_offset()
		set_process(false)
		return

	var target_camera: Camera2D = _acquire_shake_camera()
	if not is_instance_valid(target_camera):
		_applied_shake_offset = Vector2.ZERO
		_shake_camera = null
		return

	var intensity: float = _shake_trauma * _shake_trauma
	var amplitude: float = maxf(max_shake_offset_px, 0.0) * intensity
	var new_offset: Vector2 = Vector2(
		_rng.randf_range(-amplitude, amplitude),
		_rng.randf_range(-amplitude, amplitude)
	)

	target_camera.offset = (target_camera.offset - _applied_shake_offset) + new_offset
	_applied_shake_offset = new_offset


func set_screen_shake_enabled(enabled: bool) -> void:
	if screen_shake_enabled == enabled:
		return
	screen_shake_enabled = enabled
	if not screen_shake_enabled:
		reset_screen_shake()
	screen_shake_enabled_changed.emit(screen_shake_enabled)


func is_screen_shake_enabled() -> bool:
	return screen_shake_enabled


func set_particles_enabled(enabled: bool) -> void:
	if particles_enabled == enabled:
		return
	particles_enabled = enabled
	if not particles_enabled:
		reset_particles()
	particles_enabled_changed.emit(particles_enabled)


func is_particles_enabled() -> bool:
	return particles_enabled


func set_hit_flash_enabled(enabled: bool) -> void:
	if hit_flash_enabled == enabled:
		return
	hit_flash_enabled = enabled
	hit_flash_enabled_changed.emit(hit_flash_enabled)


func is_hit_flash_enabled() -> bool:
	return hit_flash_enabled


func set_haptics_enabled(enabled: bool) -> void:
	if haptics_enabled == enabled:
		return
	haptics_enabled = enabled
	haptics_enabled_changed.emit(haptics_enabled)


func is_haptics_enabled() -> bool:
	return haptics_enabled


func is_haptics_supported() -> bool:
	if DisplayServer.get_name() == "headless":
		return false
	return OS.has_feature("android") or OS.has_feature("ios") or OS.has_feature("mobile")


func play_hit_impact(world_position: Vector2) -> void:
	if not particles_enabled or not world_position.is_finite():
		return
	_next_hit_particle_index = _trigger_particle_pool(
		_hit_particle_pool,
		_next_hit_particle_index,
		world_position
	)


func play_enemy_explosion(world_position: Vector2) -> void:
	if particles_enabled and world_position.is_finite():
		_next_explosion_particle_index = _trigger_particle_pool(
			_explosion_particle_pool,
			_next_explosion_particle_index,
			world_position
		)
	add_screen_shake(enemy_explosion_shake_trauma)


func play_player_damage(world_position: Vector2) -> void:
	if particles_enabled and world_position.is_finite():
		_next_player_damage_particle_index = _trigger_particle_pool(
			_player_damage_particle_pool,
			_next_player_damage_particle_index,
			world_position
		)
	add_screen_shake(player_damage_shake_trauma)
	trigger_haptic(player_damage_haptic_ms)


func play_level_up_feedback() -> void:
	trigger_haptic(level_up_haptic_ms)


func add_screen_shake(trauma: float) -> void:
	if not screen_shake_enabled:
		return
	if is_nan(trauma) or is_inf(trauma) or trauma <= 0.0:
		return

	_shake_trauma = clampf(_shake_trauma + trauma, 0.0, 1.0)
	if _shake_trauma > 0.0:
		set_process(true)


func trigger_haptic(duration_ms: int) -> void:
	if not haptics_enabled:
		return
	if not is_haptics_supported():
		return
	if not _has_android_vibrate_permission():
		return

	var now_msec: int = Time.get_ticks_msec()
	var cooldown: int = maxi(haptic_cooldown_ms, 0)
	if cooldown > 0 and _last_haptic_msec >= 0 and (now_msec - _last_haptic_msec) < cooldown:
		return

	var clamped_duration: int = clampi(duration_ms, MIN_HAPTIC_DURATION_MS, MAX_HAPTIC_DURATION_MS)
	_last_haptic_msec = now_msec
	Input.vibrate_handheld(clamped_duration)


func reset_screen_shake() -> void:
	_shake_trauma = 0.0
	_clear_camera_shake_offset()
	set_process(false)


func reset_particles() -> void:
	_stop_particle_pool(_hit_particle_pool)
	_stop_particle_pool(_explosion_particle_pool)
	_stop_particle_pool(_player_damage_particle_pool)
	_next_hit_particle_index = 0
	_next_explosion_particle_index = 0
	_next_player_damage_particle_index = 0


func reset_feedback() -> void:
	reset_screen_shake()
	reset_particles()
	_last_haptic_msec = -1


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


func _connect_run_state() -> void:
	var run_state: RunStateScript = _get_run_state()
	if run_state == null:
		_warn_once(
			"missing_run_state",
			"CombatFeedback: RunState autoload is unavailable; automatic reset_run and level_up hooks disabled."
		)
		return

	if not run_state.run_reset.is_connected(_on_run_state_reset):
		run_state.run_reset.connect(_on_run_state_reset)
	if not run_state.level_up.is_connected(_on_run_state_level_up):
		run_state.level_up.connect(_on_run_state_level_up)


func _disconnect_run_state() -> void:
	if is_instance_valid(_run_state):
		if _run_state.run_reset.is_connected(_on_run_state_reset):
			_run_state.run_reset.disconnect(_on_run_state_reset)
		if _run_state.level_up.is_connected(_on_run_state_level_up):
			_run_state.level_up.disconnect(_on_run_state_level_up)
	_run_state = null


func _on_run_state_reset() -> void:
	reset_feedback()


func _on_run_state_level_up(_new_level: int) -> void:
	play_level_up_feedback()


func _build_fallback_camera() -> void:
	if is_instance_valid(_fallback_camera):
		return

	var camera: Camera2D = Camera2D.new()
	camera.name = "ShakeCamera"
	# Top-left anchor preserves the exact default viewport framing when offset is zero.
	camera.anchor_mode = Camera2D.ANCHOR_MODE_FIXED_TOP_LEFT
	camera.position = Vector2.ZERO
	camera.offset = Vector2.ZERO
	camera.ignore_rotation = true
	camera.enabled = false
	camera.process_mode = Node.PROCESS_MODE_ALWAYS
	add_child(camera)
	_fallback_camera = camera


func _acquire_shake_camera() -> Camera2D:
	var viewport: Viewport = get_viewport()
	var viewport_camera: Camera2D = viewport.get_camera_2d() if viewport != null else null

	if is_instance_valid(viewport_camera) and viewport_camera != _fallback_camera:
		if _shake_camera != viewport_camera:
			_clear_camera_shake_offset()
			_shake_camera = viewport_camera
			_using_fallback_camera = false
		return _shake_camera

	if not is_instance_valid(_fallback_camera):
		_build_fallback_camera()
	if not is_instance_valid(_fallback_camera):
		return null

	if _shake_camera != _fallback_camera:
		_clear_camera_shake_offset()
		_fallback_camera.offset = Vector2.ZERO
		_fallback_camera.enabled = true
		_fallback_camera.make_current()
		_shake_camera = _fallback_camera
		_using_fallback_camera = true

	return _shake_camera


func _clear_camera_shake_offset() -> void:
	if is_instance_valid(_shake_camera) and _applied_shake_offset != Vector2.ZERO:
		_shake_camera.offset -= _applied_shake_offset
	_applied_shake_offset = Vector2.ZERO

	if _using_fallback_camera and is_instance_valid(_fallback_camera):
		_fallback_camera.offset = Vector2.ZERO
		_fallback_camera.enabled = false
	_using_fallback_camera = false
	_shake_camera = null


func _build_particle_resources() -> void:
	if _shared_scale_curve == null:
		var curve: Curve = Curve.new()
		curve.add_point(Vector2(0.0, 1.0))
		curve.add_point(Vector2(1.0, 0.2))
		_shared_scale_curve = curve

	if _hit_color_ramp == null:
		var hit_grad: Gradient = Gradient.new()
		hit_grad.offsets = PackedFloat32Array([0.0, 0.55, 1.0])
		hit_grad.colors = PackedColorArray([
			Color(1.0, 0.98, 0.8, 1.0),
			Color(1.0, 0.78, 0.25, 0.85),
			Color(1.0, 0.45, 0.1, 0.0),
		])
		_hit_color_ramp = hit_grad

	if _explosion_color_ramp == null:
		var explosion_grad: Gradient = Gradient.new()
		explosion_grad.offsets = PackedFloat32Array([0.0, 0.35, 0.75, 1.0])
		explosion_grad.colors = PackedColorArray([
			Color(1.0, 1.0, 0.92, 1.0),
			Color(1.0, 0.62, 0.18, 0.95),
			Color(0.92, 0.22, 0.08, 0.65),
			Color(0.5, 0.08, 0.04, 0.0),
		])
		_explosion_color_ramp = explosion_grad

	if _player_damage_color_ramp == null:
		var player_grad: Gradient = Gradient.new()
		player_grad.offsets = PackedFloat32Array([0.0, 0.45, 1.0])
		player_grad.colors = PackedColorArray([
			Color(1.0, 1.0, 1.0, 1.0),
			Color(1.0, 0.32, 0.28, 0.9),
			Color(0.9, 0.1, 0.1, 0.0),
		])
		_player_damage_color_ramp = player_grad


func _build_particle_pools() -> void:
	if not is_instance_valid(_particle_layer):
		var layer_node: Node2D = Node2D.new()
		layer_node.name = "ParticleLayer"
		layer_node.z_index = PARTICLE_LAYER_Z_INDEX
		# Pause world-space bursts while gameplay is paused by UI modals.
		layer_node.process_mode = Node.PROCESS_MODE_PAUSABLE
		add_child(layer_node)
		_particle_layer = layer_node

	if _hit_particle_pool.is_empty():
		var hit_count: int = clampi(hit_particle_pool_size, MIN_PARTICLE_POOL_SIZE, MAX_PARTICLE_POOL_SIZE)
		for index: int in range(hit_count):
			var emitter: CPUParticles2D = _create_burst_emitter(
				"HitSpark_%d" % index,
				6,
				0.18,
				120.0,
				260.0,
				4.0,
				8.0,
				_hit_color_ramp
			)
			_particle_layer.add_child(emitter)
			_hit_particle_pool.append(emitter)

	if _explosion_particle_pool.is_empty():
		var explosion_count: int = clampi(explosion_particle_pool_size, MIN_PARTICLE_POOL_SIZE, MAX_PARTICLE_POOL_SIZE)
		for index: int in range(explosion_count):
			var emitter: CPUParticles2D = _create_burst_emitter(
				"ExplosionBurst_%d" % index,
				14,
				0.30,
				150.0,
				420.0,
				6.0,
				14.0,
				_explosion_color_ramp
			)
			_particle_layer.add_child(emitter)
			_explosion_particle_pool.append(emitter)

	if _player_damage_particle_pool.is_empty():
		var player_count: int = clampi(player_damage_particle_pool_size, MIN_PARTICLE_POOL_SIZE, MAX_PARTICLE_POOL_SIZE)
		for index: int in range(player_count):
			var emitter: CPUParticles2D = _create_burst_emitter(
				"PlayerDamageBurst_%d" % index,
				12,
				0.26,
				160.0,
				360.0,
				6.0,
				12.0,
				_player_damage_color_ramp
			)
			_particle_layer.add_child(emitter)
			_player_damage_particle_pool.append(emitter)


func _create_burst_emitter(
	emitter_name: String,
	particle_amount: int,
	particle_lifetime: float,
	velocity_min: float,
	velocity_max: float,
	scale_min: float,
	scale_max: float,
	color_ramp: Gradient
) -> CPUParticles2D:
	var emitter: CPUParticles2D = CPUParticles2D.new()
	emitter.name = emitter_name
	emitter.emitting = false
	emitter.visible = false
	emitter.one_shot = true
	emitter.explosiveness = 1.0
	emitter.local_coords = false
	emitter.amount = particle_amount
	emitter.lifetime = particle_lifetime
	emitter.direction = Vector2.UP
	emitter.spread = 180.0
	emitter.gravity = Vector2.ZERO
	emitter.initial_velocity_min = velocity_min
	emitter.initial_velocity_max = velocity_max
	emitter.damping_min = 220.0
	emitter.damping_max = 420.0
	emitter.scale_amount_min = scale_min
	emitter.scale_amount_max = scale_max
	emitter.scale_amount_curve = _shared_scale_curve
	emitter.color_ramp = color_ramp
	return emitter


func _trigger_particle_pool(
	pool: Array[CPUParticles2D],
	next_index: int,
	world_position: Vector2
) -> int:
	if pool.is_empty():
		return 0

	var pool_size: int = pool.size()
	var selected: CPUParticles2D = null
	var updated_next_index: int = next_index % pool_size

	for offset: int in range(pool_size):
		var index: int = (updated_next_index + offset) % pool_size
		var candidate: CPUParticles2D = pool[index]
		if is_instance_valid(candidate) and not candidate.emitting:
			selected = candidate
			updated_next_index = (index + 1) % pool_size
			break

	if selected == null:
		# All pooled bursts are active: recycle the next round-robin slot to keep GPU/CPU cost bounded.
		var stolen: CPUParticles2D = pool[updated_next_index]
		updated_next_index = (updated_next_index + 1) % pool_size
		if is_instance_valid(stolen):
			selected = stolen

	if is_instance_valid(selected):
		selected.global_position = world_position
		selected.visible = true
		selected.emitting = false
		selected.restart()
		selected.emitting = true

	return updated_next_index


func _stop_particle_pool(pool: Array[CPUParticles2D]) -> void:
	for emitter: CPUParticles2D in pool:
		if is_instance_valid(emitter):
			emitter.emitting = false
			emitter.visible = false


func _has_android_vibrate_permission() -> bool:
	if not OS.has_feature("android"):
		return true
	var granted_permissions: PackedStringArray = OS.get_granted_permissions()
	if granted_permissions.has(ANDROID_VIBRATE_PERMISSION):
		return true
	_warn_once(
		"missing_vibrate_permission",
		"CombatFeedback: Haptics enabled, but '%s' is not granted in the Android export preset; skipping vibration."
		% ANDROID_VIBRATE_PERMISSION
	)
	return false


func _warn_once(key: String, message: String) -> void:
	if _warned_keys.has(key):
		return
	_warned_keys[key] = true
	push_warning(message)
