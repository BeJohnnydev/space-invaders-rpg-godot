extends CanvasLayer

const RunStateScript = preload("res://scripts/core/RunState.gd")
const AudioManagerScript = preload("res://autoload/AudioManager.gd")
const RUN_STATE_NODE_NAME: String = "RunState"
const AUDIO_MANAGER_NODE_NAME: String = "AudioManager"

signal upgrade_selected(upgrade_id: String)
signal opened(target_level: int)
signal closed()


class UpgradeOption extends RefCounted:
	var id: String
	var title: String
	var description: String

	func _init(option_id: String, option_title: String, option_description: String) -> void:
		id = option_id
		title = option_title
		description = option_description


@export var panel_root: Control = null
@export var title_label: Label = null
@export var option_buttons: Array[Button] = []

var _run_state: RunStateScript = null
var _audio_manager: AudioManagerScript = null
var _options: Array[UpgradeOption] = []
var _connected_buttons: Array[Button] = []
var _button_callbacks: Array[Callable] = []
var _pending_levels: Array[int] = []
var _active_level: int = 1
var _is_open: bool = false
var _paused_by_selector: bool = false


func _init() -> void:
	_build_upgrade_options()


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	if _options.is_empty():
		_build_upgrade_options()
	_resolve_node_references()
	_connect_option_buttons()
	_connect_run_state()
	if _is_open:
		_update_ui_for_level(_active_level)
		_set_selector_visible(true)
		_pause_gameplay()
	else:
		_set_selector_visible(false)


func _exit_tree() -> void:
	_disconnect_run_state()
	_disconnect_option_buttons()
	_audio_manager = null
	_pending_levels.clear()
	_active_level = 1
	_is_open = false
	_unpause_gameplay()


func is_open() -> bool:
	return _is_open


func get_upgrade_options() -> Array[UpgradeOption]:
	var copy: Array[UpgradeOption] = []
	for option: UpgradeOption in _options:
		copy.append(option)
	return copy


func open_for_level(new_level: int) -> void:
	var safe_level: int = maxi(new_level, 1)
	if _is_open:
		_pending_levels.append(safe_level)
		return

	_active_level = safe_level
	_is_open = true
	_update_ui_for_level(_active_level)
	_set_selector_visible(true)
	_pause_gameplay()
	_play_sfx(AudioManagerScript.SFX_LEVEL_UP)
	opened.emit(_active_level)


func close() -> void:
	_pending_levels.clear()
	_close_selector()


func select_upgrade(upgrade_id: String) -> bool:
	if not _is_open:
		push_warning("UpgradeSelector: Ignored upgrade selection '%s' while selector is closed." % upgrade_id)
		return false

	if not _has_upgrade_option(upgrade_id):
		push_warning("UpgradeSelector: Unknown upgrade_id '%s'." % upgrade_id)
		return false

	var run_state: RunStateScript = _get_run_state()
	if run_state != null:
		run_state.apply_upgrade(upgrade_id)
	else:
		push_warning("UpgradeSelector: RunState autoload is unavailable; cannot apply upgrade '%s'." % upgrade_id)

	if not _pending_levels.is_empty():
		var next_level: int = _pending_levels[0]
		_pending_levels.remove_at(0)
		_active_level = next_level
		_update_ui_for_level(_active_level)
	else:
		_close_selector()

	_play_sfx(AudioManagerScript.SFX_UPGRADE_SELECT)
	upgrade_selected.emit(upgrade_id)
	return true


func _build_upgrade_options() -> void:
	_options = [
		UpgradeOption.new(
			RunStateScript.UPGRADE_FIRE_RATE,
			"Fire Rate Up",
			"+%d Fire Rate Level" % RunStateScript.FIRE_RATE_UPGRADE_STEP
		),
		UpgradeOption.new(
			RunStateScript.UPGRADE_DAMAGE,
			"Bullet Damage Up",
			"+%d Bullet Damage" % RunStateScript.DAMAGE_UPGRADE_STEP
		),
		UpgradeOption.new(
			RunStateScript.UPGRADE_MAX_HP,
			"Max HP & Heal",
			"+%d Max HP & Heal" % RunStateScript.MAX_HP_UPGRADE_STEP
		),
	]


func _resolve_node_references() -> void:
	if panel_root == null:
		var found_panel: Node = find_child("PanelRoot", true, false)
		if is_instance_valid(found_panel) and found_panel is Control:
			panel_root = found_panel as Control

	if title_label == null:
		var found_title: Node = find_child("TitleLabel", true, false)
		if is_instance_valid(found_title) and found_title is Label:
			title_label = found_title as Label

	if option_buttons.is_empty():
		for index: int in range(_options.size()):
			var found_button: Node = find_child("OptionButton%d" % (index + 1), true, false)
			if is_instance_valid(found_button) and found_button is Button:
				option_buttons.append(found_button as Button)


func _connect_option_buttons() -> void:
	_disconnect_option_buttons()

	var pair_count: int = mini(option_buttons.size(), _options.size())
	for index: int in range(pair_count):
		var button: Button = option_buttons[index]
		if not is_instance_valid(button):
			continue

		var option: UpgradeOption = _options[index]
		button.text = "%s\n%s" % [option.title, option.description]

		var callback: Callable = _on_option_button_pressed.bind(option.id)
		if not button.pressed.is_connected(callback):
			button.pressed.connect(callback)
		_connected_buttons.append(button)
		_button_callbacks.append(callback)

	if _connected_buttons.size() < _options.size():
		push_warning(
			"UpgradeSelector: Connected %d of %d upgrade option buttons; check option_buttons exports or OptionButton1..%d nodes."
			% [_connected_buttons.size(), _options.size(), _options.size()]
		)


func _disconnect_option_buttons() -> void:
	var pair_count: int = mini(_connected_buttons.size(), _button_callbacks.size())
	for index: int in range(pair_count):
		var button: Button = _connected_buttons[index]
		var callback: Callable = _button_callbacks[index]
		if is_instance_valid(button) and button.pressed.is_connected(callback):
			button.pressed.disconnect(callback)
	_connected_buttons.clear()
	_button_callbacks.clear()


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


func _play_sfx(sfx_id: StringName) -> void:
	var audio_manager: AudioManagerScript = _get_audio_manager()
	if audio_manager != null:
		audio_manager.play_sfx(sfx_id)


func _connect_run_state() -> void:
	var run_state: RunStateScript = _get_run_state()
	if run_state == null:
		push_warning("UpgradeSelector: RunState autoload is unavailable; level-up choices will not open automatically.")
		return

	if not run_state.level_up.is_connected(_on_run_state_level_up):
		run_state.level_up.connect(_on_run_state_level_up)
	if not run_state.xp_changed.is_connected(_on_run_state_xp_changed):
		run_state.xp_changed.connect(_on_run_state_xp_changed)
	if not run_state.run_reset.is_connected(_on_run_state_reset):
		run_state.run_reset.connect(_on_run_state_reset)


func _disconnect_run_state() -> void:
	if is_instance_valid(_run_state):
		if _run_state.level_up.is_connected(_on_run_state_level_up):
			_run_state.level_up.disconnect(_on_run_state_level_up)
		if _run_state.xp_changed.is_connected(_on_run_state_xp_changed):
			_run_state.xp_changed.disconnect(_on_run_state_xp_changed)
		if _run_state.run_reset.is_connected(_on_run_state_reset):
			_run_state.run_reset.disconnect(_on_run_state_reset)
	_run_state = null


func _on_run_state_level_up(new_level: int) -> void:
	open_for_level(new_level)


func _on_run_state_xp_changed(current_xp: int, _xp_required: int, current_level: int) -> void:
	if current_level < _active_level or (current_level <= 1 and current_xp == 0):
		_active_level = 1
		close()


func _on_run_state_reset() -> void:
	_active_level = 1
	close()


func _on_option_button_pressed(upgrade_id: String) -> void:
	select_upgrade(upgrade_id)


func _has_upgrade_option(upgrade_id: String) -> bool:
	for option: UpgradeOption in _options:
		if option.id == upgrade_id:
			return true
	return false


func _update_ui_for_level(target_level: int) -> void:
	if is_instance_valid(title_label):
		title_label.text = "Level %d - Choose an Upgrade" % maxi(target_level, 1)

	var pair_count: int = mini(option_buttons.size(), _options.size())
	for index: int in range(pair_count):
		var button: Button = option_buttons[index]
		if is_instance_valid(button):
			var option: UpgradeOption = _options[index]
			button.text = "%s\n%s" % [option.title, option.description]


func _set_selector_visible(should_show: bool) -> void:
	visible = should_show
	if is_instance_valid(panel_root):
		panel_root.visible = should_show


func _close_selector() -> void:
	var was_open: bool = _is_open
	_is_open = false
	_set_selector_visible(false)
	_unpause_gameplay()
	if was_open:
		closed.emit()


func _pause_gameplay() -> void:
	var tree: SceneTree = get_tree()
	if tree == null:
		return
	if not tree.paused:
		tree.paused = true
		_paused_by_selector = true


func _unpause_gameplay() -> void:
	if not _paused_by_selector:
		return
	var tree: SceneTree = get_tree()
	if tree != null:
		tree.paused = false
	_paused_by_selector = false
