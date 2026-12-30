class_name UIManager
extends CanvasLayer

signal start_game_requested
signal resume_requested
signal restart_requested
signal main_menu_requested
signal quit_requested
signal bindings_changed

const Cfg := preload("res://controls_config.gd")

const COL_PANEL := Color(0.075, 0.086, 0.122, 0.92)
const COL_PANEL_SOFT := Color(0.060, 0.070, 0.102, 0.80)
const COL_ROW_BG := Color(0.115, 0.128, 0.175, 0.72)
const COL_GOLD := Color(0.93, 0.78, 0.42, 1.0)
const COL_GOLD_DIM := Color(0.82, 0.66, 0.34, 0.58)
const COL_CRIMSON := Color(0.76, 0.16, 0.20, 0.98)
const COL_CRIMSON_HOVER := Color(0.90, 0.22, 0.26, 1.0)
const COL_CRIMSON_PRESS := Color(0.58, 0.11, 0.15, 1.0)
const COL_SLATE_BTN := Color(0.15, 0.17, 0.23, 0.96)
const COL_SLATE_HOVER := Color(0.22, 0.25, 0.34, 1.0)
const COL_SLATE_PRESS := Color(0.11, 0.13, 0.18, 1.0)
const COL_IVORY := Color(0.96, 0.94, 0.89, 1.0)
const COL_MUTED := Color(0.72, 0.75, 0.82, 0.92)
const COL_VICTORY := Color(0.42, 0.93, 0.56, 1.0)
const COL_DEFEAT := Color(1.0, 0.36, 0.40, 1.0)

var _start_screen: Control
var _pause_screen: Control
var _settings_screen: Control
var _game_over_screen: Control

var _sens_slider: HSlider
var _sens_value_label: Label
var _binding_buttons: Dictionary = {}
var _game_over_title: Label
var _game_over_sub: Label

var _settings_return_to: String = "start"
var _listening_action: String = ""
var _last_victory: bool = false

var _style_key_normal: StyleBoxFlat
var _style_key_hover: StyleBoxFlat
var _style_key_listening: StyleBoxFlat


func _ready() -> void:
	layer = 10
	process_mode = Node.PROCESS_MODE_ALWAYS
	Cfg.ensure_initialized()

	_init_shared_styles()
	_build_start_screen()
	_build_pause_screen()
	_build_settings_screen()
	_build_game_over_screen()
	_hide_all()
	refresh_from_config()


func _input(event: InputEvent) -> void:
	if _listening_action.is_empty():
		return

	if event is InputEventKey:
		var key_ev := event as InputEventKey
		if not key_ev.pressed or key_ev.echo:
			return

		get_viewport().set_input_as_handled()
		var code: int = key_ev.physical_keycode if key_ev.physical_keycode != KEY_NONE else key_ev.keycode
		if code == KEY_ESCAPE:
			cancel_rebind()
			return

		if Cfg.rebind_action(_listening_action, key_ev):
			_finish_rebind()
		return

	if event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if not mb.pressed:
			return
		if mb.button_index == MOUSE_BUTTON_WHEEL_UP or mb.button_index == MOUSE_BUTTON_WHEEL_DOWN or mb.button_index == MOUSE_BUTTON_WHEEL_LEFT or mb.button_index == MOUSE_BUTTON_WHEEL_RIGHT:
			return

		get_viewport().set_input_as_handled()
		if Cfg.rebind_action(_listening_action, mb):
			_finish_rebind()


func show_start_menu() -> void:
	cancel_rebind()
	_hide_all()
	_start_screen.visible = true


func show_pause_menu() -> void:
	cancel_rebind()
	_hide_all()
	_pause_screen.visible = true


func show_settings(return_to: String) -> void:
	cancel_rebind()
	_settings_return_to = return_to
	refresh_from_config()
	_hide_all()
	_settings_screen.visible = true


func show_playing() -> void:
	cancel_rebind()
	_hide_all()


func show_game_over(victory: bool) -> void:
	cancel_rebind()
	_last_victory = victory
	_hide_all()
	if victory:
		_game_over_title.text = "BOSS DERROTADO!"
		_game_over_title.add_theme_color_override("font_color", COL_VICTORY)
		_game_over_sub.text = "Pressione %s para jogar novamente" % Cfg.format_binding("restart")
	else:
		_game_over_title.text = "VOCÊ CAIU"
		_game_over_title.add_theme_color_override("font_color", COL_DEFEAT)
		_game_over_sub.text = "Pressione %s para tentar novamente" % Cfg.format_binding("restart")
	_game_over_screen.visible = true


func is_listening_for_rebind() -> bool:
	return not _listening_action.is_empty()


func is_settings_open() -> bool:
	return _settings_screen != null and _settings_screen.visible


func get_settings_return_target() -> String:
	return _settings_return_to


func cancel_rebind() -> void:
	if _listening_action.is_empty():
		return
	var prev_action := _listening_action
	_listening_action = ""
	if _binding_buttons.has(prev_action):
		var btn: Button = _binding_buttons[prev_action]
		btn.text = Cfg.format_binding(prev_action)
		btn.add_theme_stylebox_override("normal", _style_key_normal)
		btn.add_theme_stylebox_override("hover", _style_key_hover)
		btn.add_theme_stylebox_override("pressed", _style_key_normal)
		btn.add_theme_color_override("font_color", COL_GOLD)


func refresh_from_config() -> void:
	if is_instance_valid(_sens_slider):
		_sens_slider.set_value_no_signal(Cfg.mouse_sensitivity)
	if is_instance_valid(_sens_value_label):
		_sens_value_label.text = "%.4f" % Cfg.mouse_sensitivity

	for action_name in _binding_buttons.keys():
		var btn: Button = _binding_buttons[action_name]
		if action_name == _listening_action:
			continue
		btn.text = Cfg.format_binding(action_name)
		btn.add_theme_stylebox_override("normal", _style_key_normal)
		btn.add_theme_stylebox_override("hover", _style_key_hover)
		btn.add_theme_color_override("font_color", COL_GOLD)

	if is_instance_valid(_game_over_screen) and _game_over_screen.visible:
		var verb := "jogar novamente" if _last_victory else "tentar novamente"
		_game_over_sub.text = "Pressione %s para %s" % [Cfg.format_binding("restart"), verb]


func _finish_rebind() -> void:
	var rebound_action := _listening_action
	_listening_action = ""
	if _binding_buttons.has(rebound_action):
		var btn: Button = _binding_buttons[rebound_action]
		btn.text = Cfg.format_binding(rebound_action)
		btn.add_theme_stylebox_override("normal", _style_key_normal)
		btn.add_theme_stylebox_override("hover", _style_key_hover)
		btn.add_theme_stylebox_override("pressed", _style_key_normal)
		btn.add_theme_color_override("font_color", COL_GOLD)
	bindings_changed.emit()


func _hide_all() -> void:
	if is_instance_valid(_start_screen):
		_start_screen.visible = false
	if is_instance_valid(_pause_screen):
		_pause_screen.visible = false
	if is_instance_valid(_settings_screen):
		_settings_screen.visible = false
	if is_instance_valid(_game_over_screen):
		_game_over_screen.visible = false


func _init_shared_styles() -> void:
	_style_key_normal = _make_box(Color(0.11, 0.125, 0.17, 0.96), Color(0.84, 0.68, 0.34, 0.50), 1, 8, 12, 6)
	_style_key_hover = _make_box(Color(0.18, 0.20, 0.27, 1.0), COL_GOLD, 1, 8, 12, 6)
	_style_key_listening = _make_box(Color(0.42, 0.11, 0.14, 0.98), Color(1.0, 0.80, 0.38, 1.0), 2, 8, 12, 6)


func _build_start_screen() -> void:
	_start_screen = _create_overlay(Color(0.03, 0.05, 0.09, 0.32))
	add_child(_start_screen)

	var center := CenterContainer.new()
	_fill_parent(center)
	_start_screen.add_child(center)

	var card := PanelContainer.new()
	card.custom_minimum_size = Vector2(430, 0)
	card.add_theme_stylebox_override("panel", _make_box(COL_PANEL_SOFT, COL_GOLD_DIM, 2, 16, 40, 34))
	center.add_child(card)

	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 14)
	vbox.alignment = BoxContainer.ALIGNMENT_CENTER
	card.add_child(vbox)

	var eyebrow := Label.new()
	eyebrow.text = "DUELO NA ILHA CELESTE"
	eyebrow.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	eyebrow.add_theme_font_size_override("font_size", 13)
	eyebrow.add_theme_color_override("font_color", COL_GOLD)
	vbox.add_child(eyebrow)

	var title := Label.new()
	title.text = "BOSS ARENA"
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.add_theme_font_size_override("font_size", 50)
	title.add_theme_color_override("font_color", COL_IVORY)
	title.add_theme_color_override("font_shadow_color", Color(0.0, 0.0, 0.0, 0.72))
	title.add_theme_constant_override("shadow_offset_y", 4)
	vbox.add_child(title)

	var subtitle := Label.new()
	subtitle.text = "Domine a esquiva e derrube o Oni"
	subtitle.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	subtitle.add_theme_font_size_override("font_size", 15)
	subtitle.add_theme_color_override("font_color", COL_MUTED)
	vbox.add_child(subtitle)

	vbox.add_child(_create_accent_divider())

	var spacer := Control.new()
	spacer.custom_minimum_size = Vector2(0, 6)
	vbox.add_child(spacer)

	var btn_play := _create_menu_button("Jogar", true)
	btn_play.pressed.connect(func() -> void: start_game_requested.emit())
	vbox.add_child(btn_play)

	var btn_settings := _create_menu_button("Configurações", false)
	btn_settings.pressed.connect(func() -> void: show_settings("start"))
	vbox.add_child(btn_settings)

	var btn_quit := _create_menu_button("Sair", false)
	btn_quit.pressed.connect(func() -> void: quit_requested.emit())
	vbox.add_child(btn_quit)


func _build_pause_screen() -> void:
	_pause_screen = _create_overlay(Color(0.03, 0.04, 0.07, 0.62))
	add_child(_pause_screen)

	var center := CenterContainer.new()
	_fill_parent(center)
	_pause_screen.add_child(center)

	var card := PanelContainer.new()
	card.custom_minimum_size = Vector2(390, 0)
	card.add_theme_stylebox_override("panel", _make_box(COL_PANEL, COL_GOLD_DIM, 2, 16, 36, 30))
	center.add_child(card)

	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 12)
	vbox.alignment = BoxContainer.ALIGNMENT_CENTER
	card.add_child(vbox)

	var title := Label.new()
	title.text = "PAUSADO"
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.add_theme_font_size_override("font_size", 38)
	title.add_theme_color_override("font_color", COL_IVORY)
	title.add_theme_color_override("font_shadow_color", Color(0.0, 0.0, 0.0, 0.65))
	title.add_theme_constant_override("shadow_offset_y", 3)
	vbox.add_child(title)

	var sub := Label.new()
	sub.text = "Pressione Esc para continuar"
	sub.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	sub.add_theme_font_size_override("font_size", 14)
	sub.add_theme_color_override("font_color", COL_MUTED)
	vbox.add_child(sub)

	vbox.add_child(_create_accent_divider())

	var btn_resume := _create_menu_button("Continuar", true)
	btn_resume.pressed.connect(func() -> void: resume_requested.emit())
	vbox.add_child(btn_resume)

	var btn_settings := _create_menu_button("Configurações", false)
	btn_settings.pressed.connect(func() -> void: show_settings("pause"))
	vbox.add_child(btn_settings)

	var btn_restart := _create_menu_button("Reiniciar", false)
	btn_restart.pressed.connect(func() -> void: restart_requested.emit())
	vbox.add_child(btn_restart)

	var btn_menu := _create_menu_button("Menu Principal", false)
	btn_menu.pressed.connect(func() -> void: main_menu_requested.emit())
	vbox.add_child(btn_menu)


func _build_settings_screen() -> void:
	_settings_screen = _create_overlay(Color(0.03, 0.04, 0.07, 0.68))
	add_child(_settings_screen)

	var center := CenterContainer.new()
	_fill_parent(center)
	_settings_screen.add_child(center)

	var card := PanelContainer.new()
	card.custom_minimum_size = Vector2(580, 0)
	card.add_theme_stylebox_override("panel", _make_box(COL_PANEL, COL_GOLD_DIM, 2, 16, 30, 24))
	center.add_child(card)

	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 12)
	card.add_child(vbox)

	var title := Label.new()
	title.text = "CONFIGURAÇÕES"
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.add_theme_font_size_override("font_size", 30)
	title.add_theme_color_override("font_color", COL_GOLD)
	vbox.add_child(title)

	vbox.add_child(_create_accent_divider())

	# Mouse sensitivity section
	var sens_header := HBoxContainer.new()
	vbox.add_child(sens_header)

	var sens_label := Label.new()
	sens_label.text = "Sensibilidade do Mouse"
	sens_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	sens_label.add_theme_font_size_override("font_size", 16)
	sens_label.add_theme_color_override("font_color", COL_IVORY)
	sens_header.add_child(sens_label)

	_sens_value_label = Label.new()
	_sens_value_label.text = "%.4f" % Cfg.mouse_sensitivity
	_sens_value_label.add_theme_font_size_override("font_size", 15)
	_sens_value_label.add_theme_color_override("font_color", COL_GOLD)
	sens_header.add_child(_sens_value_label)

	_sens_slider = HSlider.new()
	_sens_slider.min_value = Cfg.MIN_MOUSE_SENSITIVITY
	_sens_slider.max_value = Cfg.MAX_MOUSE_SENSITIVITY
	_sens_slider.step = 0.0001
	_sens_slider.value = Cfg.mouse_sensitivity
	_sens_slider.custom_minimum_size = Vector2(0, 24)
	_sens_slider.add_theme_stylebox_override("slider", _make_box(Color(0.18, 0.20, 0.27, 1.0), Color(0.0, 0.0, 0.0, 0.0), 0, 4, 0, 4))
	_sens_slider.add_theme_stylebox_override("grabber_area", _make_box(COL_CRIMSON, Color(0.0, 0.0, 0.0, 0.0), 0, 4, 0, 4))
	_sens_slider.add_theme_stylebox_override("grabber_area_highlight", _make_box(COL_CRIMSON_HOVER, Color(0.0, 0.0, 0.0, 0.0), 0, 4, 0, 4))
	_sens_slider.value_changed.connect(_on_sensitivity_changed)
	vbox.add_child(_sens_slider)

	# Controls remapping section
	var controls_title := Label.new()
	controls_title.text = "CONTROLES (REMAPEAMENTO)"
	controls_title.add_theme_font_size_override("font_size", 14)
	controls_title.add_theme_color_override("font_color", COL_GOLD)
	vbox.add_child(controls_title)

	var scroll := ScrollContainer.new()
	scroll.custom_minimum_size = Vector2(0, 310)
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	vbox.add_child(scroll)

	var list := VBoxContainer.new()
	list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	list.add_theme_constant_override("separation", 6)
	scroll.add_child(list)

	_binding_buttons.clear()
	for action_name in Cfg.get_action_names():
		var row_panel := PanelContainer.new()
		row_panel.add_theme_stylebox_override("panel", _make_box(COL_ROW_BG, Color(1.0, 1.0, 1.0, 0.06), 1, 8, 14, 6))
		list.add_child(row_panel)

		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 12)
		row_panel.add_child(row)

		var label := Label.new()
		label.text = Cfg.get_action_label(action_name)
		label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		label.add_theme_font_size_override("font_size", 15)
		label.add_theme_color_override("font_color", COL_IVORY)
		row.add_child(label)

		var btn := Button.new()
		btn.custom_minimum_size = Vector2(180, 34)
		btn.focus_mode = Control.FOCUS_NONE
		btn.text = Cfg.format_binding(action_name)
		btn.add_theme_font_size_override("font_size", 14)
		btn.add_theme_color_override("font_color", COL_GOLD)
		btn.add_theme_color_override("font_hover_color", COL_IVORY)
		btn.add_theme_stylebox_override("normal", _style_key_normal)
		btn.add_theme_stylebox_override("hover", _style_key_hover)
		btn.add_theme_stylebox_override("pressed", _style_key_normal)
		btn.pressed.connect(_on_rebind_button_pressed.bind(action_name))
		row.add_child(btn)
		_binding_buttons[action_name] = btn

	var helper := Label.new()
	helper.text = "Clique em um botão e pressione uma tecla ou botão do mouse • Esc cancela"
	helper.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	helper.add_theme_font_size_override("font_size", 12)
	helper.add_theme_color_override("font_color", COL_MUTED)
	vbox.add_child(helper)

	var footer := HBoxContainer.new()
	footer.add_theme_constant_override("separation", 12)
	footer.alignment = BoxContainer.ALIGNMENT_CENTER
	vbox.add_child(footer)

	var btn_reset := _create_menu_button("Restaurar Padrão", false)
	btn_reset.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	btn_reset.pressed.connect(_on_reset_defaults_pressed)
	footer.add_child(btn_reset)

	var btn_back := _create_menu_button("Voltar", true)
	btn_back.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	btn_back.pressed.connect(_on_settings_back_pressed)
	footer.add_child(btn_back)


func _build_game_over_screen() -> void:
	_game_over_screen = _create_overlay(Color(0.03, 0.04, 0.07, 0.48))
	add_child(_game_over_screen)

	var center := CenterContainer.new()
	_fill_parent(center)
	_game_over_screen.add_child(center)

	var card := PanelContainer.new()
	card.custom_minimum_size = Vector2(440, 0)
	card.add_theme_stylebox_override("panel", _make_box(COL_PANEL, COL_GOLD_DIM, 2, 16, 38, 30))
	center.add_child(card)

	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 14)
	vbox.alignment = BoxContainer.ALIGNMENT_CENTER
	card.add_child(vbox)

	_game_over_title = Label.new()
	_game_over_title.text = "BOSS DERROTADO!"
	_game_over_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_game_over_title.add_theme_font_size_override("font_size", 36)
	_game_over_title.add_theme_color_override("font_shadow_color", Color(0.0, 0.0, 0.0, 0.72))
	_game_over_title.add_theme_constant_override("shadow_offset_y", 3)
	vbox.add_child(_game_over_title)

	_game_over_sub = Label.new()
	_game_over_sub.text = "Pressione R para jogar novamente"
	_game_over_sub.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_game_over_sub.add_theme_font_size_override("font_size", 15)
	_game_over_sub.add_theme_color_override("font_color", COL_MUTED)
	vbox.add_child(_game_over_sub)

	vbox.add_child(_create_accent_divider())

	var btn_retry := _create_menu_button("Jogar Novamente", true)
	btn_retry.pressed.connect(func() -> void: restart_requested.emit())
	vbox.add_child(btn_retry)

	var btn_menu := _create_menu_button("Menu Principal", false)
	btn_menu.pressed.connect(func() -> void: main_menu_requested.emit())
	vbox.add_child(btn_menu)


func _on_sensitivity_changed(value: float) -> void:
	Cfg.set_mouse_sensitivity(value, true)
	if is_instance_valid(_sens_value_label):
		_sens_value_label.text = "%.4f" % Cfg.mouse_sensitivity


func _on_rebind_button_pressed(action_name: String) -> void:
	if _listening_action == action_name:
		cancel_rebind()
		return

	cancel_rebind()
	_listening_action = action_name
	var btn: Button = _binding_buttons[action_name]
	btn.text = "Pressione tecla..."
	btn.add_theme_stylebox_override("normal", _style_key_listening)
	btn.add_theme_stylebox_override("hover", _style_key_listening)
	btn.add_theme_stylebox_override("pressed", _style_key_listening)
	btn.add_theme_color_override("font_color", COL_IVORY)


func _on_reset_defaults_pressed() -> void:
	cancel_rebind()
	Cfg.reset_defaults()
	refresh_from_config()
	bindings_changed.emit()


func _on_settings_back_pressed() -> void:
	cancel_rebind()
	if _settings_return_to == "pause":
		show_pause_menu()
	else:
		show_start_menu()


func _create_overlay(bg_color: Color) -> ColorRect:
	var overlay := ColorRect.new()
	overlay.color = bg_color
	overlay.mouse_filter = Control.MOUSE_FILTER_STOP
	_fill_parent(overlay)
	return overlay


func _fill_parent(ctrl: Control) -> void:
	ctrl.anchor_left = 0.0
	ctrl.anchor_top = 0.0
	ctrl.anchor_right = 1.0
	ctrl.anchor_bottom = 1.0
	ctrl.offset_left = 0.0
	ctrl.offset_top = 0.0
	ctrl.offset_right = 0.0
	ctrl.offset_bottom = 0.0


func _create_accent_divider() -> ColorRect:
	var bar := ColorRect.new()
	bar.custom_minimum_size = Vector2(0, 2)
	bar.color = Color(0.84, 0.24, 0.26, 0.80)
	return bar


func _create_menu_button(label_text: String, primary: bool) -> Button:
	var btn := Button.new()
	btn.text = label_text
	btn.custom_minimum_size = Vector2(0, 44)
	btn.focus_mode = Control.FOCUS_NONE
	btn.add_theme_font_size_override("font_size", 17)
	btn.add_theme_color_override("font_color", COL_IVORY)
	btn.add_theme_color_override("font_hover_color", Color(1.0, 1.0, 1.0, 1.0))
	btn.add_theme_color_override("font_pressed_color", COL_IVORY)

	if primary:
		btn.add_theme_stylebox_override("normal", _make_box(COL_CRIMSON, COL_GOLD_DIM, 1, 10, 20, 10))
		btn.add_theme_stylebox_override("hover", _make_box(COL_CRIMSON_HOVER, COL_GOLD, 1, 10, 20, 10))
		btn.add_theme_stylebox_override("pressed", _make_box(COL_CRIMSON_PRESS, COL_GOLD_DIM, 1, 10, 20, 10))
	else:
		btn.add_theme_stylebox_override("normal", _make_box(COL_SLATE_BTN, Color(0.54, 0.58, 0.70, 0.36), 1, 10, 20, 10))
		btn.add_theme_stylebox_override("hover", _make_box(COL_SLATE_HOVER, COL_GOLD_DIM, 1, 10, 20, 10))
		btn.add_theme_stylebox_override("pressed", _make_box(COL_SLATE_PRESS, Color(0.54, 0.58, 0.70, 0.36), 1, 10, 20, 10))

	return btn


func _make_box(
	bg: Color,
	border: Color,
	border_width: int,
	radius: int,
	pad_h: int,
	pad_v: int
) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = bg
	sb.border_color = border
	sb.border_width_left = border_width
	sb.border_width_right = border_width
	sb.border_width_top = border_width
	sb.border_width_bottom = border_width
	sb.corner_radius_top_left = radius
	sb.corner_radius_top_right = radius
	sb.corner_radius_bottom_left = radius
	sb.corner_radius_bottom_right = radius
	sb.content_margin_left = pad_h
	sb.content_margin_right = pad_h
	sb.content_margin_top = pad_v
	sb.content_margin_bottom = pad_v
	return sb
