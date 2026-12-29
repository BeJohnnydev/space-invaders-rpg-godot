extends Node2D

const RunStateScript = preload("res://scripts/core/RunState.gd")
const RUN_STATE_NODE_NAME: String = "RunState"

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
var _wave_number: int = 1
var _spawning_next_wave: bool = false
var _is_reloading: bool = false
var _run_state: RunStateScript = null

func _ready() -> void:
	_is_reloading = false
	_screen_width = get_viewport_rect().size.x
	if enemy_scene == null:
		enemy_scene = load("res://scenes/gameplay/Enemy.tscn") as PackedScene
	_connect_run_state()
	spawn_wave()

func _exit_tree() -> void:
	if is_instance_valid(_run_state) and _run_state.wave_changed.is_connected(_on_run_state_wave_changed):
		_run_state.wave_changed.disconnect(_on_run_state_wave_changed)
	_run_state = null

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
	if run_state != null:
		_wave_number = run_state.wave
		if not run_state.wave_changed.is_connected(_on_run_state_wave_changed):
			run_state.wave_changed.connect(_on_run_state_wave_changed)
	else:
		push_warning("WaveManager: RunState autoload is unavailable; using local wave counter.")

func _on_run_state_wave_changed(new_wave: int) -> void:
	_wave_number = new_wave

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

	_direction = 1.0
	_spawning_next_wave = false
	_is_reloading = false

	var start_x: float = (_screen_width - (columns - 1) * spacing_x) / 2.0
	var start_y: float = 220.0

	for r: int in range(rows):
		for c: int in range(columns):
			var enemy: Area2D = enemy_scene.instantiate() as Area2D
			if enemy == null:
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
			var run_state: RunStateScript = _get_run_state()
			if run_state != null:
				run_state.reset_run()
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

func _on_enemy_died(xp: int, _pos: Vector2) -> void:
	if _is_reloading:
		return

	var run_state: RunStateScript = _get_run_state()
	if run_state != null:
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
		_spawning_next_wave = true
		var cleared_wave: int = _wave_number
		var wave_advanced: bool = false
		var current_run_state: RunStateScript = _get_run_state()
		if current_run_state != null:
			var previous_run_wave: int = current_run_state.wave
			current_run_state.advance_wave()
			_wave_number = current_run_state.wave
			wave_advanced = current_run_state.wave > previous_run_wave
		else:
			push_warning("WaveManager: RunState autoload is unavailable; advancing local wave counter only.")
			_wave_number += 1
			wave_advanced = _wave_number > cleared_wave
		if wave_advanced:
			move_speed += speed_increment_per_wave
		print("Wave %d cleared! Spawning wave %d..." % [cleared_wave, _wave_number])
		spawn_wave()
