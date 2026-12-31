class_name SaveSystem
extends RefCounted

const SAVE_PATH: String = "user://save_data.json"
const SETTINGS_PATH: String = "user://settings.json"
const KEY_BEST_WAVE: String = "best_wave"
const KEY_BEST_LEVEL: String = "best_level"
const KEY_BEST_ENEMIES_DEFEATED: String = "best_enemies_defeated"

const KEY_AUDIO_MUTED: String = "audio_muted"
const KEY_HAPTICS_ENABLED: String = "haptics_enabled"

const DEFAULT_BEST_WAVE: int = 1
const DEFAULT_BEST_LEVEL: int = 1
const DEFAULT_BEST_ENEMIES_DEFEATED: int = 0
const MIN_BEST_WAVE: int = 1
const MIN_BEST_LEVEL: int = 1
const MIN_BEST_ENEMIES_DEFEATED: int = 0

const DEFAULT_AUDIO_MUTED: bool = false
const DEFAULT_HAPTICS_ENABLED: bool = false


static func get_default_data() -> Dictionary[String, int]:
	var defaults: Dictionary[String, int] = {
		KEY_BEST_WAVE: DEFAULT_BEST_WAVE,
		KEY_BEST_LEVEL: DEFAULT_BEST_LEVEL,
		KEY_BEST_ENEMIES_DEFEATED: DEFAULT_BEST_ENEMIES_DEFEATED,
	}
	return defaults


static func get_default_settings() -> Dictionary[String, bool]:
	var defaults: Dictionary[String, bool] = {
		KEY_AUDIO_MUTED: DEFAULT_AUDIO_MUTED,
		KEY_HAPTICS_ENABLED: DEFAULT_HAPTICS_ENABLED,
	}
	return defaults


static func load_data(path: String = SAVE_PATH) -> Dictionary[String, int]:
	if not FileAccess.file_exists(path):
		return get_default_data()

	var file: FileAccess = FileAccess.open(path, FileAccess.READ)
	if file == null:
		push_warning(
			"SaveSystem: Failed to open '%s' for reading (error %d); using defaults."
			% [path, FileAccess.get_open_error()]
		)
		return get_default_data()

	var content: String = file.get_as_text()
	file.close()

	if content.strip_edges().is_empty():
		push_warning("SaveSystem: Save file '%s' is empty; using defaults." % path)
		return get_default_data()

	var json: JSON = JSON.new()
	var parse_error: Error = json.parse(content)
	if parse_error != OK:
		push_warning(
			"SaveSystem: Corrupted JSON in '%s' at line %d (%s); using defaults."
			% [path, json.get_error_line(), json.get_error_message()]
		)
		return get_default_data()

	var parsed_data: Variant = json.data
	if not (parsed_data is Dictionary):
		push_warning("SaveSystem: Save file root in '%s' is not a JSON object; using defaults." % path)
		return get_default_data()

	var parsed_dict: Dictionary = parsed_data
	var result: Dictionary[String, int] = {
		KEY_BEST_WAVE: _extract_int_with_min(parsed_dict, KEY_BEST_WAVE, DEFAULT_BEST_WAVE, MIN_BEST_WAVE),
		KEY_BEST_LEVEL: _extract_int_with_min(parsed_dict, KEY_BEST_LEVEL, DEFAULT_BEST_LEVEL, MIN_BEST_LEVEL),
		KEY_BEST_ENEMIES_DEFEATED: _extract_int_with_min(
			parsed_dict,
			KEY_BEST_ENEMIES_DEFEATED,
			DEFAULT_BEST_ENEMIES_DEFEATED,
			MIN_BEST_ENEMIES_DEFEATED
		),
	}
	return result


static func save_data(data: Dictionary, path: String = SAVE_PATH) -> bool:
	var payload: Dictionary[String, int] = {
		KEY_BEST_WAVE: _extract_int_with_min(data, KEY_BEST_WAVE, DEFAULT_BEST_WAVE, MIN_BEST_WAVE),
		KEY_BEST_LEVEL: _extract_int_with_min(data, KEY_BEST_LEVEL, DEFAULT_BEST_LEVEL, MIN_BEST_LEVEL),
		KEY_BEST_ENEMIES_DEFEATED: _extract_int_with_min(
			data,
			KEY_BEST_ENEMIES_DEFEATED,
			DEFAULT_BEST_ENEMIES_DEFEATED,
			MIN_BEST_ENEMIES_DEFEATED
		),
	}

	var file: FileAccess = FileAccess.open(path, FileAccess.WRITE)
	if file == null:
		push_warning(
			"SaveSystem: Failed to open '%s' for writing (error %d)."
			% [path, FileAccess.get_open_error()]
		)
		return false

	var serialized: String = JSON.stringify(payload, "\t")
	file.store_string(serialized)
	file.close()
	return true


static func save_records(
	best_wave: int,
	best_level: int,
	path: String = SAVE_PATH,
	best_enemies_defeated: int = DEFAULT_BEST_ENEMIES_DEFEATED
) -> bool:
	var payload: Dictionary[String, int] = {
		KEY_BEST_WAVE: maxi(best_wave, MIN_BEST_WAVE),
		KEY_BEST_LEVEL: maxi(best_level, MIN_BEST_LEVEL),
		KEY_BEST_ENEMIES_DEFEATED: maxi(best_enemies_defeated, MIN_BEST_ENEMIES_DEFEATED),
	}
	return save_data(payload, path)


static func update_best_records(wave: int, level: int, path: String = SAVE_PATH) -> Dictionary[String, int]:
	return update_all_best_records(wave, level, MIN_BEST_ENEMIES_DEFEATED, path)


static func update_all_best_records(
	wave: int,
	level: int,
	enemies_defeated: int,
	path: String = SAVE_PATH
) -> Dictionary[String, int]:
	var current: Dictionary[String, int] = load_data(path)
	var current_best_wave: int = maxi(current[KEY_BEST_WAVE], MIN_BEST_WAVE)
	var current_best_level: int = maxi(current[KEY_BEST_LEVEL], MIN_BEST_LEVEL)
	var current_best_enemies: int = maxi(current[KEY_BEST_ENEMIES_DEFEATED], MIN_BEST_ENEMIES_DEFEATED)

	var new_best_wave: int = maxi(current_best_wave, maxi(wave, MIN_BEST_WAVE))
	var new_best_level: int = maxi(current_best_level, maxi(level, MIN_BEST_LEVEL))
	var new_best_enemies: int = maxi(current_best_enemies, maxi(enemies_defeated, MIN_BEST_ENEMIES_DEFEATED))

	var updated: Dictionary[String, int] = {
		KEY_BEST_WAVE: new_best_wave,
		KEY_BEST_LEVEL: new_best_level,
		KEY_BEST_ENEMIES_DEFEATED: new_best_enemies,
	}

	var improved: bool = (
		new_best_wave > current_best_wave
		or new_best_level > current_best_level
		or new_best_enemies > current_best_enemies
	)
	if improved or not FileAccess.file_exists(path):
		save_data(updated, path)

	return updated


static func load_settings(path: String = SETTINGS_PATH) -> Dictionary[String, bool]:
	if not FileAccess.file_exists(path):
		return get_default_settings()

	var file: FileAccess = FileAccess.open(path, FileAccess.READ)
	if file == null:
		push_warning(
			"SaveSystem: Failed to open settings '%s' for reading (error %d); using defaults."
			% [path, FileAccess.get_open_error()]
		)
		return get_default_settings()

	var content: String = file.get_as_text()
	file.close()

	if content.strip_edges().is_empty():
		return get_default_settings()

	var json: JSON = JSON.new()
	var parse_error: Error = json.parse(content)
	if parse_error != OK:
		push_warning(
			"SaveSystem: Corrupted settings JSON in '%s' at line %d (%s); using defaults."
			% [path, json.get_error_line(), json.get_error_message()]
		)
		return get_default_settings()

	var parsed_data: Variant = json.data
	if not (parsed_data is Dictionary):
		push_warning("SaveSystem: Settings root in '%s' is not a JSON object; using defaults." % path)
		return get_default_settings()

	var parsed_dict: Dictionary = parsed_data
	var result: Dictionary[String, bool] = {
		KEY_AUDIO_MUTED: _extract_bool(parsed_dict, KEY_AUDIO_MUTED, DEFAULT_AUDIO_MUTED),
		KEY_HAPTICS_ENABLED: _extract_bool(parsed_dict, KEY_HAPTICS_ENABLED, DEFAULT_HAPTICS_ENABLED),
	}
	return result


static func save_settings(
	audio_muted: bool,
	haptics_enabled: bool,
	path: String = SETTINGS_PATH
) -> bool:
	var payload: Dictionary[String, bool] = {
		KEY_AUDIO_MUTED: audio_muted,
		KEY_HAPTICS_ENABLED: haptics_enabled,
	}

	var file: FileAccess = FileAccess.open(path, FileAccess.WRITE)
	if file == null:
		push_warning(
			"SaveSystem: Failed to open settings '%s' for writing (error %d)."
			% [path, FileAccess.get_open_error()]
		)
		return false

	var serialized: String = JSON.stringify(payload, "\t")
	file.store_string(serialized)
	file.close()
	return true


static func _extract_int_with_min(source: Dictionary, key: String, fallback: int, min_value: int = 0) -> int:
	var safe_min: int = maxi(min_value, 0)
	var safe_fallback: int = maxi(fallback, safe_min)
	if not source.has(key):
		return safe_fallback

	var raw_value: Variant = source[key]
	if raw_value is int:
		var int_value: int = raw_value
		if int_value >= safe_min:
			return int_value
		push_warning(
			"SaveSystem: Value for '%s' (%d) is below minimum %d; using fallback %d."
			% [key, int_value, safe_min, safe_fallback]
		)
		return safe_fallback

	if raw_value is float:
		var float_value: float = raw_value
		if (
			not is_nan(float_value)
			and not is_inf(float_value)
			and float_value >= float(safe_min)
			and is_equal_approx(float_value, roundf(float_value))
		):
			var rounded_value: int = int(roundf(float_value))
			if rounded_value >= safe_min:
				return rounded_value
		push_warning("SaveSystem: Invalid numeric value for '%s'; using fallback %d." % [key, safe_fallback])
		return safe_fallback

	push_warning("SaveSystem: Unexpected type for '%s'; using fallback %d." % [key, safe_fallback])
	return safe_fallback


static func _extract_bool(source: Dictionary, key: String, fallback: bool) -> bool:
	if not source.has(key):
		return fallback

	var raw_value: Variant = source[key]
	if raw_value is bool:
		return raw_value as bool

	push_warning("SaveSystem: Unexpected type for setting '%s'; using fallback %s." % [key, str(fallback)])
	return fallback
