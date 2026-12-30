extends Node3D

const Cfg := preload("res://controls_config.gd")

enum GameState {
	START_MENU,
	PLAYING,
	PAUSED,
	GAME_OVER,
}

@onready var platform: StaticBody3D = $Platform
@onready var player: CharacterBody3D = $Player
@onready var boss: CharacterBody3D = $Boss
@onready var camera_rig: Node3D = $CameraRig
@onready var camera: Camera3D = $CameraRig/Camera3D

@onready var hud: CanvasLayer = $HUD
@onready var margin_player: MarginContainer = $HUD/MarginPlayer
@onready var player_hp_bar: ProgressBar = $HUD/MarginPlayer/VBoxPlayer/PlayerHPBar
@onready var player_hp_label: Label = $HUD/MarginPlayer/VBoxPlayer/PlayerHPLabel
@onready var margin_controls: MarginContainer = $HUD/MarginControls
@onready var controls_hint: Label = $HUD/MarginControls/ControlsHint
@onready var margin_boss: MarginContainer = $HUD/MarginBoss
@onready var boss_hp_bar: ProgressBar = $HUD/MarginBoss/VBoxBoss/BossHPBar
@onready var boss_hp_label: Label = $HUD/MarginBoss/VBoxBoss/BossHPLabel
@onready var status_panel: PanelContainer = $HUD/StatusPanel
@onready var crosshair: Control = $HUD/Crosshair
@onready var crosshair_dot: ColorRect = $HUD/Crosshair/Dot
@onready var ui_manager: CanvasLayer = $UIManager

var state: GameState = GameState.START_MENU
var game_over := false
var test_mode := false
var cam_yaw := 0.0
var cam_pitch := -0.28
var cam_distance := 8.0
var shake_strength := 0.0
var cam_base_offset := Vector3.ZERO
var _menu_orbit_angle := 0.55
var _test_mode_badge: PanelContainer
var _test_mode_label: Label
var _player_hp_fill: StyleBoxFlat
var _boss_hp_fill: StyleBoxFlat


func _ready() -> void:
	Cfg.ensure_initialized()

	# Keep main running to drive the start-menu orbit camera and Esc handling,
	# while gameplay actors freeze cleanly whenever get_tree().paused is true.
	process_mode = Node.PROCESS_MODE_ALWAYS
	platform.process_mode = Node.PROCESS_MODE_PAUSABLE
	player.process_mode = Node.PROCESS_MODE_PAUSABLE
	boss.process_mode = Node.PROCESS_MODE_PAUSABLE

	player.hp_changed.connect(_on_player_hp_changed)
	player.died.connect(_on_player_died)
	player.attack_hit.connect(_on_impact)

	boss.hp_changed.connect(_on_boss_hp_changed)
	boss.died.connect(_on_boss_died)
	boss.slam_impact.connect(_on_boss_slam)

	ui_manager.start_game_requested.connect(_start_game)
	ui_manager.resume_requested.connect(_resume_game)
	ui_manager.restart_requested.connect(_restart_match)
	ui_manager.main_menu_requested.connect(_return_to_main_menu)
	ui_manager.quit_requested.connect(func() -> void: get_tree().quit())
	ui_manager.bindings_changed.connect(_refresh_controls_hint)

	player.setup(boss, camera)
	boss.setup(player)

	_style_hud()
	_build_test_mode_badge()
	_refresh_controls_hint()

	player_hp_bar.max_value = player.max_hp
	player_hp_bar.value = player.hp
	boss_hp_bar.max_value = boss.max_hp
	boss_hp_bar.value = boss.hp
	_on_player_hp_changed(player.hp, player.max_hp)
	_on_boss_hp_changed(boss.hp, boss.max_hp)

	status_panel.visible = false

	if Cfg.skip_main_menu_once:
		Cfg.skip_main_menu_once = false
		_start_game()
	else:
		_enter_start_menu()


func _unhandled_input(event: InputEvent) -> void:
	if ui_manager.is_listening_for_rebind():
		return

	if event is InputEventKey:
		var key_ev := event as InputEventKey
		if key_ev.pressed and not key_ev.echo and key_ev.physical_keycode == KEY_ESCAPE:
			_handle_escape()
			get_viewport().set_input_as_handled()
			return

	if (state == GameState.PLAYING or state == GameState.GAME_OVER) and event.is_action_pressed("restart"):
		_restart_match()
		get_viewport().set_input_as_handled()
		return

	if state != GameState.PLAYING:
		return

	if event.is_action_pressed("toggle_test_mode"):
		_toggle_test_mode()
		get_viewport().set_input_as_handled()
		return

	if test_mode and event is InputEventKey:
		var test_key := event as InputEventKey
		if test_key.pressed and not test_key.echo:
			var code: int = test_key.physical_keycode if test_key.physical_keycode != KEY_NONE else test_key.keycode
			var attack_id := 0
			match code:
				KEY_1, KEY_KP_1:
					attack_id = 1
				KEY_2, KEY_KP_2:
					attack_id = 2
				KEY_3, KEY_KP_3:
					attack_id = 3
			if attack_id > 0:
				if is_instance_valid(boss) and boss.has_method("trigger_test_attack"):
					boss.trigger_test_attack(attack_id)
				get_viewport().set_input_as_handled()
				return

	if event is InputEventMouseButton and event.pressed:
		if event.button_index == MOUSE_BUTTON_WHEEL_UP:
			cam_distance = clampf(cam_distance - 0.8, 4.0, 14.0)
			return
		if event.button_index == MOUSE_BUTTON_WHEEL_DOWN:
			cam_distance = clampf(cam_distance + 0.8, 4.0, 14.0)
			return
		if event.button_index == MOUSE_BUTTON_LEFT and Input.mouse_mode != Input.MOUSE_MODE_CAPTURED:
			Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
			get_viewport().set_input_as_handled()
			return

	if event is InputEventMouseMotion and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
		var sens: float = Cfg.mouse_sensitivity
		cam_yaw -= event.relative.x * sens
		cam_pitch = clampf(cam_pitch - event.relative.y * sens, -1.05, 0.35)


func _process(delta: float) -> void:
	if state == GameState.START_MENU:
		_menu_orbit_angle += delta * 0.16
		_update_menu_camera()
		return

	if state == GameState.PAUSED:
		return

	if shake_strength > 0.0:
		shake_strength = maxf(0.0, shake_strength - delta * 2.5)
		cam_base_offset = Vector3(
			randf_range(-1.0, 1.0) * shake_strength * 0.25,
			randf_range(-1.0, 1.0) * shake_strength * 0.25,
			0.0
		)
	else:
		cam_base_offset = Vector3.ZERO

	_update_camera(delta)


func _handle_escape() -> void:
	match state:
		GameState.PLAYING:
			_pause_game()
		GameState.PAUSED:
			if ui_manager.is_settings_open():
				ui_manager.show_pause_menu()
			else:
				_resume_game()
		GameState.START_MENU:
			if ui_manager.is_settings_open():
				ui_manager.show_start_menu()
		GameState.GAME_OVER:
			pass


func _enter_start_menu() -> void:
	state = GameState.START_MENU
	game_over = false
	get_tree().paused = true
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	_set_hud_visible(false, false)
	ui_manager.show_start_menu()
	_update_menu_camera()


func _start_game() -> void:
	state = GameState.PLAYING
	game_over = false
	get_tree().paused = false
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	_set_hud_visible(true, true)
	ui_manager.show_playing()
	_update_camera(1.0)


func _pause_game() -> void:
	if state != GameState.PLAYING:
		return
	state = GameState.PAUSED
	get_tree().paused = true
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	_set_hud_visible(true, false)
	ui_manager.show_pause_menu()


func _resume_game() -> void:
	if state != GameState.PAUSED:
		return
	state = GameState.PLAYING
	get_tree().paused = false
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	_set_hud_visible(true, true)
	ui_manager.show_playing()


func _restart_match() -> void:
	Cfg.skip_main_menu_once = true
	get_tree().paused = false
	get_tree().reload_current_scene()


func _return_to_main_menu() -> void:
	Cfg.skip_main_menu_once = false
	get_tree().paused = false
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	get_tree().reload_current_scene()


func _set_hud_visible(show_bars: bool, show_crosshair: bool) -> void:
	margin_player.visible = show_bars
	margin_boss.visible = show_bars
	margin_controls.visible = show_bars
	crosshair.visible = show_crosshair
	status_panel.visible = false
	if is_instance_valid(_test_mode_badge):
		_test_mode_badge.visible = test_mode and show_bars and not game_over


func _toggle_test_mode() -> void:
	test_mode = not test_mode
	if is_instance_valid(boss) and boss.has_method("set_test_mode"):
		boss.set_test_mode(test_mode)
	_refresh_test_mode_badge()
	if is_instance_valid(_test_mode_badge):
		_test_mode_badge.visible = test_mode and state == GameState.PLAYING and not game_over


func _build_test_mode_badge() -> void:
	_test_mode_badge = PanelContainer.new()
	_test_mode_badge.name = "TestModeBadge"
	_test_mode_badge.visible = false
	_test_mode_badge.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_test_mode_badge.anchor_left = 0.5
	_test_mode_badge.anchor_right = 0.5
	_test_mode_badge.anchor_top = 0.0
	_test_mode_badge.anchor_bottom = 0.0
	_test_mode_badge.offset_left = -330.0
	_test_mode_badge.offset_right = 330.0
	_test_mode_badge.offset_top = 86.0
	_test_mode_badge.offset_bottom = 118.0
	_test_mode_badge.grow_horizontal = Control.GROW_DIRECTION_BOTH

	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.085, 0.095, 0.135, 0.88)
	sb.border_color = Color(0.93, 0.78, 0.42, 0.82)
	sb.border_width_left = 1
	sb.border_width_right = 1
	sb.border_width_top = 1
	sb.border_width_bottom = 1
	sb.corner_radius_top_left = 8
	sb.corner_radius_top_right = 8
	sb.corner_radius_bottom_left = 8
	sb.corner_radius_bottom_right = 8
	sb.content_margin_left = 14
	sb.content_margin_right = 14
	sb.content_margin_top = 5
	sb.content_margin_bottom = 5
	_test_mode_badge.add_theme_stylebox_override("panel", sb)

	_test_mode_label = Label.new()
	_test_mode_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_test_mode_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_test_mode_label.add_theme_font_size_override("font_size", 13)
	_test_mode_label.add_theme_color_override("font_color", Color(0.96, 0.84, 0.48, 1.0))
	_test_mode_label.add_theme_color_override("font_shadow_color", Color(0.0, 0.0, 0.0, 0.72))
	_test_mode_label.add_theme_constant_override("shadow_offset_y", 1)
	_test_mode_badge.add_child(_test_mode_label)
	hud.add_child(_test_mode_badge)
	_refresh_test_mode_badge()


func _refresh_test_mode_badge() -> void:
	if is_instance_valid(_test_mode_label):
		_test_mode_label.text = "MODO TESTE ATIVO — Boss parado | [1] Slam  [2] Combo 2 Hits  [3] Investida  [%s] Voltar" % Cfg.format_binding("toggle_test_mode")


func _refresh_controls_hint() -> void:
	if is_instance_valid(controls_hint):
		controls_hint.text = Cfg.get_controls_hint_text()
	_refresh_test_mode_badge()


func _style_hud() -> void:
	var bar_bg := StyleBoxFlat.new()
	bar_bg.bg_color = Color(0.055, 0.064, 0.095, 0.82)
	bar_bg.border_color = Color(0.84, 0.68, 0.34, 0.52)
	bar_bg.border_width_left = 1
	bar_bg.border_width_right = 1
	bar_bg.border_width_top = 1
	bar_bg.border_width_bottom = 1
	bar_bg.corner_radius_top_left = 5
	bar_bg.corner_radius_top_right = 5
	bar_bg.corner_radius_bottom_left = 5
	bar_bg.corner_radius_bottom_right = 5

	_player_hp_fill = StyleBoxFlat.new()
	_player_hp_fill.bg_color = Color(0.18, 0.82, 0.36, 0.96)
	_player_hp_fill.corner_radius_top_left = 4
	_player_hp_fill.corner_radius_top_right = 4
	_player_hp_fill.corner_radius_bottom_left = 4
	_player_hp_fill.corner_radius_bottom_right = 4

	_boss_hp_fill = StyleBoxFlat.new()
	_boss_hp_fill.bg_color = Color(0.58, 0.20, 0.88, 0.96)
	_boss_hp_fill.corner_radius_top_left = 4
	_boss_hp_fill.corner_radius_top_right = 4
	_boss_hp_fill.corner_radius_bottom_left = 4
	_boss_hp_fill.corner_radius_bottom_right = 4

	player_hp_bar.add_theme_stylebox_override("background", bar_bg)
	player_hp_bar.add_theme_stylebox_override("fill", _player_hp_fill)
	boss_hp_bar.add_theme_stylebox_override("background", bar_bg)
	boss_hp_bar.add_theme_stylebox_override("fill", _boss_hp_fill)

	for lbl in [player_hp_label, boss_hp_label]:
		lbl.add_theme_color_override("font_color", Color(0.97, 0.95, 0.90, 1.0))
		lbl.add_theme_color_override("font_shadow_color", Color(0.0, 0.0, 0.0, 0.78))
		lbl.add_theme_constant_override("shadow_offset_y", 2)

	controls_hint.add_theme_color_override("font_color", Color(0.95, 0.94, 0.90, 0.92))
	controls_hint.add_theme_color_override("font_shadow_color", Color(0.0, 0.0, 0.0, 0.80))
	controls_hint.add_theme_constant_override("shadow_offset_y", 1)


func _update_menu_camera() -> void:
	var focus := Vector3(0.0, 1.8, -0.5)
	var radius := 16.8
	var height := 6.6 + sin(_menu_orbit_angle * 0.6) * 0.45
	camera_rig.global_position = Vector3(
		sin(_menu_orbit_angle) * radius,
		height,
		cos(_menu_orbit_angle) * radius
	)
	camera.look_at(focus, Vector3.UP)


func _update_camera(delta: float) -> void:
	if not is_instance_valid(player):
		return

	var pivot := player.global_position + Vector3(0.0, 1.85, 0.0)
	var rot_basis := Basis(Vector3.UP, cam_yaw) * Basis(Vector3.RIGHT, cam_pitch)
	var desired_cam_pos := pivot + rot_basis * Vector3(0.0, 0.0, cam_distance)

	var t := clampf(delta * 16.0, 0.0, 1.0)
	camera_rig.global_position = camera_rig.global_position.lerp(desired_cam_pos, t) + cam_base_offset
	camera.look_at(pivot, Vector3.UP)

	# Subtle crosshair color feedback when aiming toward the boss
	if is_instance_valid(crosshair) and state == GameState.PLAYING:
		crosshair.visible = not game_over
		if is_instance_valid(boss) and not boss.is_dead:
			var aim_dir := -camera.global_transform.basis.z
			var to_boss := (boss.global_position + Vector3(0.0, 1.6, 0.0) - camera.global_position).normalized()
			var aiming_at_boss := aim_dir.dot(to_boss) > 0.965
			var tint := Color(1.0, 0.35, 0.32, 0.95) if aiming_at_boss else Color(1.0, 1.0, 1.0, 0.85)
			crosshair_dot.color = tint
			for child in crosshair.get_children():
				if child is ColorRect and child != crosshair_dot:
					child.color = Color(tint.r, tint.g, tint.b, 0.72)


func _on_player_hp_changed(current: float, maximum: float) -> void:
	player_hp_bar.max_value = maximum
	player_hp_bar.value = current
	player_hp_label.text = "JOGADOR  %d / %d" % [ceili(maxf(0.0, current)), int(maximum)]
	if _player_hp_fill != null:
		var ratio := clampf(current / maxf(1.0, maximum), 0.0, 1.0)
		var col_full := Color(0.18, 0.82, 0.36, 0.96)
		var col_mid := Color(0.95, 0.72, 0.14, 0.96)
		var col_low := Color(0.92, 0.18, 0.20, 0.96)
		_player_hp_fill.bg_color = col_mid.lerp(col_full, (ratio - 0.5) * 2.0) if ratio >= 0.5 else col_low.lerp(col_mid, ratio * 2.0)


func _on_boss_hp_changed(current: float, maximum: float) -> void:
	boss_hp_bar.max_value = maximum
	boss_hp_bar.value = current
	boss_hp_label.text = "BOSS  %d / %d" % [ceili(maxf(0.0, current)), int(maximum)]
	if _boss_hp_fill != null:
		var ratio := clampf(current / maxf(1.0, maximum), 0.0, 1.0)
		var col_full := Color(0.58, 0.20, 0.88, 0.96)
		var col_low := Color(0.90, 0.14, 0.18, 0.96)
		_boss_hp_fill.bg_color = col_low.lerp(col_full, ratio)


func _on_impact() -> void:
	shake_strength = maxf(shake_strength, 0.65)


func _on_boss_slam() -> void:
	shake_strength = maxf(shake_strength, 1.35)


func _on_player_died() -> void:
	if game_over:
		return
	game_over = true
	state = GameState.GAME_OVER
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	_set_hud_visible(true, false)
	ui_manager.show_game_over(false)


func _on_boss_died() -> void:
	if game_over:
		return
	game_over = true
	state = GameState.GAME_OVER
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	_set_hud_visible(true, false)
	ui_manager.show_game_over(true)
