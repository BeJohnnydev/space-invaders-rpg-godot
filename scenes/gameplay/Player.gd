extends Area2D

@export var bullet_scene: PackedScene
@export var fire_interval: float = 0.3
@export var side_margin: float = 50.0
@export var touch_y_offset: float = 140.0 # Reservado para futuro ajuste vertical del dedo

@onready var shoot_timer: Timer = get_node_or_null("ShootTimer")
@onready var muzzle: Marker2D = get_node_or_null("Muzzle")

var _is_dragging: bool = false
var _screen_width: float = 1080.0

func _ready() -> void:
	_screen_width = get_viewport_rect().size.x

	if bullet_scene == null:
		bullet_scene = load("res://scenes/gameplay/Bullet.tscn")

	_setup_shoot_timer()

	if muzzle == null:
		push_warning("Player: Muzzle node not found. Falling back to Player position.")

func _setup_shoot_timer() -> void:
	if shoot_timer == null:
		# Busca recursivamente por si alguien movió el Timer dentro de otro hijo
		var found := find_child("ShootTimer", true, false)
		if found is Timer:
			shoot_timer = found as Timer

	if shoot_timer == null:
		# Respaldo automático para no bloquear el disparo en pruebas
		shoot_timer = Timer.new()
		shoot_timer.name = "ShootTimer"
		shoot_timer.wait_time = fire_interval
		shoot_timer.autostart = true
		add_child(shoot_timer)
		push_warning("Player: ShootTimer missing in scene; created runtime fallback Timer.")
	else:
		if fire_interval > 0.0:
			shoot_timer.wait_time = fire_interval

	if not shoot_timer.timeout.is_connected(_shoot):
		shoot_timer.timeout.connect(_shoot)

	if shoot_timer.is_stopped():
		shoot_timer.start()

func _input(event: InputEvent) -> void:
	if event is InputEventScreenTouch:
		_is_dragging = event.pressed
		if event.pressed:
			_move_to(event.position.x)
	elif event is InputEventScreenDrag and _is_dragging:
		_move_to(event.position.x)

func _move_to(target_x: float) -> void:
	position.x = clampf(target_x, side_margin, _screen_width - side_margin)

func _shoot() -> void:
	if bullet_scene == null:
		return

	var bullet := bullet_scene.instantiate() as Node2D
	if bullet == null:
		return

	var spawn_pos := muzzle.global_position if muzzle != null else global_position + Vector2(0.0, -50.0)
	bullet.global_position = spawn_pos

	var parent := get_tree().current_scene
	if parent != null:
		parent.add_child(bullet)
	else:
		get_tree().root.add_child(bullet)
