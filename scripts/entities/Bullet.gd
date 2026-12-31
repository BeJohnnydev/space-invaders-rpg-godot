extends Area2D

const RunStateScript = preload("res://scripts/core/RunState.gd")
const EnemyScript = preload("res://scenes/gameplay/Enemy.gd")
const RUN_STATE_NODE_NAME: String = "RunState"

@export var speed: float = 1200.0
@export var damage: int = 10

@onready var _screen_notifier: VisibleOnScreenNotifier2D = get_node_or_null("VisibleOnScreenNotifier2D") as VisibleOnScreenNotifier2D

var _damage_bonus: int = 0
var _has_custom_damage_bonus: bool = false

func _ready() -> void:
	if not area_entered.is_connected(_on_area_entered):
		area_entered.connect(_on_area_entered)

	if _screen_notifier != null:
		if not _screen_notifier.screen_exited.is_connected(_on_screen_exited):
			_screen_notifier.screen_exited.connect(_on_screen_exited)
	else:
		push_warning("Bullet: VisibleOnScreenNotifier2D node not found; off-screen cleanup disabled.")

	_sync_damage_from_run_state()

func _physics_process(delta: float) -> void:
	position.y -= speed * delta

func set_damage_bonus(bonus: int) -> void:
	_damage_bonus = bonus
	_has_custom_damage_bonus = true

func get_effective_damage() -> int:
	return maxi(damage + _damage_bonus, 0)

func _get_run_state() -> RunStateScript:
	var tree: SceneTree = get_tree()
	if tree == null or tree.root == null:
		return null
	var run_state_node: Node = tree.root.get_node_or_null(RUN_STATE_NODE_NAME)
	if is_instance_valid(run_state_node) and run_state_node is RunStateScript:
		return run_state_node as RunStateScript
	return null

func _sync_damage_from_run_state() -> void:
	if _has_custom_damage_bonus:
		return

	var run_state: RunStateScript = _get_run_state()
	if run_state != null:
		_damage_bonus = run_state.damage_bonus
	else:
		_damage_bonus = 0
		push_warning("Bullet: RunState autoload is unavailable; using base damage.")

func _on_area_entered(area: Area2D) -> void:
	if is_queued_for_deletion():
		return
	if not is_instance_valid(area) or area.is_queued_for_deletion():
		return
	if area.is_in_group("enemies"):
		if area is EnemyScript:
			(area as EnemyScript).take_damage(get_effective_damage(), global_position)
		elif area.has_method("take_damage"):
			area.call("take_damage", get_effective_damage())
		queue_free()

func _on_screen_exited() -> void:
	queue_free()
