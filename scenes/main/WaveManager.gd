extends Node2D

const RunStateScript = preload("res://scripts/core/RunState.gd")
const AudioManagerScript = preload("res://autoload/AudioManager.gd")
const CombatFeedbackScript = preload("res://autoload/CombatFeedback.gd")
const RUN_STATE_NODE_NAME: String = "RunState"
const AUDIO_MANAGER_NODE_NAME: String = "AudioManager"
const COMBAT_FEEDBACK_NODE_NAME: String = "CombatFeedback"

signal lose_line_reached()

@export var enemy_scene: PackedScene
@export var columns: int = 5
@export var rows: int = 3
@export var spacing_x: float = 150.0
@export var spacing_y: float = 120.0
@export var move_speed: float = 160.0
@export var drop_distance: float = 60.0
@export var lose_y_limit: float = 1550.0
@export var edge_margin: float = 60.0
@export var speed_increment_per_wave: float = 25.0

var _direction: float = 1.0
var _screen_width: float = 1080.0
var _base_move_speed: float = 160.0
var _wave_number: int = 1
var _spawning_next_wave: bool = false
var _is_reloading: bool = false
var _run_state: RunStateScript = null
var _audio_manager: AudioManagerScript = null
var _combat_feedback: CombatFeedbackScript = null

func _ready() -> void:
	_is_reloading = false
	_base_move_speed = move_speed
	_screen_width = get_viewport_rect().size.x
	if enemy_scene == null:
		enemy_scene = load("res://scenes/gameplay/Enemy.tscn") as PackedScene
	_connect_run_state()
	spawn_wave()

func _exit_tree() -> void:
	if is_instance_valid(_run_state) and _run_state.wave_changed.is_connected(_on_run_state_wave_changed):
		_run_state.wave_changed.disconnect(_on_run_state_wave_changed)
	_run_state = null
	_audio_manager = null
	_combat_feedback = null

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

func _connect_run_state() -> void:
	var run_state: RunStateScript = _get_run_state()
	if run_state != null:
		_wave_number = run_state.wave
		_update_move_speed_for_wave(_wave_number)
		if not run_state.wave_changed.is_connected(_on_run_state_wave_changed):
			run_state.wave_changed.connect(_on_run_state_wave_changed)
	else:
		push_warning("WaveManager: RunState autoload is unavailable; using local wave counter.")

func _update_move_speed_for_wave(target_wave: int) -> void:
	var wave_index: int = maxi(target_wave - 1, 0)
	move_speed = _base_move_speed + float(wave_index) * speed_increment_per_wave

func _on_run_state_wave_changed(new_wave: int) -> void:
	_wave_number = new_wave
	_update_move_speed_for_wave(_wave_number)

func _get_active_enemies() -> Array[Area2D]:
	var active: Array[Area2D] = []
	for child: Node in get_children():
		if child is Area2D and is_instance_valid(child) and not child.is_queued_for_deletion() and child.is_in_group("enemies"):
			active.append(child as Area2D)
	return active

func spawn_wave() -> void:
	if enemy_scene == null:
		push_warning("WaveManager: enemy_scene is null.")
		return

	if rows <= 0 or columns <= 0:
		push_warning("WaveManager: rows and columns must be greater than 0.")
		return

	_direction = 1.0
	_is_reloading = false

	var start_x: float = (_screen_width - (columns - 1) * spacing_x) / 2.0
	var start_y: float = 220.0
	var spawned_count: int = 0

	for r: int in range(rows):
		for c: int in range(columns):
			var instance: Node = enemy_scene.instantiate()
			var enemy: Area2D = instance as Area2D
			if enemy == null:
				if is_instance_valid(instance):
					instance.free()
				push_warning("WaveManager: enemy_scene did not instantiate an Area2D.")
				continue
			enemy.position = Vector2(start_x + c * spacing_x, start_y + r * spacing_y)
			if not enemy.is_in_group("enemies"):
				enemy.add_to_group("enemies")
			if enemy.has_signal(&"died"):
				if not enemy.is_connected(&"died", _on_enemy_died):
					enemy.connect(&"died", _on_enemy_died)
			else:
				push_warning("WaveManager: Spawned enemy does not define a 'died' signal.")
			add_child(enemy)
			spawned_count += 1

	if spawned_count > 0:
		_spawning_next_wave = false
	else:
		push_warning("WaveManager: No enemies were spawned for wave %d." % _wave_number)

func _physics_process(delta: float) -> void:
	if _is_reloading:
		return

	var enemies: Array[Area2D] = _get_active_enemies()
	if enemies.is_empty():
		return

	var hit_edge: bool = false

	for enemy: Area2D in enemies:
		if not is_instance_valid(enemy) or enemy.is_queued_for_deletion():
			continue
		enemy.position.x += _direction * move_speed * delta
		if enemy.position.x > _screen_width - edge_margin or enemy.position.x < edge_margin:
			hit_edge = true
		if enemy.position.y >= lose_y_limit:
			_is_reloading = true
			print("GAME OVER - Enemies reached the player!")
			if lose_line_reached.get_connections().size() > 0:
				lose_line_reached.emit()
			else:
				var run_state: RunStateScript = _get_run_state()
				if run_state != null:
					run_state.reset_run()
				else:
					var combat_feedback: CombatFeedbackScript = _get_combat_feedback()
					if combat_feedback != null:
						combat_feedback.reset_feedback()
				var tree: SceneTree = get_tree()
				if tree != null:
					tree.reload_current_scene()
			return

	if hit_edge:
		_direction *= -1.0
		for enemy: Area2D in enemies:
			if is_instance_valid(enemy) and not enemy.is_queued_for_deletion():
				enemy.position.y += drop_distance
				# Clamp enemies back inside horizontal bounds to prevent sticking to the edge.
				enemy.position.x = clampf(enemy.position.x, edge_margin, _screen_width - edge_margin)

func _on_enemy_died(xp: int, enemy_position: Vector2) -> void:
	if _is_reloading:
		return

	var audio_manager: AudioManagerScript = _get_audio_manager()
	if audio_manager != null:
		audio_manager.play_sfx(AudioManagerScript.SFX_ENEMY_EXPLOSION)

	var combat_feedback: CombatFeedbackScript = _get_combat_feedback()
	if combat_feedback != null:
		combat_feedback.play_enemy_explosion(enemy_position)

	var run_state: RunStateScript = _get_run_state()
	if run_state != null:
		run_state.record_enemy_defeated()
		run_state.add_xp(xp)
	else:
		push_warning("WaveManager: RunState autoload is unavailable; cannot grant %d XP." % xp)

	print("Enemy destroyed! +%d XP" % xp)
	if _spawning_next_wave:
		return

	var tree: SceneTree = get_tree()
	if tree == null:
		return

	await tree.process_frame

	if not is_instance_valid(self) or not is_inside_tree() or _is_reloading or _spawning_next_wave:
		return

	if _get_active_enemies().is_empty():
		if enemy_scene == null:
			push_warning("WaveManager: enemy_scene is null; cannot advance or spawn next wave.")
			return
		if rows <= 0 or columns <= 0:
			push_warning("WaveManager: rows and columns must be greater than 0; cannot advance or spawn next wave.")
			return
		_spawning_next_wave = true
		var cleared_wave: int = _wave_number
		var current_run_state: RunStateScript = _get_run_state()
		if current_run_state != null:
			current_run_state.advance_wave()
			_wave_number = current_run_state.wave
		else:
			push_warning("WaveManager: RunState autoload is unavailable; advancing local wave counter only.")
			_wave_number += 1
		_update_move_speed_for_wave(_wave_number)
		print("Wave %d cleared! Spawning wave %d..." % [cleared_wave, _wave_number])
		spawn_wave()
