extends Node2D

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

func _ready() -> void:
	_screen_width = get_viewport_rect().size.x
	if enemy_scene == null:
		enemy_scene = load("res://scenes/gameplay/Enemy.tscn")
	spawn_wave()

func _get_active_enemies() -> Array[Area2D]:
	var active: Array[Area2D] = []
	for child in get_children():
		if child is Area2D and not child.is_queued_for_deletion() and child.is_in_group("enemies"):
			active.append(child)
	return active

func spawn_wave() -> void:
	if enemy_scene == null:
		push_warning("WaveManager: enemy_scene is null.")
		return

	_direction = 1.0
	_spawning_next_wave = false

	var start_x: float = (_screen_width - (columns - 1) * spacing_x) / 2.0
	var start_y: float = 220.0

	for r in range(rows):
		for c in range(columns):
			var enemy := enemy_scene.instantiate() as Area2D
			if enemy == null:
				continue
			enemy.position = Vector2(start_x + c * spacing_x, start_y + r * spacing_y)
			if not enemy.is_in_group("enemies"):
				enemy.add_to_group("enemies")
			if enemy.has_signal("died") and not enemy.died.is_connected(_on_enemy_died):
				enemy.died.connect(_on_enemy_died)
			add_child(enemy)

func _physics_process(delta: float) -> void:
	var enemies := _get_active_enemies()
	if enemies.is_empty():
		return

	var hit_edge := false

	for enemy in enemies:
		enemy.position.x += _direction * move_speed * delta
		if enemy.position.x > _screen_width - edge_margin or enemy.position.x < edge_margin:
			hit_edge = true
		if enemy.position.y >= lose_y_limit:
			print("GAME OVER - Enemies reached the player!")
			get_tree().reload_current_scene()
			return

	if hit_edge:
		_direction *= -1.0
		for enemy in enemies:
			if is_instance_valid(enemy) and not enemy.is_queued_for_deletion():
				enemy.position.y += drop_distance
				# Pequeño empujón hacia dentro para evitar quedar pegado al borde
				enemy.position.x = clampf(enemy.position.x, edge_margin, _screen_width - edge_margin)

func _on_enemy_died(xp: int, _pos: Vector2) -> void:
	print("Enemy destroyed! +%d XP" % xp)
	if _spawning_next_wave:
		return

	await get_tree().process_frame
	if _get_active_enemies().is_empty():
		_spawning_next_wave = true
		_wave_number += 1
		move_speed += speed_increment_per_wave
		print("Wave %d cleared! Spawning wave %d..." % [_wave_number - 1, _wave_number])
		spawn_wave()
