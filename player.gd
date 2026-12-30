extends CharacterBody3D

signal hp_changed(current: float, maximum: float)
signal died
signal attack_hit

@export var max_hp := 100.0
@export var move_speed := 7.0
@export var jump_velocity := 9.2
@export var dash_speed := 17.5
@export var attack_damage := 18.0
@export var attack_range := 3.2

var hp := 100.0
var is_dead := false
var gravity := 24.0

var boss_ref: CharacterBody3D
var camera_ref: Camera3D

# Articulated joint hierarchy:
# visual_root
# ├── left_leg_pivot (hip) -> left_knee_pivot -> shin + tabi boot
# ├── right_leg_pivot (hip) -> right_knee_pivot -> shin + tabi boot
# ├── upper_body_pivot (waist/spine at y = 0.78)
# │   ├── obi, front flap, torso, mantle, collar straps, back scabbard
# │   ├── tail_pivots (2 trailing crimson ribbons)
# │   ├── head_pivot (hood, peak, mask, eye slit, eyes, brows)
# │   ├── left_arm_pivot (shoulder) -> left_elbow_pivot -> cuff, forearm, hand
# │   └── right_arm_pivot (shoulder) -> right_elbow_pivot -> cuff, forearm, hand, katana
# └── slash_mesh (dynamic combo arc)
var visual_root: Node3D
var upper_body_pivot: Node3D
var head_pivot: Node3D
var left_arm_pivot: Node3D
var left_elbow_pivot: Node3D
var right_arm_pivot: Node3D
var right_elbow_pivot: Node3D
var left_leg_pivot: Node3D
var left_knee_pivot: Node3D
var right_leg_pivot: Node3D
var right_knee_pivot: Node3D
var tail_pivots: Array[Node3D] = []
var slash_mesh: MeshInstance3D
var slash_mat: StandardMaterial3D
var body_mat: StandardMaterial3D
var base_body_color := Color(0.11, 0.12, 0.16)

# Rotation sign reference (Godot right-handed, -Z = forward, +X = right, +Y = up):
# - Around +X (right-hand rule): +rot.x moves -Y toward -Z (forward) and +Y toward +Z (backward).
#   • Elbow bend (forearm curls forward toward -Z): +rotation.x
#   • Knee bend (shin curls backward toward +Z): -rotation.x
#   • Hip/shoulder forward swing (-Y toward -Z): +rotation.x
#   • Upper body forward lean (+Y toward -Z): -rotation.x
# - Around +Y: +rot.y turns front (-Z) left toward -X; -rot.y turns front right toward +X.
# - Around +Z: +rot.z swings hanging limb outward to +X (right); -rot.z outward to -X (left).

var dash_timer := 0.0
var dash_cooldown := 0.0
var dash_dir := Vector3.FORWARD

# 3-hit katana combo state
var combo_step := 0
var combo_reset_timer := 0.0
var attack_queued := false
var attack_timer := 0.0
var attack_duration := 0.24
var attack_cooldown := 0.0
var attack_did_hit := false
var attack_dir := Vector3.FORWARD
var attack_lunge_speed := 0.0

var hit_flash_timer := 0.0
var invuln_timer := 0.0
var walk_phase := 0.0
var idle_time := 0.0
var knockback_vel := Vector3.ZERO


func _ready() -> void:
	hp = max_hp
	_build_visual()


func setup(boss: CharacterBody3D, camera: Camera3D) -> void:
	boss_ref = boss
	camera_ref = camera


func _build_visual() -> void:
	visual_root = Node3D.new()
	visual_root.name = "Visual"
	add_child(visual_root)

	# Stylized low-poly ninja materials (lightweight primitives only)
	body_mat = StandardMaterial3D.new()
	body_mat.albedo_color = base_body_color
	body_mat.roughness = 0.88

	var cloth_alt_mat := StandardMaterial3D.new()
	cloth_alt_mat.albedo_color = Color(0.16, 0.18, 0.23)
	cloth_alt_mat.roughness = 0.9

	var sash_mat := StandardMaterial3D.new()
	sash_mat.albedo_color = Color(0.58, 0.12, 0.18)
	sash_mat.roughness = 0.78

	var skin_mat := StandardMaterial3D.new()
	skin_mat.albedo_color = Color(0.95, 0.73, 0.58)
	skin_mat.roughness = 0.65

	var eye_white_mat := StandardMaterial3D.new()
	eye_white_mat.albedo_color = Color(0.98, 0.98, 1.0)
	eye_white_mat.roughness = 0.3

	var eye_dark_mat := StandardMaterial3D.new()
	eye_dark_mat.albedo_color = Color(0.05, 0.05, 0.07)
	eye_dark_mat.roughness = 0.2

	var blade_mat := StandardMaterial3D.new()
	blade_mat.albedo_color = Color(0.86, 0.90, 0.95)
	blade_mat.metallic = 0.85
	blade_mat.roughness = 0.22

	var guard_mat := StandardMaterial3D.new()
	guard_mat.albedo_color = Color(0.24, 0.24, 0.28)
	guard_mat.metallic = 0.7
	guard_mat.roughness = 0.35

	# --- Legs (hip -> baggy thigh -> knee pivot -> slim shin + tabi boot) ---
	# Hip at y = 0.72, knee at y = -0.36, foot bottom at y = -0.36 => standing flush at y = 0.0.
	var leg_hip_positions: Array[Vector3] = [
		Vector3(-0.18, 0.72, 0.0),
		Vector3(0.18, 0.72, 0.0),
	]
	for i in range(2):
		var leg_pivot := Node3D.new()
		leg_pivot.position = leg_hip_positions[i]
		visual_root.add_child(leg_pivot)

		var thigh := MeshInstance3D.new()
		var thigh_mesh := CylinderMesh.new()
		thigh_mesh.top_radius = 0.165
		thigh_mesh.bottom_radius = 0.135
		thigh_mesh.height = 0.40
		thigh_mesh.radial_segments = 8
		thigh.mesh = thigh_mesh
		thigh.material_override = cloth_alt_mat
		thigh.position = Vector3(0.0, -0.18, 0.0)
		leg_pivot.add_child(thigh)

		var knee_pivot := Node3D.new()
		knee_pivot.position = Vector3(0.0, -0.36, 0.0)
		leg_pivot.add_child(knee_pivot)

		var knee_cap := MeshInstance3D.new()
		var kc_mesh := SphereMesh.new()
		kc_mesh.radius = 0.115
		kc_mesh.height = 0.22
		kc_mesh.radial_segments = 8
		kc_mesh.rings = 4
		knee_cap.mesh = kc_mesh
		knee_cap.material_override = cloth_alt_mat
		knee_pivot.add_child(knee_cap)

		var shin := MeshInstance3D.new()
		var shin_mesh := CylinderMesh.new()
		shin_mesh.top_radius = 0.108
		shin_mesh.bottom_radius = 0.085
		shin_mesh.height = 0.34
		shin_mesh.radial_segments = 8
		shin.mesh = shin_mesh
		shin.material_override = body_mat
		shin.position = Vector3(0.0, -0.15, 0.0)
		knee_pivot.add_child(shin)

		var foot := MeshInstance3D.new()
		var foot_mesh := BoxMesh.new()
		foot_mesh.size = Vector3(0.16, 0.10, 0.30)
		foot.mesh = foot_mesh
		foot.material_override = body_mat
		foot.position = Vector3(0.0, -0.31, -0.07)
		knee_pivot.add_child(foot)

		if i == 0:
			left_leg_pivot = leg_pivot
			left_knee_pivot = knee_pivot
		else:
			right_leg_pivot = leg_pivot
			right_knee_pivot = knee_pivot

	# --- Upper Body Pivot (waist/spine at y = 0.78) ---
	upper_body_pivot = Node3D.new()
	upper_body_pivot.name = "UpperBody"
	upper_body_pivot.position = Vector3(0.0, 0.78, 0.0)
	visual_root.add_child(upper_body_pivot)

	# Crimson waist sash (obi)
	var obi := MeshInstance3D.new()
	var obi_mesh := CylinderMesh.new()
	obi_mesh.top_radius = 0.285
	obi_mesh.bottom_radius = 0.28
	obi_mesh.height = 0.18
	obi_mesh.radial_segments = 10
	obi.mesh = obi_mesh
	obi.material_override = sash_mat
	obi.position = Vector3(0.0, 0.0, 0.0)
	upper_body_pivot.add_child(obi)

	# Front dark tunic tabard strip
	var flap := MeshInstance3D.new()
	var flap_mesh := BoxMesh.new()
	flap_mesh.size = Vector3(0.24, 0.36, 0.05)
	flap.mesh = flap_mesh
	flap.material_override = body_mat
	flap.position = Vector3(0.0, -0.22, -0.24)
	flap.rotation.x = -0.14
	upper_body_pivot.add_child(flap)

	# Tapered ninja tunic torso
	var torso := MeshInstance3D.new()
	var torso_mesh := CylinderMesh.new()
	torso_mesh.top_radius = 0.32
	torso_mesh.bottom_radius = 0.25
	torso_mesh.height = 0.68
	torso_mesh.radial_segments = 9
	torso.mesh = torso_mesh
	torso.material_override = body_mat
	torso.position = Vector3(0.0, 0.26, 0.0)
	upper_body_pivot.add_child(torso)

	# Crossed shoulder mantle / scarf wrap
	var mantle := MeshInstance3D.new()
	var mantle_mesh := CylinderMesh.new()
	mantle_mesh.top_radius = 0.36
	mantle_mesh.bottom_radius = 0.34
	mantle_mesh.height = 0.22
	mantle_mesh.radial_segments = 9
	mantle.mesh = mantle_mesh
	mantle.material_override = cloth_alt_mat
	mantle.position = Vector3(0.0, 0.51, 0.0)
	mantle.scale = Vector3(1.12, 1.0, 0.92)
	upper_body_pivot.add_child(mantle)

	# Subtle V-collar crossing straps on chest
	for side in [-1.0, 1.0]:
		var strap := MeshInstance3D.new()
		var s_mesh := BoxMesh.new()
		s_mesh.size = Vector3(0.11, 0.44, 0.06)
		strap.mesh = s_mesh
		strap.material_override = cloth_alt_mat
		strap.position = Vector3(side * 0.11, 0.34, -0.25)
		strap.rotation.z = side * 0.42
		upper_body_pivot.add_child(strap)

	# Two trailing crimson headband/belt ribbons behind
	tail_pivots.clear()
	for side in [-1.0, 1.0]:
		var tail_p := Node3D.new()
		tail_p.position = Vector3(side * 0.08, 0.78, 0.26)
		upper_body_pivot.add_child(tail_p)

		var tail := MeshInstance3D.new()
		var t_mesh := BoxMesh.new()
		t_mesh.size = Vector3(0.075, 0.03, 0.58 if side < 0.0 else 0.44)
		tail.mesh = t_mesh
		tail.material_override = sash_mat
		tail.position = Vector3(side * 0.03, -0.10, 0.28)
		tail.rotation.x = -0.35
		tail.rotation.y = side * 0.18
		tail_p.add_child(tail)
		tail_pivots.append(tail_p)

	# Diagonal scabbard (saya) on the back/hip
	var scabbard := Node3D.new()
	scabbard.position = Vector3(-0.08, 0.10, 0.24)
	scabbard.rotation = Vector3(0.25, 0.12, -0.95)
	upper_body_pivot.add_child(scabbard)

	var saya_body := MeshInstance3D.new()
	var saya_mesh := BoxMesh.new()
	saya_mesh.size = Vector3(0.075, 1.08, 0.045)
	saya_body.mesh = saya_mesh
	saya_body.material_override = sash_mat
	scabbard.add_child(saya_body)

	var saya_tip := MeshInstance3D.new()
	var tip_mesh := BoxMesh.new()
	tip_mesh.size = Vector3(0.085, 0.12, 0.055)
	saya_tip.mesh = tip_mesh
	saya_tip.material_override = guard_mat
	saya_tip.position = Vector3(0.0, -0.52, 0.0)
	scabbard.add_child(saya_tip)

	# --- Hooded Head with Face Mask & Narrow Eye Opening ---
	head_pivot = Node3D.new()
	head_pivot.position = Vector3(0.0, 0.84, 0.0)
	upper_body_pivot.add_child(head_pivot)

	var hood := MeshInstance3D.new()
	var hood_mesh := SphereMesh.new()
	hood_mesh.radius = 0.30
	hood_mesh.height = 0.62
	hood_mesh.radial_segments = 12
	hood_mesh.rings = 8
	hood.mesh = hood_mesh
	hood.material_override = cloth_alt_mat
	hood.scale = Vector3(0.96, 1.06, 1.06)
	head_pivot.add_child(hood)

	# Pointed back hood peak
	var peak := MeshInstance3D.new()
	var peak_mesh := CylinderMesh.new()
	peak_mesh.top_radius = 0.04
	peak_mesh.bottom_radius = 0.24
	peak_mesh.height = 0.38
	peak_mesh.radial_segments = 8
	peak.mesh = peak_mesh
	peak.material_override = cloth_alt_mat
	peak.position = Vector3(0.0, 0.14, 0.18)
	peak.rotation.x = 1.05
	head_pivot.add_child(peak)

	# Lower cloth face mask
	var mask := MeshInstance3D.new()
	var mask_mesh := SphereMesh.new()
	mask_mesh.radius = 0.265
	mask_mesh.height = 0.38
	mask_mesh.radial_segments = 10
	mask_mesh.rings = 6
	mask.mesh = mask_mesh
	mask.material_override = body_mat
	mask.position = Vector3(0.0, -0.07, -0.05)
	head_pivot.add_child(mask)

	# Skin-tone eye slit band
	var face_slit := MeshInstance3D.new()
	var slit_mesh := BoxMesh.new()
	slit_mesh.size = Vector3(0.32, 0.115, 0.12)
	face_slit.mesh = slit_mesh
	face_slit.material_override = skin_mat
	face_slit.position = Vector3(0.0, 0.03, -0.24)
	head_pivot.add_child(face_slit)

	# Determined angled eyes inside the slit
	for side in [-1.0, 1.0]:
		var eye_w := MeshInstance3D.new()
		var ew_mesh := BoxMesh.new()
		ew_mesh.size = Vector3(0.085, 0.042, 0.04)
		eye_w.mesh = ew_mesh
		eye_w.material_override = eye_white_mat
		eye_w.position = Vector3(side * 0.075, 0.028, -0.295)
		eye_w.rotation.z = side * -0.18
		head_pivot.add_child(eye_w)

		var pupil := MeshInstance3D.new()
		var p_mesh := BoxMesh.new()
		p_mesh.size = Vector3(0.035, 0.035, 0.045)
		pupil.mesh = p_mesh
		pupil.material_override = eye_dark_mat
		pupil.position = Vector3(side * 0.07, 0.026, -0.305)
		head_pivot.add_child(pupil)

		var brow := MeshInstance3D.new()
		var br_mesh := BoxMesh.new()
		br_mesh.size = Vector3(0.105, 0.026, 0.05)
		brow.mesh = br_mesh
		brow.material_override = body_mat
		brow.position = Vector3(side * 0.076, 0.055, -0.298)
		brow.rotation.z = side * -0.26
		head_pivot.add_child(brow)

	# --- Arms (shoulder -> baggy sleeve -> elbow pivot -> red cuff, forearm, hand) ---
	var shoulder_positions: Array[Vector3] = [
		Vector3(-0.41, 0.49, 0.0),
		Vector3(0.41, 0.49, 0.0),
	]
	for i in range(2):
		var arm_pivot := Node3D.new()
		arm_pivot.position = shoulder_positions[i]
		upper_body_pivot.add_child(arm_pivot)

		var sleeve := MeshInstance3D.new()
		var sl_mesh := CylinderMesh.new()
		sl_mesh.top_radius = 0.125
		sl_mesh.bottom_radius = 0.112
		sl_mesh.height = 0.34
		sl_mesh.radial_segments = 8
		sleeve.mesh = sl_mesh
		sleeve.material_override = cloth_alt_mat
		sleeve.position = Vector3(0.0, -0.15, 0.0)
		arm_pivot.add_child(sleeve)

		var elbow_pivot := Node3D.new()
		elbow_pivot.position = Vector3(0.0, -0.30, 0.0)
		arm_pivot.add_child(elbow_pivot)

		var elbow_cap := MeshInstance3D.new()
		var ec_mesh := SphereMesh.new()
		ec_mesh.radius = 0.088
		ec_mesh.height = 0.17
		ec_mesh.radial_segments = 8
		ec_mesh.rings = 4
		elbow_cap.mesh = ec_mesh
		elbow_cap.material_override = cloth_alt_mat
		elbow_pivot.add_child(elbow_cap)

		var cuff := MeshInstance3D.new()
		var c_mesh := CylinderMesh.new()
		c_mesh.top_radius = 0.092
		c_mesh.bottom_radius = 0.092
		c_mesh.height = 0.055
		c_mesh.radial_segments = 8
		cuff.mesh = c_mesh
		cuff.material_override = sash_mat
		cuff.position = Vector3(0.0, -0.02, 0.0)
		elbow_pivot.add_child(cuff)

		var forearm := MeshInstance3D.new()
		var fa_mesh := CylinderMesh.new()
		fa_mesh.top_radius = 0.085
		fa_mesh.bottom_radius = 0.07
		fa_mesh.height = 0.34
		fa_mesh.radial_segments = 8
		forearm.mesh = fa_mesh
		forearm.material_override = body_mat
		forearm.position = Vector3(0.0, -0.12, 0.0)
		elbow_pivot.add_child(forearm)

		var hand := MeshInstance3D.new()
		var h_mesh := SphereMesh.new()
		h_mesh.radius = 0.075
		h_mesh.height = 0.15
		h_mesh.radial_segments = 8
		h_mesh.rings = 5
		hand.mesh = h_mesh
		hand.material_override = skin_mat
		hand.position = Vector3(0.0, -0.30, 0.0)
		elbow_pivot.add_child(hand)

		if i == 0:
			left_arm_pivot = arm_pivot
			left_elbow_pivot = elbow_pivot
		else:
			right_arm_pivot = arm_pivot
			right_elbow_pivot = elbow_pivot

	# --- Katana attached to right hand inside right_elbow_pivot ---
	var katana := Node3D.new()
	katana.position = Vector3(0.0, -0.29, -0.06)
	right_elbow_pivot.add_child(katana)

	var hilt := MeshInstance3D.new()
	var hilt_mesh := CylinderMesh.new()
	hilt_mesh.top_radius = 0.036
	hilt_mesh.bottom_radius = 0.034
	hilt_mesh.height = 0.32
	hilt_mesh.radial_segments = 6
	hilt.mesh = hilt_mesh
	hilt.material_override = sash_mat
	hilt.rotation.x = PI * 0.5
	hilt.position = Vector3(0.0, 0.0, 0.08)
	katana.add_child(hilt)

	var tsuba := MeshInstance3D.new()
	var tsuba_mesh := BoxMesh.new()
	tsuba_mesh.size = Vector3(0.16, 0.11, 0.03)
	tsuba.mesh = tsuba_mesh
	tsuba.material_override = guard_mat
	tsuba.position = Vector3(0.0, 0.0, -0.09)
	katana.add_child(tsuba)

	var blade_base := MeshInstance3D.new()
	var bb_mesh := BoxMesh.new()
	bb_mesh.size = Vector3(0.025, 0.075, 0.72)
	blade_base.mesh = bb_mesh
	blade_base.material_override = blade_mat
	blade_base.position = Vector3(0.0, 0.0, -0.46)
	katana.add_child(blade_base)

	var blade_tip := MeshInstance3D.new()
	var bt_mesh := BoxMesh.new()
	bt_mesh.size = Vector3(0.022, 0.062, 0.58)
	blade_tip.mesh = bt_mesh
	blade_tip.material_override = blade_mat
	blade_tip.position = Vector3(0.0, 0.035, -1.07)
	blade_tip.rotation.x = 0.10
	katana.add_child(blade_tip)

	# --- Visual slash arc effect (styled dynamically per combo step) ---
	slash_mesh = MeshInstance3D.new()
	var torus := TorusMesh.new()
	torus.inner_radius = 1.15
	torus.outer_radius = 1.58
	slash_mesh.mesh = torus
	slash_mat = StandardMaterial3D.new()
	slash_mat.albedo_color = Color(0.92, 0.96, 1.0, 0.80)
	slash_mat.emission_enabled = true
	slash_mat.emission = Color(0.75, 0.88, 1.0)
	slash_mat.emission_energy_multiplier = 2.0
	slash_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	slash_mesh.material_override = slash_mat
	slash_mesh.position = Vector3(0.0, 1.05, -0.95)
	slash_mesh.scale = Vector3(1.0, 0.10, 1.0)
	slash_mesh.visible = false
	visual_root.add_child(slash_mesh)


func _unhandled_input(event: InputEvent) -> void:
	if is_dead:
		return
	if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
		if Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
			_try_attack()


func _physics_process(delta: float) -> void:
	if is_dead:
		return

	# Timers
	dash_cooldown = maxf(0.0, dash_cooldown - delta)
	attack_cooldown = maxf(0.0, attack_cooldown - delta)
	invuln_timer = maxf(0.0, invuln_timer - delta)
	if attack_timer <= 0.0 and combo_reset_timer > 0.0:
		combo_reset_timer = maxf(0.0, combo_reset_timer - delta)
		if combo_reset_timer <= 0.0:
			combo_step = 0

	if hit_flash_timer > 0.0:
		hit_flash_timer = maxf(0.0, hit_flash_timer - delta)
		body_mat.albedo_color = Color(1.0, 0.95, 0.95) if hit_flash_timer > 0.0 else base_body_color

	# Keyboard attack triggers
	if Input.is_physical_key_pressed(KEY_J) or Input.is_physical_key_pressed(KEY_F):
		_try_attack()

	# Consume buffered combo input as soon as recovery permits
	if attack_queued and attack_timer <= 0.0 and attack_cooldown <= 0.0:
		attack_queued = false
		_start_attack()

	# Read movement input (WASD + Arrow keys)
	var input_vec := Vector2.ZERO
	if Input.is_physical_key_pressed(KEY_A) or Input.is_physical_key_pressed(KEY_LEFT):
		input_vec.x -= 1.0
	if Input.is_physical_key_pressed(KEY_D) or Input.is_physical_key_pressed(KEY_RIGHT):
		input_vec.x += 1.0
	if Input.is_physical_key_pressed(KEY_W) or Input.is_physical_key_pressed(KEY_UP):
		input_vec.y -= 1.0
	if Input.is_physical_key_pressed(KEY_S) or Input.is_physical_key_pressed(KEY_DOWN):
		input_vec.y += 1.0

	var move_dir := Vector3.ZERO
	if input_vec.length_squared() > 0.001:
		input_vec = input_vec.normalized()
		if is_instance_valid(camera_ref):
			var cam_forward := -camera_ref.global_transform.basis.z
			cam_forward.y = 0.0
			if cam_forward.length_squared() > 0.0001:
				cam_forward = cam_forward.normalized()
			var cam_right := camera_ref.global_transform.basis.x
			cam_right.y = 0.0
			if cam_right.length_squared() > 0.0001:
				cam_right = cam_right.normalized()
			move_dir = (cam_right * input_vec.x + cam_forward * -input_vec.y).normalized()
		else:
			move_dir = Vector3(input_vec.x, 0.0, input_vec.y).normalized()

	# Dash trigger (dodge-cancels active attack so evasion feels snappy)
	if Input.is_physical_key_pressed(KEY_SHIFT) and dash_cooldown <= 0.0 and dash_timer <= 0.0:
		dash_timer = 0.18
		dash_cooldown = 0.72
		invuln_timer = 0.25
		if attack_timer > 0.0:
			attack_timer = 0.0
			attack_queued = false
			if is_instance_valid(slash_mesh):
				slash_mesh.visible = false
			upper_body_pivot.rotation.y = wrapf(upper_body_pivot.rotation.y, -PI, PI)
		if move_dir.length_squared() > 0.01:
			dash_dir = move_dir
		else:
			dash_dir = -visual_root.global_transform.basis.z
			dash_dir.y = 0.0
			dash_dir = dash_dir.normalized() if dash_dir.length_squared() > 0.001 else Vector3.FORWARD

	# Gravity & Jump
	if not is_on_floor():
		velocity.y -= gravity * delta
	elif Input.is_physical_key_pressed(KEY_SPACE):
		velocity.y = jump_velocity

	# Horizontal velocity (includes brief forward lunge during katana swings)
	if dash_timer > 0.0:
		dash_timer -= delta
		velocity.x = dash_dir.x * dash_speed
		velocity.z = dash_dir.z * dash_speed
	elif attack_timer > 0.0:
		var prog := 1.0 - (attack_timer / maxf(attack_duration, 0.01))
		var lunge_factor := maxf(0.0, 1.0 - (prog / 0.62))
		var desired_vx := attack_dir.x * attack_lunge_speed * lunge_factor + move_dir.x * (move_speed * 0.22) + knockback_vel.x
		var desired_vz := attack_dir.z * attack_lunge_speed * lunge_factor + move_dir.z * (move_speed * 0.22) + knockback_vel.z
		velocity.x = move_toward(velocity.x, desired_vx, 52.0 * delta)
		velocity.z = move_toward(velocity.z, desired_vz, 52.0 * delta)
	else:
		var target_vx := move_dir.x * move_speed + knockback_vel.x
		var target_vz := move_dir.z * move_speed + knockback_vel.z
		velocity.x = move_toward(velocity.x, target_vx, 42.0 * delta)
		velocity.z = move_toward(velocity.z, target_vz, 42.0 * delta)

	knockback_vel = knockback_vel.move_toward(Vector3.ZERO, 20.0 * delta)

	move_and_slide()

	# Facing direction (locks toward crosshair aim during swing; free facing otherwise)
	var face_dir := Vector3.ZERO
	if dash_timer > 0.0:
		face_dir = dash_dir
	elif attack_timer > 0.0:
		face_dir = attack_dir
	elif move_dir.length_squared() > 0.01:
		face_dir = move_dir

	if face_dir.length_squared() > 0.01:
		var target_yaw := atan2(-face_dir.x, -face_dir.z)
		var turn_speed := 20.0 if attack_timer > 0.0 else 12.0
		visual_root.rotation.y = lerp_angle(visual_root.rotation.y, target_yaw, clampf(delta * turn_speed, 0.0, 1.0))

	# Procedural articulated animations
	var horiz_speed := Vector2(velocity.x, velocity.z).length()
	_update_anim(delta, horiz_speed, move_dir.length())

	# Fall off the floating platform
	if global_position.y < -12.0:
		take_damage(max_hp, Vector3.ZERO)


func _get_aim_direction() -> Vector3:
	if is_instance_valid(camera_ref):
		var cam_fwd := -camera_ref.global_transform.basis.z
		cam_fwd.y = 0.0
		if cam_fwd.length_squared() > 0.0001:
			return cam_fwd.normalized()
	var vis_fwd := -visual_root.global_transform.basis.z
	vis_fwd.y = 0.0
	if vis_fwd.length_squared() > 0.0001:
		return vis_fwd.normalized()
	return Vector3.FORWARD


func _try_attack() -> void:
	if is_dead:
		return
	if attack_timer > 0.0:
		var prog := 1.0 - (attack_timer / maxf(attack_duration, 0.01))
		if prog >= 0.30 and combo_step < 3:
			attack_queued = true
		return
	if attack_cooldown > 0.0:
		if combo_step > 0 and combo_step < 3:
			attack_queued = true
		return
	_start_attack()


func _start_attack() -> void:
	# Advance combo (1 -> 2 -> 3 -> resets after Hit 3 finishes)
	if combo_reset_timer > 0.0 and combo_step >= 1 and combo_step < 3:
		combo_step += 1
	else:
		combo_step = 1

	attack_did_hit = false
	attack_queued = false
	combo_reset_timer = 0.78

	# Aim strictly toward the camera crosshair direction on XZ plane
	attack_dir = _get_aim_direction()
	visual_root.rotation.y = atan2(-attack_dir.x, -attack_dir.z)

	match combo_step:
		1:
			# Corte Horizontal Direita -> Esquerda
			attack_duration = 0.24
			attack_cooldown = 0.26
			attack_lunge_speed = 6.5
			slash_mat.emission = Color(0.75, 0.88, 1.0)
			slash_mat.emission_energy_multiplier = 2.0
			slash_mesh.position = Vector3(0.0, 1.04, -0.95)
		2:
			# Corte Diagonal Reverso Esquerda -> Direita
			attack_duration = 0.26
			attack_cooldown = 0.28
			attack_lunge_speed = 8.0
			slash_mat.emission = Color(0.68, 0.86, 1.0)
			slash_mat.emission_energy_multiplier = 2.4
			slash_mesh.position = Vector3(0.0, 1.12, -1.00)
		_:
			# Golpe Giratório / Descendente Final
			attack_duration = 0.38
			attack_cooldown = 0.56
			attack_lunge_speed = 11.5
			slash_mat.emission = Color(0.38, 0.76, 1.0)
			slash_mat.emission_energy_multiplier = 3.6
			slash_mesh.position = Vector3(0.0, 1.16, -1.08)

	attack_timer = attack_duration
	slash_mesh.visible = true


func _check_attack_hit(progress: float) -> void:
	var hit_time := 0.42 if combo_step == 3 else 0.22
	if attack_did_hit or progress < hit_time or not is_instance_valid(boss_ref):
		return

	var to_boss := boss_ref.global_position - global_position
	var flat_boss := Vector3(to_boss.x, 0.0, to_boss.z)
	var dist := global_position.distance_to(boss_ref.global_position)
	var facing := Vector3(-sin(visual_root.rotation.y), 0.0, -cos(visual_root.rotation.y))
	var dot := facing.dot(flat_boss.normalized()) if flat_boss.length_squared() > 0.0001 else 1.0

	var reach := attack_range + (1.45 if combo_step == 3 else 1.1)
	var min_dot := -0.25 if combo_step == 3 else 0.10
	var close_enough := flat_boss.length() <= (2.1 if combo_step == 3 else 1.9)

	if dist <= reach and (close_enough or dot >= min_dot):
		attack_did_hit = true
		var dmg := attack_damage
		if combo_step == 2:
			dmg = attack_damage + 4.0
		elif combo_step == 3:
			dmg = attack_damage * 2.0
		boss_ref.take_damage(dmg)
		attack_hit.emit()


func _ease_out_cubic(t: float) -> float:
	var inv := 1.0 - clampf(t, 0.0, 1.0)
	return 1.0 - inv * inv * inv


func _smooth_joint_vec3(node: Node3D, target: Vector3, rate: float) -> void:
	node.rotation.x = lerp_angle(node.rotation.x, target.x, rate)
	node.rotation.y = lerp_angle(node.rotation.y, target.y, rate)
	node.rotation.z = lerp_angle(node.rotation.z, target.z, rate)


func _update_anim(delta: float, horiz_speed: float, move_amount: float) -> void:
	idle_time += delta
	var blend := clampf(delta * 14.0, 0.0, 1.0)

	if attack_timer > 0.0:
		attack_timer = maxf(0.0, attack_timer - delta)
		var prog := 1.0 - (attack_timer / maxf(attack_duration, 0.01))
		var eased := _ease_out_cubic(prog)
		var alpha := sin(clampf(prog, 0.0, 1.0) * PI) * 0.85

		match combo_step:
			1:
				# Attack 1: crisp horizontal right -> left katana swing
				upper_body_pivot.rotation = Vector3(
					lerpf(-0.16, -0.26, eased),
					lerpf(-0.56, 0.62, eased),
					0.0
				)
				head_pivot.rotation = Vector3(0.14, -upper_body_pivot.rotation.y * 0.72, 0.0)
				upper_body_pivot.position.y = 0.76

				# Katana blade pitch P = arm.x + elbow.x stays near 0.0 (horizontal cut!)
				right_arm_pivot.rotation = Vector3(
					lerpf(-0.10, -0.24, eased),
					lerpf(-1.25, 1.18, eased),
					lerpf(0.26, -0.18, eased)
				)
				right_elbow_pivot.rotation.x = lerpf(0.62, 0.24, eased)

				# Left arm counter-balances with bent elbow
				left_arm_pivot.rotation = Vector3(lerpf(0.22, -0.45, eased), 0.0, -0.35)
				left_elbow_pivot.rotation.x = 0.82

				# Grounded lunge stance with natural backward knee flexion (-rot.x)
				left_leg_pivot.rotation.x = 0.42
				left_knee_pivot.rotation.x = -0.56
				right_leg_pivot.rotation.x = -0.34
				right_knee_pivot.rotation.x = -0.28
				visual_root.position.y = -0.05

				slash_mesh.rotation = Vector3(0.0, lerpf(-0.9, 0.85, eased), 0.02)
				var s1 := 0.92 + eased * 0.48
				slash_mesh.scale = Vector3(s1, 0.09, s1)
				slash_mat.albedo_color = Color(0.92, 0.96, 1.0, alpha)

			2:
				# Attack 2: reverse diagonal slash (left-high -> right-low)
				upper_body_pivot.rotation = Vector3(
					lerpf(-0.12, -0.30, eased),
					lerpf(0.62, -0.60, eased),
					lerpf(-0.06, 0.08, eased)
				)
				head_pivot.rotation = Vector3(0.16, -upper_body_pivot.rotation.y * 0.72, 0.0)
				upper_body_pivot.position.y = 0.75

				right_arm_pivot.rotation = Vector3(
					lerpf(0.45, -0.46, eased),
					lerpf(1.12, -1.12, eased),
					lerpf(-0.34, 0.62, eased)
				)
				right_elbow_pivot.rotation.x = lerpf(0.68, 0.22, eased)

				left_arm_pivot.rotation = Vector3(lerpf(-0.38, 0.28, eased), 0.0, -0.38)
				left_elbow_pivot.rotation.x = 0.76

				left_leg_pivot.rotation.x = 0.48
				left_knee_pivot.rotation.x = -0.62
				right_leg_pivot.rotation.x = -0.38
				right_knee_pivot.rotation.x = -0.34
				visual_root.position.y = -0.06

				slash_mesh.rotation = Vector3(0.0, lerpf(0.85, -0.85, eased), -0.46)
				var s2 := 1.06 + eased * 0.56
				slash_mesh.scale = Vector3(s2, 0.10, s2)
				slash_mat.albedo_color = Color(0.84, 0.93, 1.0, alpha)

			_:
				# Attack 3: heavy crouch windup -> full spinning overhead cleave
				if prog < 0.30:
					var wp := prog / 0.30
					var we := _ease_out_cubic(wp)
					upper_body_pivot.rotation = Vector3(
						lerpf(-0.18, 0.12, we),
						lerpf(0.0, -0.68, we),
						0.0
					)
					head_pivot.rotation = Vector3(-0.08, 0.52 * we, 0.0)
					upper_body_pivot.position.y = lerpf(0.75, 0.71, we)

					# Raise blade high overhead & slightly back (P = arm.x + elbow.x ~ +2.1)
					right_arm_pivot.rotation = Vector3(
						lerpf(0.35, 1.35, we),
						lerpf(-0.20, -0.10, we),
						0.18
					)
					right_elbow_pivot.rotation.x = lerpf(0.65, 0.74, we)

					left_arm_pivot.rotation = Vector3(lerpf(0.2, 0.65, we), 0.0, -0.42)
					left_elbow_pivot.rotation.x = 0.92

					# Deep crouch windup
					left_leg_pivot.rotation.x = lerpf(0.30, 0.62, we)
					left_knee_pivot.rotation.x = lerpf(-0.45, -1.04, we)
					right_leg_pivot.rotation.x = lerpf(-0.15, -0.22, we)
					right_knee_pivot.rotation.x = lerpf(-0.35, -0.86, we)
					visual_root.position.y = lerpf(-0.04, -0.13, we)
					slash_mat.albedo_color = Color(0.55, 0.86, 1.0, wp * 0.38)
					slash_mesh.scale = Vector3(0.7 + wp * 0.35, 0.12, 0.7 + wp * 0.35)
					slash_mesh.rotation = Vector3(0.0, wp * 0.8, 0.24)
				else:
					var sp := (prog - 0.30) / 0.70
					var se := _ease_out_cubic(sp)
					upper_body_pivot.rotation = Vector3(
						lerpf(0.12, -0.42, se),
						lerpf(-0.68, -TAU, se),
						0.0
					)
					head_pivot.rotation = Vector3(0.26 * se, 0.0, 0.0)
					upper_body_pivot.position.y = lerpf(0.71, 0.74, se)

					# Overhead slam cleave (P sweeps from +2.09 down through 0.0 to -0.45)
					right_arm_pivot.rotation = Vector3(
						lerpf(1.35, -0.65, se),
						lerpf(-0.10, 0.25, se),
						lerpf(0.18, 0.34, se)
					)
					right_elbow_pivot.rotation.x = lerpf(0.74, 0.20, se)

					left_arm_pivot.rotation = Vector3(lerpf(0.65, -0.78, se), 0.0, -0.52)
					left_elbow_pivot.rotation.x = 0.45

					left_leg_pivot.rotation.x = lerpf(0.62, 0.56, se)
					left_knee_pivot.rotation.x = lerpf(-1.04, -0.68, se)
					right_leg_pivot.rotation.x = lerpf(-0.22, -0.54, se)
					right_knee_pivot.rotation.x = lerpf(-0.86, -0.40, se)
					visual_root.position.y = lerpf(-0.13, -0.07, se)

					slash_mesh.rotation = Vector3(0.0, 0.8 - se * TAU * 0.72, 0.26)
					var s3 := 1.20 + se * 0.78
					slash_mesh.scale = Vector3(s3, 0.15, s3)
					var fade := sin(clampf(sp, 0.0, 1.0) * PI)
					slash_mat.albedo_color = Color(0.55, 0.86, 1.0, fade * 0.92)

		_check_attack_hit(prog)

		if attack_timer <= 0.0:
			slash_mesh.visible = false
			upper_body_pivot.rotation.y = wrapf(upper_body_pivot.rotation.y, -PI, PI)
			if combo_step >= 3:
				combo_step = 0
				combo_reset_timer = 0.0
	elif dash_timer > 0.0:
		# Deep ninja sprint lean, knees split/tucked, arms swept back dynamically
		var dash_blend := clampf(delta * 20.0, 0.0, 1.0)
		_smooth_joint_vec3(upper_body_pivot, Vector3(-0.58, -0.16, 0.0), dash_blend)
		_smooth_joint_vec3(head_pivot, Vector3(0.42, 0.14, 0.0), dash_blend)
		upper_body_pivot.position.y = lerpf(upper_body_pivot.position.y, 0.76, dash_blend)

		_smooth_joint_vec3(left_leg_pivot, Vector3(0.62, 0.0, 0.0), dash_blend)
		left_knee_pivot.rotation.x = lerp_angle(left_knee_pivot.rotation.x, -1.05, dash_blend)
		_smooth_joint_vec3(right_leg_pivot, Vector3(-0.68, 0.0, 0.0), dash_blend)
		right_knee_pivot.rotation.x = lerp_angle(right_knee_pivot.rotation.x, -0.75, dash_blend)

		_smooth_joint_vec3(left_arm_pivot, Vector3(-0.98, 0.0, -0.28), dash_blend)
		left_elbow_pivot.rotation.x = lerp_angle(left_elbow_pivot.rotation.x, 0.24, dash_blend)
		_smooth_joint_vec3(right_arm_pivot, Vector3(-1.05, -0.15, 0.28), dash_blend)
		right_elbow_pivot.rotation.x = lerp_angle(right_elbow_pivot.rotation.x, 0.22, dash_blend)
		visual_root.position.y = lerpf(visual_root.position.y, -0.06, dash_blend)
	elif not is_on_floor():
		if velocity.y > 0.5:
			# Jump rising: dynamic tucked knees & forward spring
			_smooth_joint_vec3(upper_body_pivot, Vector3(-0.24, -0.10, 0.0), blend)
			_smooth_joint_vec3(head_pivot, Vector3(0.16, 0.08, 0.0), blend)
			upper_body_pivot.position.y = lerpf(upper_body_pivot.position.y, 0.78, blend)

			_smooth_joint_vec3(left_leg_pivot, Vector3(0.68, 0.0, 0.0), blend)
			left_knee_pivot.rotation.x = lerp_angle(left_knee_pivot.rotation.x, -1.18, blend)
			_smooth_joint_vec3(right_leg_pivot, Vector3(0.24, 0.0, 0.0), blend)
			right_knee_pivot.rotation.x = lerp_angle(right_knee_pivot.rotation.x, -0.94, blend)

			_smooth_joint_vec3(left_arm_pivot, Vector3(0.45, 0.0, -0.34), blend)
			left_elbow_pivot.rotation.x = lerp_angle(left_elbow_pivot.rotation.x, 0.92, blend)
			_smooth_joint_vec3(right_arm_pivot, Vector3(-0.26, 0.0, 0.30), blend)
			right_elbow_pivot.rotation.x = lerp_angle(right_elbow_pivot.rotation.x, 0.62, blend)
		else:
			# Falling / apex: ready-to-land legs & lifted arms for balance
			var fall_blend := clampf(delta * 10.0, 0.0, 1.0)
			_smooth_joint_vec3(upper_body_pivot, Vector3(-0.12, -0.08, 0.0), fall_blend)
			_smooth_joint_vec3(head_pivot, Vector3(0.08, 0.06, 0.0), fall_blend)
			upper_body_pivot.position.y = lerpf(upper_body_pivot.position.y, 0.78, fall_blend)

			_smooth_joint_vec3(left_leg_pivot, Vector3(0.28, 0.0, 0.0), fall_blend)
			left_knee_pivot.rotation.x = lerp_angle(left_knee_pivot.rotation.x, -0.45, fall_blend)
			_smooth_joint_vec3(right_leg_pivot, Vector3(-0.18, 0.0, 0.0), fall_blend)
			right_knee_pivot.rotation.x = lerp_angle(right_knee_pivot.rotation.x, -0.38, fall_blend)

			_smooth_joint_vec3(left_arm_pivot, Vector3(0.32, 0.0, -0.78), fall_blend)
			left_elbow_pivot.rotation.x = lerp_angle(left_elbow_pivot.rotation.x, 0.56, fall_blend)
			_smooth_joint_vec3(right_arm_pivot, Vector3(0.14, 0.0, 0.72), fall_blend)
			right_elbow_pivot.rotation.x = lerp_angle(right_elbow_pivot.rotation.x, 0.48, fall_blend)
		visual_root.position.y = lerpf(visual_root.position.y, 0.0, blend)
	elif horiz_speed > 0.35 or move_amount > 0.1:
		# Running / walking stride cycle scaled by actual horizontal speed
		var speed_ratio := clampf(horiz_speed / maxf(move_speed, 0.1), 0.0, 1.35)
		var amp := clampf(speed_ratio, 0.18, 1.0)
		walk_phase += delta * lerpf(5.5, 12.6, clampf(speed_ratio, 0.0, 1.0))
		var s := sin(walk_phase)

		# Hips swing opposite each other; knees flex backward (-rot.x) on the lift phase
		var left_lift := maxf(0.0, sin(walk_phase + 0.45))
		var right_lift := maxf(0.0, -sin(walk_phase + 0.45))
		_smooth_joint_vec3(left_leg_pivot, Vector3(-s * 0.78 * amp, 0.0, 0.0), blend)
		left_knee_pivot.rotation.x = lerp_angle(left_knee_pivot.rotation.x, -(0.14 + left_lift * 1.15) * amp, blend)
		_smooth_joint_vec3(right_leg_pivot, Vector3(s * 0.78 * amp, 0.0, 0.0), blend)
		right_knee_pivot.rotation.x = lerp_angle(right_knee_pivot.rotation.x, -(0.14 + right_lift * 1.15) * amp, blend)

		# Arms pump opposite legs; elbows bend sharply forward (+rot.x)
		var l_arm_x := s * 0.74 * amp
		var r_arm_x := (-s * 0.42 - 0.30) * amp
		_smooth_joint_vec3(left_arm_pivot, Vector3(l_arm_x, 0.0, -0.14), blend)
		left_elbow_pivot.rotation.x = lerp_angle(left_elbow_pivot.rotation.x, (0.86 + maxf(0.0, s) * 0.52) * amp, blend)
		_smooth_joint_vec3(right_arm_pivot, Vector3(r_arm_x, -0.10, 0.18), blend)
		right_elbow_pivot.rotation.x = lerp_angle(right_elbow_pivot.rotation.x, (0.64 + maxf(0.0, -s) * 0.34) * amp, blend)

		# Torso leans forward (-rot.x) and twists gently with each stride
		var twist := s * 0.18 * amp
		_smooth_joint_vec3(upper_body_pivot, Vector3(-0.24 * amp, twist, 0.0), blend)
		_smooth_joint_vec3(head_pivot, Vector3(0.16 * amp, -twist * 0.75, 0.0), blend)
		upper_body_pivot.position.y = lerpf(upper_body_pivot.position.y, 0.78, blend)

		visual_root.position.y = lerpf(visual_root.position.y, absf(s) * 0.085 * amp - 0.02 * amp, blend)
	else:
		# Idle ninja combat stance: subtle breathing, bent knees, tucked elbows, poised blade
		var breathe := sin(idle_time * 2.4)
		var idle_blend := clampf(delta * 8.0, 0.0, 1.0)
		_smooth_joint_vec3(upper_body_pivot, Vector3(-0.06 + breathe * 0.025, -0.22, 0.0), idle_blend)
		_smooth_joint_vec3(head_pivot, Vector3(0.04 - breathe * 0.015, 0.20, 0.0), idle_blend)
		upper_body_pivot.position.y = lerpf(upper_body_pivot.position.y, 0.78 + breathe * 0.016, idle_blend)

		_smooth_joint_vec3(left_leg_pivot, Vector3(0.16, 0.0, 0.0), idle_blend)
		left_knee_pivot.rotation.x = lerp_angle(left_knee_pivot.rotation.x, -0.28, idle_blend)
		_smooth_joint_vec3(right_leg_pivot, Vector3(-0.10, 0.0, 0.0), idle_blend)
		right_knee_pivot.rotation.x = lerp_angle(right_knee_pivot.rotation.x, -0.20, idle_blend)

		_smooth_joint_vec3(left_arm_pivot, Vector3(0.18 + breathe * 0.03, 0.0, -0.18), idle_blend)
		left_elbow_pivot.rotation.x = lerp_angle(left_elbow_pivot.rotation.x, 0.78, idle_blend)
		_smooth_joint_vec3(right_arm_pivot, Vector3(-0.18 + breathe * 0.02, -0.18, 0.22), idle_blend)
		right_elbow_pivot.rotation.x = lerp_angle(right_elbow_pivot.rotation.x, 0.52, idle_blend)
		visual_root.position.y = lerpf(visual_root.position.y, -0.008, idle_blend)

	# Trailing crimson ninja ribbons respond to speed, attacks & dash
	var is_dashing := dash_timer > 0.0
	var is_moving := horiz_speed > 0.35 or move_amount > 0.1
	var is_attacking := attack_timer > 0.0
	var wind_speed := 18.0 if is_dashing else (15.0 if is_attacking else (10.5 if is_moving else 2.8))
	var wind_amp := 0.42 if is_dashing else (0.36 if is_attacking else (0.28 if is_moving else 0.09))
	var base_lift := -0.40 if is_dashing else (-0.28 if is_attacking else (-0.20 if is_moving else 0.0))
	for i in range(tail_pivots.size()):
		tail_pivots[i].rotation.x = base_lift + sin(idle_time * wind_speed + float(i) * 1.4) * wind_amp
		tail_pivots[i].rotation.y = cos(idle_time * (wind_speed * 0.7) + float(i) * 0.9) * (wind_amp * 0.6)

	# Keep root upright (lean is now handled cleanly by upper_body_pivot)
	visual_root.rotation.x = move_toward(visual_root.rotation.x, 0.0, delta * 10.0)


func take_damage(amount: float, knockback: Vector3) -> void:
	if is_dead or invuln_timer > 0.0:
		return
	hp = maxf(0.0, hp - amount)
	knockback_vel = knockback
	hit_flash_timer = 0.16
	invuln_timer = 0.35
	hp_changed.emit(hp, max_hp)
	if hp <= 0.0:
		is_dead = true
		if is_instance_valid(slash_mesh):
			slash_mesh.visible = false
		died.emit()
		visual_root.rotation.z = 1.4
