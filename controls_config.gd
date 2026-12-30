class_name ControlsConfig
extends RefCounted

const SETTINGS_PATH := "user://settings.cfg"
const DEFAULT_MOUSE_SENSITIVITY := 0.0032
const MIN_MOUSE_SENSITIVITY := 0.001
const MAX_MOUSE_SENSITIVITY := 0.008

const ACTION_ORDER: Array[String] = [
	"move_forward",
	"move_back",
	"move_left",
	"move_right",
	"jump",
	"dash",
	"attack",
	"restart",
	"toggle_test_mode",
]

const ACTION_LABELS: Dictionary = {
	"move_forward": "Mover Frente",
	"move_back": "Mover Trás",
	"move_left": "Mover Esquerda",
	"move_right": "Mover Direita",
	"jump": "Pular",
	"dash": "Esquivar",
	"attack": "Atacar",
	"restart": "Reiniciar Luta",
	"toggle_test_mode": "Modo Teste / Parar Boss",
}

# Each entry: { "primary": { "type": "key"|"mouse", "code": int }, "secondary": optional dict }
const DEFAULT_BINDINGS: Dictionary = {
	"move_forward": {
		"primary": {"type": "key", "code": KEY_W},
		"secondary": {"type": "key", "code": KEY_UP},
	},
	"move_back": {
		"primary": {"type": "key", "code": KEY_S},
		"secondary": {"type": "key", "code": KEY_DOWN},
	},
	"move_left": {
		"primary": {"type": "key", "code": KEY_A},
		"secondary": {"type": "key", "code": KEY_LEFT},
	},
	"move_right": {
		"primary": {"type": "key", "code": KEY_D},
		"secondary": {"type": "key", "code": KEY_RIGHT},
	},
	"jump": {
		"primary": {"type": "key", "code": KEY_SPACE},
	},
	"dash": {
		"primary": {"type": "key", "code": KEY_SHIFT},
	},
	"attack": {
		"primary": {"type": "mouse", "code": MOUSE_BUTTON_LEFT},
		"secondary": {"type": "key", "code": KEY_J},
	},
	"restart": {
		"primary": {"type": "key", "code": KEY_R},
	},
	"toggle_test_mode": {
		"primary": {"type": "key", "code": KEY_P},
	},
}

static var mouse_sensitivity: float = DEFAULT_MOUSE_SENSITIVITY
static var skip_main_menu_once: bool = false
static var _initialized: bool = false


static func ensure_initialized() -> void:
	var any_missing := false
	for action_name in ACTION_ORDER:
		if not InputMap.has_action(action_name):
			any_missing = true
			break

	if _initialized and not any_missing:
		return

	_register_defaults()
	_load_settings()
	_initialized = true


static func get_action_names() -> Array[String]:
	return ACTION_ORDER.duplicate()


static func get_action_label(action_name: String) -> String:
	return String(ACTION_LABELS.get(action_name, action_name))


static func set_mouse_sensitivity(value: float, save_now: bool = true) -> void:
	mouse_sensitivity = clampf(value, MIN_MOUSE_SENSITIVITY, MAX_MOUSE_SENSITIVITY)
	if save_now:
		save_settings()


static func rebind_action(action_name: String, event: InputEvent) -> bool:
	ensure_initialized()
	if not DEFAULT_BINDINGS.has(action_name):
		return false

	var spec := _event_to_spec(event)
	if spec.is_empty():
		return false

	_apply_action_spec(action_name, spec)
	save_settings()
	return true


static func reset_defaults() -> void:
	mouse_sensitivity = DEFAULT_MOUSE_SENSITIVITY
	_register_defaults()
	_initialized = true
	save_settings()


static func format_binding(action_name: String) -> String:
	ensure_initialized()
	if not InputMap.has_action(action_name):
		return "-"
	var events := InputMap.action_get_events(action_name)
	if events.is_empty():
		return "Sem tecla"
	return format_event(events[0])


static func format_event(event: InputEvent) -> String:
	if event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		match mb.button_index:
			MOUSE_BUTTON_LEFT:
				return "Clique Esq."
			MOUSE_BUTTON_RIGHT:
				return "Clique Dir."
			MOUSE_BUTTON_MIDDLE:
				return "Botão Meio"
			MOUSE_BUTTON_WHEEL_UP:
				return "Scroll ↑"
			MOUSE_BUTTON_WHEEL_DOWN:
				return "Scroll ↓"
			MOUSE_BUTTON_XBUTTON1:
				return "Mouse 4"
			MOUSE_BUTTON_XBUTTON2:
				return "Mouse 5"
			_:
				return "Mouse %d" % int(mb.button_index)

	if event is InputEventKey:
		var key_ev := event as InputEventKey
		var code: int = key_ev.physical_keycode if key_ev.physical_keycode != KEY_NONE else key_ev.keycode
		match code:
			KEY_SPACE:
				return "Espaço"
			KEY_SHIFT:
				return "Shift"
			KEY_CTRL:
				return "Ctrl"
			KEY_ALT:
				return "Alt"
			KEY_META:
				return "Super"
			KEY_TAB:
				return "Tab"
			KEY_ENTER, KEY_KP_ENTER:
				return "Enter"
			KEY_BACKSPACE:
				return "Backspace"
			KEY_ESCAPE:
				return "Esc"
			KEY_CAPSLOCK:
				return "Caps Lock"
			KEY_DELETE:
				return "Delete"
			KEY_INSERT:
				return "Insert"
			KEY_HOME:
				return "Home"
			KEY_END:
				return "End"
			KEY_PAGEUP:
				return "PgUp"
			KEY_PAGEDOWN:
				return "PgDn"
			KEY_UP:
				return "Seta ↑"
			KEY_DOWN:
				return "Seta ↓"
			KEY_LEFT:
				return "Seta ←"
			KEY_RIGHT:
				return "Seta →"
			_:
				var raw := OS.get_keycode_string(code as Key)
				return raw if not raw.is_empty() else "Tecla %d" % code

	return "-"


static func get_controls_hint_text() -> String:
	ensure_initialized()
	var move_keys := "%s%s%s%s" % [
		format_binding("move_forward"),
		format_binding("move_left"),
		format_binding("move_back"),
		format_binding("move_right"),
	]
	if move_keys.length() > 8:
		move_keys = "%s/%s/%s/%s" % [
			format_binding("move_forward"),
			format_binding("move_left"),
			format_binding("move_back"),
			format_binding("move_right"),
		]
	return "%s: Mover | %s: Pular | %s: Esquivar | %s: Atacar | %s: Reiniciar | %s: Teste | Esc: Pausa" % [
		move_keys,
		format_binding("jump"),
		format_binding("dash"),
		format_binding("attack"),
		format_binding("restart"),
		format_binding("toggle_test_mode"),
	]


static func save_settings() -> void:
	var cfg := ConfigFile.new()
	cfg.set_value("controls", "mouse_sensitivity", mouse_sensitivity)

	for action_name in ACTION_ORDER:
		if not InputMap.has_action(action_name):
			continue
		var events := InputMap.action_get_events(action_name)
		if events.is_empty():
			continue
		var spec := _event_to_spec(events[0])
		if not spec.is_empty():
			cfg.set_value("bindings", action_name, spec)

	cfg.save(SETTINGS_PATH)


static func _load_settings() -> void:
	var cfg := ConfigFile.new()
	var err := cfg.load(SETTINGS_PATH)
	if err != OK:
		return

	var saved_sens: float = float(cfg.get_value("controls", "mouse_sensitivity", DEFAULT_MOUSE_SENSITIVITY))
	mouse_sensitivity = clampf(saved_sens, MIN_MOUSE_SENSITIVITY, MAX_MOUSE_SENSITIVITY)

	for action_name in ACTION_ORDER:
		if not cfg.has_section_key("bindings", action_name):
			continue
		var raw_spec: Variant = cfg.get_value("bindings", action_name)
		if raw_spec is Dictionary:
			_apply_action_spec(action_name, raw_spec as Dictionary)


static func _register_defaults() -> void:
	for action_name in ACTION_ORDER:
		if not InputMap.has_action(action_name):
			InputMap.add_action(action_name)
		else:
			InputMap.action_erase_events(action_name)

		var def: Dictionary = DEFAULT_BINDINGS[action_name]
		var primary_ev := _spec_to_event(def["primary"] as Dictionary)
		if primary_ev != null:
			InputMap.action_add_event(action_name, primary_ev)
		if def.has("secondary"):
			var secondary_ev := _spec_to_event(def["secondary"] as Dictionary)
			if secondary_ev != null:
				InputMap.action_add_event(action_name, secondary_ev)


static func _apply_action_spec(action_name: String, primary_spec: Dictionary) -> void:
	var primary_ev := _spec_to_event(primary_spec)
	if primary_ev == null:
		return

	if not InputMap.has_action(action_name):
		InputMap.add_action(action_name)
	else:
		InputMap.action_erase_events(action_name)

	InputMap.action_add_event(action_name, primary_ev)

	# Keep the default secondary binding when it does not collide with the new primary.
	var def: Dictionary = DEFAULT_BINDINGS.get(action_name, {})
	if def.has("secondary"):
		var secondary_spec: Dictionary = def["secondary"]
		if not _specs_equal(primary_spec, secondary_spec):
			var secondary_ev := _spec_to_event(secondary_spec)
			if secondary_ev != null:
				InputMap.action_add_event(action_name, secondary_ev)


static func _event_to_spec(event: InputEvent) -> Dictionary:
	if event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if mb.button_index == MOUSE_BUTTON_WHEEL_UP or mb.button_index == MOUSE_BUTTON_WHEEL_DOWN or mb.button_index == MOUSE_BUTTON_WHEEL_LEFT or mb.button_index == MOUSE_BUTTON_WHEEL_RIGHT:
			return {}
		return {"type": "mouse", "code": int(mb.button_index)}

	if event is InputEventKey:
		var key_ev := event as InputEventKey
		var code: int = key_ev.physical_keycode if key_ev.physical_keycode != KEY_NONE else key_ev.keycode
		if code == KEY_NONE:
			return {}
		return {"type": "key", "code": code}

	return {}


static func _spec_to_event(spec: Dictionary) -> InputEvent:
	var ev_type := String(spec.get("type", ""))
	var code := int(spec.get("code", 0))
	if code == 0:
		return null

	if ev_type == "key":
		var key_ev := InputEventKey.new()
		key_ev.physical_keycode = code as Key
		return key_ev

	if ev_type == "mouse":
		var mb := InputEventMouseButton.new()
		mb.button_index = code as MouseButton
		return mb

	return null


static func _specs_equal(a: Dictionary, b: Dictionary) -> bool:
	return String(a.get("type", "")) == String(b.get("type", "")) and int(a.get("code", -1)) == int(b.get("code", -2))
