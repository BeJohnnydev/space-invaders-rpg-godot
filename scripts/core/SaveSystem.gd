class_name SaveSystem
extends RefCounted

const SAVE_PATH: String = "user://save_data.json"
const KEY_BEST_WAVE: String = "best_wave"
const KEY_BEST_LEVEL: String = "best_level"

const DEFAULT_BEST_WAVE: int = 1
const DEFAULT_BEST_LEVEL: int = 1
const MIN_BEST_WAVE: int = 1
const MIN_BEST_LEVEL: int = 1


static func get_default_data() -> Dictionary[String, int]:
	var defaults: Dictionary[String, int] = {
		KEY_BEST_WAVE: DEFAULT_BEST_WAVE,
		KEY_BEST_LEVEL: DEFAULT_BEST_LEVEL,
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
		KEY_BEST_WAVE: _extract_positive_int(parsed_dict, KEY_BEST_WAVE, DEFAULT_BEST_WAVE, MIN_BEST_WAVE),
		KEY_BEST_LEVEL: _extract_positive_int(parsed_dict, KEY_BEST_LEVEL, DEFAULT_BEST_LEVEL, MIN_BEST_LEVEL),
	}
	return result


static func save_data(data: Dictionary, path: String = SAVE_PATH) -> bool:
	var payload: Dictionary[String, int] = {
		KEY_BEST_WAVE: _extract_positive_int(data, KEY_BEST_WAVE, DEFAULT_BEST_WAVE, MIN_BEST_WAVE),
		KEY_BEST_LEVEL: _extract_positive_int(data, KEY_BEST_LEVEL, DEFAULT_BEST_LEVEL, MIN_BEST_LEVEL),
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


static func save_records(best_wave: int, best_level: int, path: String = SAVE_PATH) -> bool:
	var payload: Dictionary[String, int] = {
		KEY_BEST_WAVE: maxi(best_wave, MIN_BEST_WAVE),
		KEY_BEST_LEVEL: maxi(best_level, MIN_BEST_LEVEL),
	}
	return save_data(payload, path)


static func update_best_records(wave: int, level: int, path: String = SAVE_PATH) -> Dictionary[String, int]:
	var current: Dictionary[String, int] = load_data(path)
	var current_best_wave: int = maxi(current[KEY_BEST_WAVE], MIN_BEST_WAVE)
	var current_best_level: int = maxi(current[KEY_BEST_LEVEL], MIN_BEST_LEVEL)

	var new_best_wave: int = maxi(current_best_wave, maxi(wave, MIN_BEST_WAVE))
	var new_best_level: int = maxi(current_best_level, maxi(level, MIN_BEST_LEVEL))

	var updated: Dictionary[String, int] = {
		KEY_BEST_WAVE: new_best_wave,
		KEY_BEST_LEVEL: new_best_level,
	}

	if new_best_wave > current_best_wave or new_best_level > current_best_level or not FileAccess.file_exists(path):
		save_data(updated, path)

	return updated


static func _extract_positive_int(source: Dictionary, key: String, fallback: int, min_value: int = 1) -> int:
	var safe_min: int = maxi(min_value, 1)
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
