extends Area2D

signal died(xp_value: int, enemy_position: Vector2)

@export var max_hp: int = 20
@export var xp_value: int = 10

var hp: int

func _ready() -> void:
	hp = max_hp

func take_damage(amount: int) -> void:
	hp -= amount
	# Pequeño destello visual de impacto
	$ColorRect.modulate = Color(2, 2, 2, 1)
	get_tree().create_timer(0.06).timeout.connect(func():
		if is_instance_valid(self):
			$ColorRect.modulate = Color(1, 1, 1, 1)
	)
	if hp <= 0:
		died.emit(xp_value, global_position)
		queue_free()
