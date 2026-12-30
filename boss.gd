extends CharacterBody3D

signal hp_changed(current: float, maximum: float)
signal died
signal slam_impact

enum State {
	CHASE,
	STRAFE,
	DASH_WINDUP,
	DASH,
	WINDUP,
	SLAM,
	LEAP_WINDUP,
	LEAP,
	COMBO_WINDUP,
	COMBO_1,
	COMBO_2,
	RECOVER,
}

@export var max_hp := 240.0
@export var move_speed := 3.4
@export var attack_radius := 4.4
@export var attack_damage := 22.0

var hp := 240.0
var is_dead := false
var gravity := 24.0
var state := State.CHASE
var state_timer := 0.0
var walk_phase := 0.0
var idle_time := 0.0
var hit_flash_timer := 0.0
var death_timer := 0.0

# Agile movement & combo state (echoes player.gd's dash, strafe footwork, leap, & combo rhythm)
var test_mode := false
var _test_attack_active := false
var _dash_chain_slam := false
var _windup_duration_active := WINDUP_DURATION
var strafe_dir := 1.0
var strafe_cooldown := 2.4
var dash_cooldown := 2.8
var leap_cooldown := 4.5
var dash_dir := Vector3.FORWARD
var leap_vel := Vector3.ZERO
var leap_elapsed := 0.0
var combo_dir := Vector3.FORWARD
var combo_hit_done := false
var _next_close_attack := 0  # Alternates heavy slam vs 2-hit wide sweep combo
var _last_recover_duration := 0.80

const WINDUP_DURATION := 0.78
const DASH_SLAM_WINDUP_DURATION := 0.48
const SLAM_DURATION := 0.22
const RECOVER_DURATION := 0.82
const DASH_WINDUP_DURATION := 0.36
const DASH_DURATION := 0.30
const DASH_SPEED := 13.8
const LEAP_WINDUP_DURATION := 0.42
const LEAP_UP_SPEED := 10.6
const COMBO_WINDUP_DURATION := 0.48
const COMBO_1_DURATION := 0.28
const COMBO_2_DURATION := 0.34
const MAX_ARENA_RADIUS := 13.2

var player_ref: CharacterBody3D

# Articulated joint hierarchy (mirrors player.gd conventions, ~1.8x taller):
# visual_root
# ├── left_leg_pivot (hip) -> armored thigh -> left_knee_pivot -> shin guard + heavy boot
# ├── right_leg_pivot (hip) -> armored thigh -> right_knee_pivot -> shin guard + heavy boot
# ├── upper_body_pivot (waist/spine at y = 0.78 * s)
# │   ├── obi belt, buckle, front & side tasset flaps, torso, cuirass, mantle, cords
# │   ├── cape_pivot (layered tattered war cape) + tail_pivots (2 trailing crimson banners)
# │   ├── head_pivot (kabuto hood/helm, shikoro neck guard, horns, mempo mask, slit, amber eyes)
# │   ├── left_arm_pivot (shoulder + pauldron) -> left_elbow_pivot -> cuff, bracer, gauntlet
# │   └── right_arm_pivot (shoulder + pauldron) -> right_elbow_pivot -> cuff, bracer, gauntlet, kanabo hammer
# └── sweep_mesh (molten crimson-orange swing arc for 2-hit combo)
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
var cape_pivot: Node3D
var tail_pivots: Array[Node3D] = []

var body_mat: StandardMaterial3D
var base_body_color := Color(0.68, 0.12, 0.18)
var visor_mat: StandardMaterial3D
var hammer_core_mat: StandardMaterial3D

var telegraph_ring: MeshInstance3D
var telegraph_mat: StandardMaterial3D
var telegraph_rim_mat: StandardMaterial3D
var shockwave_ring: MeshInstance3D
var shockwave_mat: StandardMaterial3D
var shockwave_timer := 0.0
var sweep_mesh: MeshInstance3D
var sweep_mat: StandardMaterial3D

# Animation snapshots for seamless transitions into windup/slam
var _windup_start_upper := Vector3.ZERO
var _windup_start_head := Vector3.ZERO
var _windup_start_l_arm := Vector3.ZERO
var _windup_start_l_elbow := 0.0
var _windup_start_r_arm := Vector3.ZERO
var _windup_start_r_elbow := 0.0
var _windup_start_l_leg := Vector3.ZERO
var _windup_start_l_knee := 0.0
var _windup_start_r_leg := Vector3.ZERO
var _windup_start_r_knee := 0.0
var _windup_start_vis_y := 0.0

var _slam_start_upper := Vector3.ZERO
var _slam_start_head := Vector3.ZERO
var _slam_start_l_arm := Vector3.ZERO
var _slam_start_l_elbow := 0.0
var _slam_start_r_arm := Vector3.ZERO
var _slam_start_r_elbow := 0.0
var _slam_start_vis_y := 0.0

var _death_start_vis_y := 0.0
var _death_start_upper := Vector3.ZERO
var _death_start_head := Vector3.ZERO
var _death_start_l_arm := Vector3.ZERO
var _death_start_r_arm := Vector3.ZERO

# Rotation sign reference (Godot right-handed, -Z = forward, +X = right, +Y = up):
# - Around +X (right-hand rule): +rot.x moves -Y toward -Z (forward) and +Y toward +Z (backward).
#   • Elbow bend (forearm curls forward toward -Z): +rotation.x
#   • Knee bend (shin curls backward toward +Z): -rotation.x
#   • Hip/shoulder forward swing (-Y toward -Z): +rotation.x
#   • Upper body forward lean (+Y toward -Z): -rotation.x
# - Around +Y: +rot.y turns front (-Z) left toward -X; -rot.y turns front right toward +X.
# - Around +Z: +rot.z swings hanging limb outward to +X (right); -rot.z outward to -X (left).


func _ready() -> void:
	hp = max_hp
	_build_visual()


func setup(player: CharacterBody3D) -> void:
	player_ref = player


func set_test_mode(enabled: bool) -> void:
	test_mode = enabled
	_test_attack_active = false
	_dash_chain_slam = false
	state = State.CHASE
	state_timer = 0.0
	velocity.x = 0.0
	velocity.z = 0.0
	if is_instance_valid(telegraph_ring):
		telegraph_ring.position.y = 0.04
		telegraph_ring.visible = false
	if is_instance_valid(sweep_mesh):
		sweep_mesh.visible = false
	if enabled and not is_dead:
		hp = max_hp
		hp_changed.emit(hp, max_hp)


func trigger_test_attack(attack_id: int) -> void:
	if is_dead:
		return
	var dir := _get_dir_to_player()
	velocity.x = 0.0
	velocity.z = 0.0
	_dash_chain_slam = false
	if is_instance_valid(telegraph_ring):
		telegraph_ring.position.y = 0.04
		telegraph_ring.visible = false
	if is_instance_valid(sweep_mesh):
		sweep_mesh.visible = false
	visual_root.rotation.y = atan2(-dir.x, -dir.z)
	_test_attack_active = true
	_capture_windup_start()

	match attack_id:
		1:
			# Heavy Ground Slam
			_enter_slam_windup(WINDUP_DURATION)
		2:
			# 2-Hit Wide Sweeping Combo (R->L then L->R)
			state = State.COMBO_WINDUP
			state_timer = COMBO_WINDUP_DURATION
			combo_dir = dir
		3:
			# Agile Lunge / Dash Overhead Cleave
			_dash_chain_slam = true
			_enter_dash_windup(dir)
		_:
			_test_attack_active = false


func _get_dir_to_player() -> Vector3:
	if is_instance_valid(player_ref):
		var to_p := player_ref.global_position - global_position
		to_p.y = 0.0
		if to_p.length_squared() > 0.0001:
			return to_p.normalized()
	return Vector3(-sin(visual_root.rotation.y), 0.0, -cos(visual_root.rotation.y))


func _build_visual() -> void:
	visual_root = Node3D.new()
	visual_root.name = "Visual"
	visual_root.rotation.y = PI
	add_child(visual_root)

	# Scale ~1.8x taller than the ninja player (~3.4m total, matching CapsuleShape3D_boss)
	var s := 1.8

	# --- Materials (stylized low-poly crimson & dark-iron samurai-oni palette) ---
	body_mat = StandardMaterial3D.new()
	body_mat.albedo_color = base_body_color
	body_mat.roughness = 0.56

	var crimson_dark_mat := StandardMaterial3D.new()
	crimson_dark_mat.albedo_color = Color(0.38, 0.07, 0.11)
	crimson_dark_mat.roughness = 0.72

	var iron_mat := StandardMaterial3D.new()
	iron_mat.albedo_color = Color(0.17, 0.16, 0.19)
	iron_mat.metallic = 0.62
	iron_mat.roughness = 0.42

	var iron_trim_mat := StandardMaterial3D.new()
	iron_trim_mat.albedo_color = Color(0.28, 0.27, 0.31)
	iron_trim_mat.metallic = 0.78
	iron_trim_mat.roughness = 0.32

	var gold_mat := StandardMaterial3D.new()
	gold_mat.albedo_color = Color(0.84, 0.58, 0.16)
	gold_mat.metallic = 0.65
	gold_mat.roughness = 0.34

	var horn_mat := StandardMaterial3D.new()
	horn_mat.albedo_color = Color(0.90, 0.74, 0.46)
	horn_mat.roughness = 0.40

	var cape_mat := StandardMaterial3D.new()
	cape_mat.albedo_color = Color(0.14, 0.11, 0.13)
	cape_mat.roughness = 0.88

	var slit_mat := StandardMaterial3D.new()
	slit_mat.albedo_color = Color(0.04, 0.03, 0.04)
	slit_mat.roughness = 0.9

	visor_mat = StandardMaterial3D.new()
	visor_mat.albedo_color = Color(1.0, 0.78, 0.18)
	visor_mat.emission_enabled = true
	visor_mat.emission = Color(1.0, 0.62, 0.08)
	visor_mat.emission_energy_multiplier = 2.6

	var weapon_mat := StandardMaterial3D.new()
	weapon_mat.albedo_color = Color(0.26, 0.26, 0.30)
	weapon_mat.metallic = 0.82
	weapon_mat.roughness = 0.28

	hammer_core_mat = StandardMaterial3D.new()
	hammer_core_mat.albedo_color = Color(0.98, 0.52, 0.14)
	hammer_core_mat.emission_enabled = true
	hammer_core_mat.emission = Color(1.0, 0.44, 0.08)
	hammer_core_mat.emission_energy_multiplier = 1.6

	# --- Legs (hip -> armored thigh -> knee pivot -> shin guard + heavy war boot) ---
	# Hip at y = 0.72*s, knee at y = -0.36*s, boot bottom at y = -0.36*s => standing flush at y = 0.0.
	var leg_hip_positions: Array[Vector3] = [
		Vector3(-0.21 * s, 0.72 * s, 0.0),
		Vector3(0.21 * s, 0.72 * s, 0.0),
	]
	for i in range(2):
		var side := -1.0 if i == 0 else 1.0
		var leg_pivot := Node3D.new()
		leg_pivot.position = leg_hip_positions[i]
		visual_root.add_child(leg_pivot)

		var thigh := MeshInstance3D.new()
		var thigh_mesh := CylinderMesh.new()
		thigh_mesh.top_radius = 0.185 * s
		thigh_mesh.bottom_radius = 0.150 * s
		thigh_mesh.height = 0.40 * s
		thigh_mesh.radial_segments = 8
		thigh.mesh = thigh_mesh
		thigh.material_override = crimson_dark_mat
		thigh.position = Vector3(0.0, -0.18 * s, 0.0)
		leg_pivot.add_child(thigh)

		var thigh_plate := MeshInstance3D.new()
		var tp_mesh := BoxMesh.new()
		tp_mesh.size = Vector3(0.18 * s, 0.25 * s, 0.06 * s)
		thigh_plate.mesh = tp_mesh
		thigh_plate.material_override = iron_mat
		thigh_plate.position = Vector3(side * 0.03 * s, -0.17 * s, -0.145 * s)
		leg_pivot.add_child(thigh_plate)

		var knee_pivot := Node3D.new()
		knee_pivot.position = Vector3(0.0, -0.36 * s, 0.0)
		leg_pivot.add_child(knee_pivot)

		var knee_cap := MeshInstance3D.new()
		var kc_mesh := SphereMesh.new()
		kc_mesh.radius = 0.135 * s
		kc_mesh.height = 0.26 * s
		kc_mesh.radial_segments = 8
		kc_mesh.rings = 4
		knee_cap.mesh = kc_mesh
		knee_cap.material_override = iron_trim_mat
		knee_pivot.add_child(knee_cap)

		var shin := MeshInstance3D.new()
		var shin_mesh := CylinderMesh.new()
		shin_mesh.top_radius = 0.132 * s
		shin_mesh.bottom_radius = 0.105 * s
		shin_mesh.height = 0.34 * s
		shin_mesh.radial_segments = 8
		shin.mesh = shin_mesh
		shin.material_override = iron_mat
		shin.position = Vector3(0.0, -0.15 * s, 0.0)
		knee_pivot.add_child(shin)

		var greave := MeshInstance3D.new()
		var gr_mesh := BoxMesh.new()
		gr_mesh.size = Vector3(0.14 * s, 0.22 * s, 0.05 * s)
		greave.mesh = gr_mesh
		greave.material_override = gold_mat
		greave.position = Vector3(0.0, -0.13 * s, -0.11 * s)
		knee_pivot.add_child(greave)

		var foot := MeshInstance3D.new()
		var foot_mesh := BoxMesh.new()
		foot_mesh.size = Vector3(0.20 * s, 0.11 * s, 0.34 * s)
		foot.mesh = foot_mesh
		foot.material_override = iron_mat
		foot.position = Vector3(0.0, -0.305 * s, -0.08 * s)
		knee_pivot.add_child(foot)

		var toe_cap := MeshInstance3D.new()
		var tc_mesh := BoxMesh.new()
		tc_mesh.size = Vector3(0.18 * s, 0.08 * s, 0.08 * s)
		toe_cap.mesh = tc_mesh
		toe_cap.material_override = iron_trim_mat
		toe_cap.position = Vector3(0.0, -0.318 * s, -0.24 * s)
		knee_pivot.add_child(toe_cap)

		if i == 0:
			left_leg_pivot = leg_pivot
			left_knee_pivot = knee_pivot
		else:
			right_leg_pivot = leg_pivot
			right_knee_pivot = knee_pivot

	# --- Upper Body Pivot (waist/spine at y = 0.78 * s) ---
	upper_body_pivot = Node3D.new()
	upper_body_pivot.name = "UpperBody"
	upper_body_pivot.position = Vector3(0.0, 0.78 * s, 0.0)
	visual_root.add_child(upper_body_pivot)

	# Heavy dark-gold / amber waist belt (obi)
	var obi := MeshInstance3D.new()
	var obi_mesh := CylinderMesh.new()
	obi_mesh.top_radius = 0.34 * s
	obi_mesh.bottom_radius = 0.33 * s
	obi_mesh.height = 0.19 * s
	obi_mesh.radial_segments = 10
	obi.mesh = obi_mesh
	obi.material_override = gold_mat
	upper_body_pivot.add_child(obi)

	# Waist buckle emblem
	var buckle := MeshInstance3D.new()
	var buckle_mesh := BoxMesh.new()
	buckle_mesh.size = Vector3(0.19 * s, 0.14 * s, 0.09 * s)
	buckle.mesh = buckle_mesh
	buckle.material_override = iron_trim_mat
	buckle.position = Vector3(0.0, 0.0, -0.32 * s)
	upper_body_pivot.add_child(buckle)

	# Heavy front armor flap (tasset / kusazuri)
	var front_tasset := MeshInstance3D.new()
	var ft_mesh := BoxMesh.new()
	ft_mesh.size = Vector3(0.30 * s, 0.36 * s, 0.06 * s)
	front_tasset.mesh = ft_mesh
	front_tasset.material_override = iron_mat
	front_tasset.position = Vector3(0.0, -0.23 * s, -0.28 * s)
	front_tasset.rotation.x = -0.16
	upper_body_pivot.add_child(front_tasset)

	var front_tasset_trim := MeshInstance3D.new()
	var ftt_mesh := BoxMesh.new()
	ftt_mesh.size = Vector3(0.31 * s, 0.06 * s, 0.072 * s)
	front_tasset_trim.mesh = ftt_mesh
	front_tasset_trim.material_override = gold_mat
	front_tasset_trim.position = Vector3(0.0, -0.36 * s, -0.30 * s)
	front_tasset_trim.rotation.x = -0.16
	upper_body_pivot.add_child(front_tasset_trim)

	# Side hip tasset plates
	for side: float in [-1.0, 1.0]:
		var side_tasset := MeshInstance3D.new()
		var st_mesh := BoxMesh.new()
		st_mesh.size = Vector3(0.065 * s, 0.31 * s, 0.28 * s)
		side_tasset.mesh = st_mesh
		side_tasset.material_override = crimson_dark_mat
		side_tasset.position = Vector3(side * 0.36 * s, -0.19 * s, 0.0)
		side_tasset.rotation.z = side * 0.22
		upper_body_pivot.add_child(side_tasset)

		var side_trim := MeshInstance3D.new()
		var str_mesh := BoxMesh.new()
		str_mesh.size = Vector3(0.075 * s, 0.05 * s, 0.29 * s)
		side_trim.mesh = str_mesh
		side_trim.material_override = iron_trim_mat
		side_trim.position = Vector3(side * 0.39 * s, -0.31 * s, 0.0)
		side_trim.rotation.z = side * 0.22
		upper_body_pivot.add_child(side_trim)

	# Broad crimson armored tunic torso
	var torso := MeshInstance3D.new()
	var torso_mesh := CylinderMesh.new()
	torso_mesh.top_radius = 0.40 * s
	torso_mesh.bottom_radius = 0.31 * s
	torso_mesh.height = 0.70 * s
	torso_mesh.radial_segments = 9
	torso.mesh = torso_mesh
	torso.material_override = body_mat
	torso.position = Vector3(0.0, 0.27 * s, 0.0)
	upper_body_pivot.add_child(torso)

	# Dark-iron layered chest armor (cuirass / do)
	var cuirass := MeshInstance3D.new()
	var cuirass_mesh := BoxMesh.new()
	cuirass_mesh.size = Vector3(0.56 * s, 0.40 * s, 0.14 * s)
	cuirass.mesh = cuirass_mesh
	cuirass.material_override = iron_mat
	cuirass.position = Vector3(0.0, 0.34 * s, -0.29 * s)
	cuirass.rotation.x = 0.08
	upper_body_pivot.add_child(cuirass)

	var chest_crest := MeshInstance3D.new()
	var cc_mesh := BoxMesh.new()
	cc_mesh.size = Vector3(0.24 * s, 0.08 * s, 0.05 * s)
	chest_crest.mesh = cc_mesh
	chest_crest.material_override = gold_mat
	chest_crest.position = Vector3(0.0, 0.41 * s, -0.36 * s)
	upper_body_pivot.add_child(chest_crest)

	# V-shaped armored collar straps
	for side: float in [-1.0, 1.0]:
		var strap := MeshInstance3D.new()
		var sr_mesh := BoxMesh.new()
		sr_mesh.size = Vector3(0.11 * s, 0.42 * s, 0.06 * s)
		strap.mesh = sr_mesh
		strap.material_override = iron_trim_mat
		strap.position = Vector3(side * 0.17 * s, 0.37 * s, -0.31 * s)
		strap.rotation.z = side * 0.42
		upper_body_pivot.add_child(strap)

	# Broad layered shoulder mantle / gorget
	var mantle := MeshInstance3D.new()
	var mantle_mesh := CylinderMesh.new()
	mantle_mesh.top_radius = 0.42 * s
	mantle_mesh.bottom_radius = 0.44 * s
	mantle_mesh.height = 0.22 * s
	mantle_mesh.radial_segments = 9
	mantle.mesh = mantle_mesh
	mantle.material_override = iron_mat
	mantle.position = Vector3(0.0, 0.54 * s, 0.0)
	mantle.scale = Vector3(1.18, 1.0, 0.94)
	upper_body_pivot.add_child(mantle)

	# --- Heavy Trailing War Cape & Crimson Banner Ribbons ---
	cape_pivot = Node3D.new()
	cape_pivot.name = "CapePivot"
	cape_pivot.position = Vector3(0.0, 0.58 * s, 0.29 * s)
	upper_body_pivot.add_child(cape_pivot)

	var cape_outer := MeshInstance3D.new()
	var co_mesh := BoxMesh.new()
	co_mesh.size = Vector3(0.76 * s, 1.02 * s, 0.045 * s)
	cape_outer.mesh = co_mesh
	cape_outer.material_override = cape_mat
	cape_outer.position = Vector3(0.0, -0.50 * s, 0.08 * s)
	cape_outer.rotation.x = -0.10
	cape_pivot.add_child(cape_outer)

	var cape_lining := MeshInstance3D.new()
	var cl_mesh := BoxMesh.new()
	cl_mesh.size = Vector3(0.56 * s, 0.88 * s, 0.03 * s)
	cape_lining.mesh = cl_mesh
	cape_lining.material_override = crimson_dark_mat
	cape_lining.position = Vector3(0.0, -0.46 * s, 0.055 * s)
	cape_lining.rotation.x = -0.10
	cape_pivot.add_child(cape_lining)

	var cape_hem := MeshInstance3D.new()
	var ch_mesh := BoxMesh.new()
	ch_mesh.size = Vector3(0.78 * s, 0.07 * s, 0.055 * s)
	cape_hem.mesh = ch_mesh
	cape_hem.material_override = gold_mat
	cape_hem.position = Vector3(0.0, -0.96 * s, 0.13 * s)
	cape_hem.rotation.x = -0.10
	cape_pivot.add_child(cape_hem)

	tail_pivots.clear()
	for side: float in [-1.0, 1.0]:
		var tail_p := Node3D.new()
		tail_p.position = Vector3(side * 0.22 * s, 0.62 * s, 0.30 * s)
		upper_body_pivot.add_child(tail_p)

		var tail := MeshInstance3D.new()
		var t_mesh := BoxMesh.new()
		t_mesh.size = Vector3(0.11 * s, 0.035 * s, (0.76 if side < 0.0 else 0.62) * s)
		tail.mesh = t_mesh
		tail.material_override = body_mat
		tail.position = Vector3(side * 0.05 * s, -0.20 * s, 0.34 * s)
		tail.rotation.x = -0.48
		tail.rotation.y = side * 0.20
		tail_p.add_child(tail)
		tail_pivots.append(tail_p)

	# --- Broad Hooded Samurai-Oni Helmet with Horns & Glowing Amber Eye Slit ---
	head_pivot = Node3D.new()
	head_pivot.name = "HeadPivot"
	head_pivot.position = Vector3(0.0, 0.84 * s, 0.0)
	upper_body_pivot.add_child(head_pivot)

	var helm := MeshInstance3D.new()
	var helm_mesh := SphereMesh.new()
	helm_mesh.radius = 0.29 * s
	helm_mesh.height = 0.56 * s
	helm_mesh.radial_segments = 12
	helm_mesh.rings = 8
	helm.mesh = helm_mesh
	helm.material_override = iron_mat
	helm.scale = Vector3(1.06, 0.96, 1.08)
	head_pivot.add_child(helm)

	# Flared kabuto neck guard (shikoro)
	var shikoro := MeshInstance3D.new()
	var sh_mesh := CylinderMesh.new()
	sh_mesh.top_radius = 0.28 * s
	sh_mesh.bottom_radius = 0.39 * s
	sh_mesh.height = 0.22 * s
	sh_mesh.radial_segments = 9
	shikoro.mesh = sh_mesh
	shikoro.material_override = iron_mat
	shikoro.position = Vector3(0.0, -0.16 * s, 0.05 * s)
	shikoro.rotation.x = -0.10
	head_pivot.add_child(shikoro)

	# Swept-back hood peak / helmet ridge
	var crest_ridge := MeshInstance3D.new()
	var cr_mesh := CylinderMesh.new()
	cr_mesh.top_radius = 0.04 * s
	cr_mesh.bottom_radius = 0.20 * s
	cr_mesh.height = 0.34 * s
	cr_mesh.radial_segments = 8
	crest_ridge.mesh = cr_mesh
	crest_ridge.material_override = crimson_dark_mat
	crest_ridge.position = Vector3(0.0, 0.16 * s, 0.18 * s)
	crest_ridge.rotation.x = 1.02
	head_pivot.add_child(crest_ridge)

	# Gold central brow crest plate
	var brow_crest := MeshInstance3D.new()
	var bc_mesh := BoxMesh.new()
	bc_mesh.size = Vector3(0.11 * s, 0.13 * s, 0.06 * s)
	brow_crest.mesh = bc_mesh
	brow_crest.material_override = gold_mat
	brow_crest.position = Vector3(0.0, 0.18 * s, -0.275 * s)
	brow_crest.rotation.x = -0.22
	head_pivot.add_child(brow_crest)

	# Stylized swept oni horns
	for side: float in [-1.0, 1.0]:
		var horn := MeshInstance3D.new()
		var horn_mesh := CylinderMesh.new()
		horn_mesh.top_radius = 0.014 * s
		horn_mesh.bottom_radius = 0.062 * s
		horn_mesh.height = 0.38 * s
		horn_mesh.radial_segments = 6
		horn.mesh = horn_mesh
		horn.material_override = horn_mat
		horn.position = Vector3(side * 0.24 * s, 0.24 * s, -0.18 * s)
		horn.rotation = Vector3(0.45, 0.0, side * -0.58)
		head_pivot.add_child(horn)

	# Lower iron oni face mask (mempo)
	var mask := MeshInstance3D.new()
	var mask_mesh := BoxMesh.new()
	mask_mesh.size = Vector3(0.36 * s, 0.18 * s, 0.20 * s)
	mask.mesh = mask_mesh
	mask.material_override = crimson_dark_mat
	mask.position = Vector3(0.0, -0.11 * s, -0.21 * s)
	head_pivot.add_child(mask)

	# Narrow obsidian helm slit
	var eye_slit := MeshInstance3D.new()
	var es_mesh := BoxMesh.new()
	es_mesh.size = Vector3(0.40 * s, 0.095 * s, 0.12 * s)
	eye_slit.mesh = es_mesh
	eye_slit.material_override = slit_mat
	eye_slit.position = Vector3(0.0, 0.02 * s, -0.255 * s)
	head_pivot.add_child(eye_slit)

	# Glowing fierce angled amber eyes
	for side: float in [-1.0, 1.0]:
		var eye := MeshInstance3D.new()
		var eye_mesh := BoxMesh.new()
		eye_mesh.size = Vector3(0.115 * s, 0.038 * s, 0.045 * s)
		eye.mesh = eye_mesh
		eye.material_override = visor_mat
		eye.position = Vector3(side * 0.095 * s, 0.022 * s, -0.305 * s)
		eye.rotation.z = side * -0.24
		head_pivot.add_child(eye)

	# --- Arms (shoulder + layered pauldrons -> elbow pivot -> cuff, bracer, gauntlet) ---
	var shoulder_positions: Array[Vector3] = [
		Vector3(-0.49 * s, 0.51 * s, 0.0),
		Vector3(0.49 * s, 0.51 * s, 0.0),
	]
	for i in range(2):
		var side := -1.0 if i == 0 else 1.0
		var arm_pivot := Node3D.new()
		arm_pivot.position = shoulder_positions[i]
		upper_body_pivot.add_child(arm_pivot)

		# Layered samurai shoulder pauldron (sode)
		var pauldron_top := MeshInstance3D.new()
		var pt_mesh := BoxMesh.new()
		pt_mesh.size = Vector3(0.30 * s, 0.13 * s, 0.34 * s)
		pauldron_top.mesh = pt_mesh
		pauldron_top.material_override = iron_mat
		pauldron_top.position = Vector3(side * 0.07 * s, 0.06 * s, 0.0)
		pauldron_top.rotation.z = side * -0.34
		arm_pivot.add_child(pauldron_top)

		var pauldron_mid := MeshInstance3D.new()
		var pm_mesh := BoxMesh.new()
		pm_mesh.size = Vector3(0.24 * s, 0.09 * s, 0.30 * s)
		pauldron_mid.mesh = pm_mesh
		pauldron_mid.material_override = iron_trim_mat
		pauldron_mid.position = Vector3(side * 0.13 * s, -0.04 * s, 0.0)
		pauldron_mid.rotation.z = side * -0.46
		arm_pivot.add_child(pauldron_mid)

		var pauldron_trim := MeshInstance3D.new()
		var ptr_mesh := BoxMesh.new()
		ptr_mesh.size = Vector3(0.31 * s, 0.032 * s, 0.35 * s)
		pauldron_trim.mesh = ptr_mesh
		pauldron_trim.material_override = gold_mat
		pauldron_trim.position = Vector3(side * 0.075 * s, 0.115 * s, 0.0)
		pauldron_trim.rotation.z = side * -0.34
		arm_pivot.add_child(pauldron_trim)

		# Upper crimson armored sleeve
		var sleeve := MeshInstance3D.new()
		var sl_mesh := CylinderMesh.new()
		sl_mesh.top_radius = 0.145 * s
		sl_mesh.bottom_radius = 0.125 * s
		sl_mesh.height = 0.36 * s
		sl_mesh.radial_segments = 8
		sleeve.mesh = sl_mesh
		sleeve.material_override = body_mat
		sleeve.position = Vector3(0.0, -0.16 * s, 0.0)
		arm_pivot.add_child(sleeve)

		var elbow_pivot := Node3D.new()
		elbow_pivot.position = Vector3(0.0, -0.32 * s, 0.0)
		arm_pivot.add_child(elbow_pivot)

		var elbow_cap := MeshInstance3D.new()
		var ec_mesh := SphereMesh.new()
		ec_mesh.radius = 0.102 * s
		ec_mesh.height = 0.20 * s
		ec_mesh.radial_segments = 8
		ec_mesh.rings = 4
		elbow_cap.mesh = ec_mesh
		elbow_cap.material_override = iron_trim_mat
		elbow_pivot.add_child(elbow_cap)

		var cuff := MeshInstance3D.new()
		var c_mesh := CylinderMesh.new()
		c_mesh.top_radius = 0.116 * s
		c_mesh.bottom_radius = 0.114 * s
		c_mesh.height = 0.065 * s
		c_mesh.radial_segments = 8
		cuff.mesh = c_mesh
		cuff.material_override = gold_mat
		cuff.position = Vector3(0.0, -0.025 * s, 0.0)
		elbow_pivot.add_child(cuff)

		var forearm := MeshInstance3D.new()
		var fa_mesh := CylinderMesh.new()
		fa_mesh.top_radius = 0.108 * s
		fa_mesh.bottom_radius = 0.090 * s
		fa_mesh.height = 0.34 * s
		fa_mesh.radial_segments = 8
		forearm.mesh = fa_mesh
		forearm.material_override = iron_mat
		forearm.position = Vector3(0.0, -0.16 * s, 0.0)
		elbow_pivot.add_child(forearm)

		var hand := MeshInstance3D.new()
		var h_mesh := SphereMesh.new()
		h_mesh.radius = 0.095 * s
		h_mesh.height = 0.19 * s
		h_mesh.radial_segments = 8
		h_mesh.rings = 5
		hand.mesh = h_mesh
		hand.material_override = crimson_dark_mat
		hand.position = Vector3(0.0, -0.32 * s, 0.0)
		elbow_pivot.add_child(hand)

		if i == 0:
			left_arm_pivot = arm_pivot
			left_elbow_pivot = elbow_pivot
		else:
			right_arm_pivot = arm_pivot
			right_elbow_pivot = elbow_pivot

	# --- Heavy Iron War-Hammer / Kanabo Club inside right_elbow_pivot ---
	var weapon := Node3D.new()
	weapon.name = "WarHammer"
	weapon.position = Vector3(0.0, -0.32 * s, -0.04)
	right_elbow_pivot.add_child(weapon)

	var handle := MeshInstance3D.new()
	var handle_mesh := CylinderMesh.new()
	handle_mesh.top_radius = 0.072
	handle_mesh.bottom_radius = 0.068
	handle_mesh.height = 2.08
	handle_mesh.radial_segments = 8
	handle.mesh = handle_mesh
	handle.material_override = weapon_mat
	handle.rotation.x = PI * 0.5
	handle.position = Vector3(0.0, 0.0, -0.90)
	weapon.add_child(handle)

	var grip := MeshInstance3D.new()
	var grip_mesh := CylinderMesh.new()
	grip_mesh.top_radius = 0.088
	grip_mesh.bottom_radius = 0.088
	grip_mesh.height = 0.36
	grip_mesh.radial_segments = 8
	grip.mesh = grip_mesh
	grip.material_override = crimson_dark_mat
	grip.rotation.x = PI * 0.5
	grip.position = Vector3(0.0, 0.0, 0.02)
	weapon.add_child(grip)

	var pommel := MeshInstance3D.new()
	var pom_mesh := CylinderMesh.new()
	pom_mesh.top_radius = 0.11
	pom_mesh.bottom_radius = 0.08
	pom_mesh.height = 0.14
	pom_mesh.radial_segments = 8
	pommel.mesh = pom_mesh
	pommel.material_override = gold_mat
	pommel.rotation.x = PI * 0.5
	pommel.position = Vector3(0.0, 0.0, 0.22)
	weapon.add_child(pommel)

	var collar := MeshInstance3D.new()
	var col_mesh := CylinderMesh.new()
	col_mesh.top_radius = 0.15
	col_mesh.bottom_radius = 0.11
	col_mesh.height = 0.16
	col_mesh.radial_segments = 8
	collar.mesh = col_mesh
	collar.material_override = gold_mat
	collar.rotation.x = PI * 0.5
	collar.position = Vector3(0.0, 0.0, -1.56)
	weapon.add_child(collar)

	# Massive forged hammer head
	var hammer_head := MeshInstance3D.new()
	var head_cyl := CylinderMesh.new()
	head_cyl.top_radius = 0.35
	head_cyl.bottom_radius = 0.35
	head_cyl.height = 0.96
	head_cyl.radial_segments = 8
	hammer_head.mesh = head_cyl
	hammer_head.material_override = weapon_mat
	hammer_head.rotation.z = PI * 0.5
	hammer_head.position = Vector3(0.0, 0.0, -1.92)
	weapon.add_child(hammer_head)

	# Glowing amber forged core band
	var core_band := MeshInstance3D.new()
	var cb_mesh := CylinderMesh.new()
	cb_mesh.top_radius = 0.372
	cb_mesh.bottom_radius = 0.372
	cb_mesh.height = 0.16
	cb_mesh.radial_segments = 8
	core_band.mesh = cb_mesh
	core_band.material_override = hammer_core_mat
	core_band.rotation.z = PI * 0.5
	core_band.position = Vector3(0.0, 0.0, -1.92)
	weapon.add_child(core_band)

	# Flanged impact caps on both ends of the hammer head
	for side: float in [-1.0, 1.0]:
		var flange := MeshInstance3D.new()
		var fl_mesh := CylinderMesh.new()
		fl_mesh.top_radius = 0.40
		fl_mesh.bottom_radius = 0.38
		fl_mesh.height = 0.14
		fl_mesh.radial_segments = 8
		flange.mesh = fl_mesh
		flange.material_override = iron_trim_mat
		flange.rotation.z = PI * 0.5
		flange.position = Vector3(side * 0.46, 0.0, -1.92)
		weapon.add_child(flange)

		var stud_bar := MeshInstance3D.new()
		var sb_mesh := BoxMesh.new()
		sb_mesh.size = Vector3(0.08, 0.24, 0.24)
		stud_bar.mesh = sb_mesh
		stud_bar.material_override = gold_mat
		stud_bar.position = Vector3(side * 0.54, 0.0, -1.92)
		weapon.add_child(stud_bar)

	# --- Molten crimson-orange sweep arc (mirrors player.gd's slash_mesh) ---
	sweep_mesh = MeshInstance3D.new()
	var sweep_torus := TorusMesh.new()
	sweep_torus.inner_radius = 1.65
	sweep_torus.outer_radius = 2.35
	sweep_torus.rings = 28
	sweep_torus.ring_segments = 8
	sweep_mesh.mesh = sweep_torus
	sweep_mat = StandardMaterial3D.new()
	sweep_mat.albedo_color = Color(1.0, 0.42, 0.14, 0.80)
	sweep_mat.emission_enabled = true
	sweep_mat.emission = Color(1.0, 0.36, 0.10)
	sweep_mat.emission_energy_multiplier = 2.4
	sweep_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	sweep_mesh.material_override = sweep_mat
	sweep_mesh.position = Vector3(0.0, 1.65, -1.45)
	sweep_mesh.scale = Vector3(1.0, 0.10, 1.0)
	sweep_mesh.visible = false
	visual_root.add_child(sweep_mesh)

	# --- Telegraph circle on the floor during windup & leap ---
	telegraph_ring = MeshInstance3D.new()
	var tele_mesh := CylinderMesh.new()
	tele_mesh.top_radius = attack_radius
	tele_mesh.bottom_radius = attack_radius
	tele_mesh.height = 0.04
	tele_mesh.radial_segments = 32
	telegraph_ring.mesh = tele_mesh
	telegraph_mat = StandardMaterial3D.new()
	telegraph_mat.albedo_color = Color(1.0, 0.22, 0.12, 0.24)
	telegraph_mat.emission_enabled = true
	telegraph_mat.emission = Color(1.0, 0.28, 0.12)
	telegraph_mat.emission_energy_multiplier = 1.4
	telegraph_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	telegraph_ring.material_override = telegraph_mat
	telegraph_ring.position = Vector3(0.0, 0.04, 0.0)
	telegraph_ring.visible = false
	add_child(telegraph_ring)

	var telegraph_rim := MeshInstance3D.new()
	var tr_mesh := TorusMesh.new()
	tr_mesh.inner_radius = maxf(0.1, attack_radius - 0.12)
	tr_mesh.outer_radius = attack_radius
	tr_mesh.rings = 32
	tr_mesh.ring_segments = 8
	telegraph_rim.mesh = tr_mesh
	telegraph_rim_mat = StandardMaterial3D.new()
	telegraph_rim_mat.albedo_color = Color(1.0, 0.45, 0.12, 0.78)
	telegraph_rim_mat.emission_enabled = true
	telegraph_rim_mat.emission = Color(1.0, 0.40, 0.10)
	telegraph_rim_mat.emission_energy_multiplier = 2.0
	telegraph_rim_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	telegraph_rim.material_override = telegraph_rim_mat
	telegraph_rim.position = Vector3(0.0, 0.02, 0.0)
	telegraph_rim.scale = Vector3(1.0, 0.22, 1.0)
	telegraph_ring.add_child(telegraph_rim)

	# --- Shockwave ring on slam impact ---
	shockwave_ring = MeshInstance3D.new()
	var shock_mesh := TorusMesh.new()
	shock_mesh.inner_radius = 0.80
	shock_mesh.outer_radius = 1.06
	shock_mesh.rings = 32
	shock_mesh.ring_segments = 10
	shockwave_ring.mesh = shock_mesh
	shockwave_mat = StandardMaterial3D.new()
	shockwave_mat.albedo_color = Color(1.0, 0.55, 0.18, 0.88)
	shockwave_mat.emission_enabled = true
	shockwave_mat.emission = Color(1.0, 0.45, 0.10)
	shockwave_mat.emission_energy_multiplier = 2.6
	shockwave_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	shockwave_ring.material_override = shockwave_mat
	shockwave_ring.position = Vector3(0.0, 0.12, 0.0)
	shockwave_ring.scale = Vector3(1.0, 0.18, 1.0)
	shockwave_ring.visible = false
	add_child(shockwave_ring)


func _ease_out_cubic(t: float) -> float:
	var inv := 1.0 - clampf(t, 0.0, 1.0)
	return 1.0 - inv * inv * inv


func _smooth_joint_vec3(node: Node3D, target: Vector3, rate: float) -> void:
	node.rotation.x = lerp_angle(node.rotation.x, target.x, rate)
	node.rotation.y = lerp_angle(node.rotation.y, target.y, rate)
	node.rotation.z = lerp_angle(node.rotation.z, target.z, rate)


func _clamp_arena_velocity(vel_xz: Vector2) -> Vector2:
	var pos_xz := Vector2(global_position.x, global_position.z)
	var dist := pos_xz.length()
	if dist >= MAX_ARENA_RADIUS:
		var out_dir := pos_xz / maxf(dist, 0.001)
		var outward := vel_xz.dot(out_dir)
		if outward > 0.0:
			return vel_xz - out_dir * outward
	return vel_xz


func _update_cape(delta_time: float, wind_speed: float, wind_amp: float, base_lift: float) -> void:
	cape_pivot.rotation.x = lerp_angle(
		cape_pivot.rotation.x,
		base_lift + sin(idle_time * wind_speed) * (wind_amp * 0.55),
		clampf(delta_time * 8.0, 0.0, 1.0)
	)
	cape_pivot.rotation.y = lerp_angle(
		cape_pivot.rotation.y,
		cos(idle_time * (wind_speed * 0.65)) * (wind_amp * 0.30),
		clampf(delta_time * 6.0, 0.0, 1.0)
	)
	for i in range(tail_pivots.size()):
		var fi := float(i)
		tail_pivots[i].rotation.x = base_lift + sin(idle_time * (wind_speed * 1.15) + fi * 1.4) * wind_amp
		tail_pivots[i].rotation.y = cos(idle_time * (wind_speed * 0.8) + fi * 0.9) * (wind_amp * 0.65)


func _update_idle_anim(delta: float) -> void:
	var breathe := sin(idle_time * 1.9)
	var blend := clampf(delta * 6.0, 0.0, 1.0)
	_smooth_joint_vec3(upper_body_pivot, Vector3(-0.05 + breathe * 0.025, 0.0, 0.0), blend)
	_smooth_joint_vec3(head_pivot, Vector3(0.05 - breathe * 0.015, 0.0, 0.0), blend)

	_smooth_joint_vec3(left_leg_pivot, Vector3(0.14, 0.0, -0.06), blend)
	left_knee_pivot.rotation.x = lerp_angle(left_knee_pivot.rotation.x, -0.26, blend)
	_smooth_joint_vec3(right_leg_pivot, Vector3(-0.08, 0.0, 0.06), blend)
	right_knee_pivot.rotation.x = lerp_angle(right_knee_pivot.rotation.x, -0.18, blend)

	_smooth_joint_vec3(left_arm_pivot, Vector3(0.14 + breathe * 0.03, 0.0, -0.24), blend)
	left_elbow_pivot.rotation.x = lerp_angle(left_elbow_pivot.rotation.x, 0.56, blend)
	_smooth_joint_vec3(right_arm_pivot, Vector3(0.18 + breathe * 0.02, -0.10, 0.24), blend)
	right_elbow_pivot.rotation.x = lerp_angle(right_elbow_pivot.rotation.x, 0.50, blend)

	visual_root.position.y = lerpf(visual_root.position.y, -0.025 + breathe * 0.01, blend)
	visual_root.rotation.x = move_toward(visual_root.rotation.x, 0.0, delta * 8.0)
	_update_cape(delta, 2.2, 0.10, -0.14)


func _update_death_anim(delta: float) -> void:
	death_timer = minf(death_timer + delta, 0.72)
	var p := clampf(death_timer / 0.72, 0.0, 1.0)
	var e := _ease_out_cubic(p)

	# Knees buckle while body tips forward onto the arena floor without clipping underground
	visual_root.rotation.x = lerpf(0.0, -1.42, e)
	visual_root.position.y = lerpf(_death_start_vis_y, 0.36, e)

	upper_body_pivot.rotation = _death_start_upper.lerp(Vector3(-0.22, 0.0, 0.08), e)
	head_pivot.rotation = _death_start_head.lerp(Vector3(-0.25, 0.20, 0.0), e)

	left_leg_pivot.rotation = Vector3(lerpf(0.0, 0.58, e), 0.0, -0.12 * e)
	left_knee_pivot.rotation.x = lerpf(left_knee_pivot.rotation.x, -1.18, clampf(delta * 8.0, 0.0, 1.0))
	right_leg_pivot.rotation = Vector3(lerpf(0.0, 0.42, e), 0.0, 0.12 * e)
	right_knee_pivot.rotation.x = lerpf(right_knee_pivot.rotation.x, -0.95, clampf(delta * 8.0, 0.0, 1.0))

	left_arm_pivot.rotation = _death_start_l_arm.lerp(Vector3(0.45, 0.0, -0.68), e)
	left_elbow_pivot.rotation.x = lerpf(left_elbow_pivot.rotation.x, 0.32, clampf(delta * 8.0, 0.0, 1.0))
	right_arm_pivot.rotation = _death_start_r_arm.lerp(Vector3(0.28, 0.0, 0.72), e)
	right_elbow_pivot.rotation.x = lerpf(right_elbow_pivot.rotation.x, 0.22, clampf(delta * 8.0, 0.0, 1.0))

	_update_cape(delta, 1.6, 0.08, -0.18)


func _physics_process(delta: float) -> void:
	idle_time += delta
	strafe_cooldown = maxf(0.0, strafe_cooldown - delta)
	dash_cooldown = maxf(0.0, dash_cooldown - delta)
	leap_cooldown = maxf(0.0, leap_cooldown - delta)

	if shockwave_timer > 0.0:
		shockwave_timer = maxf(0.0, shockwave_timer - delta)
		var p := 1.0 - (shockwave_timer / 0.35)
		var ring_scale := lerpf(0.8, attack_radius * 1.1, p)
		shockwave_ring.scale = Vector3(ring_scale, 0.18, ring_scale)
		shockwave_mat.albedo_color.a = (1.0 - p) * 0.88
		shockwave_ring.visible = shockwave_timer > 0.0

	if hit_flash_timer > 0.0:
		hit_flash_timer = maxf(0.0, hit_flash_timer - delta)

	if not is_on_floor():
		velocity.y -= gravity * delta

	if is_dead:
		velocity.x = move_toward(velocity.x, 0.0, 12.0 * delta)
		velocity.z = move_toward(velocity.z, 0.0, 12.0 * delta)
		move_and_slide()
		body_mat.albedo_color = Color(1.0, 0.95, 0.95) if hit_flash_timer > 0.0 else base_body_color.darkened(0.22)
		visor_mat.emission_energy_multiplier = move_toward(visor_mat.emission_energy_multiplier, 0.15, delta * 3.5)
		hammer_core_mat.emission_energy_multiplier = move_toward(hammer_core_mat.emission_energy_multiplier, 0.2, delta * 3.0)
		_update_death_anim(delta)
		return

	if not is_instance_valid(player_ref) or player_ref.is_dead:
		velocity.x = move_toward(velocity.x, 0.0, 10.0 * delta)
		velocity.z = move_toward(velocity.z, 0.0, 10.0 * delta)
		move_and_slide()
		body_mat.albedo_color = Color(1.0, 0.95, 0.95) if hit_flash_timer > 0.0 else base_body_color
		telegraph_ring.visible = false
		sweep_mesh.visible = false
		_update_idle_anim(delta)
		return

	var to_player := player_ref.global_position - global_position
	to_player.y = 0.0
	var dist := to_player.length()
	var dir := to_player.normalized() if dist > 0.01 else Vector3.FORWARD

	match state:
		State.CHASE:
			body_mat.albedo_color = Color(1.0, 0.95, 0.95) if hit_flash_timer > 0.0 else base_body_color
			visor_mat.emission_energy_multiplier = lerpf(visor_mat.emission_energy_multiplier, 2.6, clampf(delta * 6.0, 0.0, 1.0))
			hammer_core_mat.emission_energy_multiplier = lerpf(hammer_core_mat.emission_energy_multiplier, 1.6, clampf(delta * 6.0, 0.0, 1.0))
			telegraph_ring.visible = false
			sweep_mesh.visible = false

			# In test mode, hold position in a breathing combat idle facing the player
			if test_mode:
				velocity.x = move_toward(velocity.x, 0.0, 20.0 * delta)
				velocity.z = move_toward(velocity.z, 0.0, 20.0 * delta)
				var idle_yaw := atan2(-dir.x, -dir.z)
				visual_root.rotation.y = lerp_angle(visual_root.rotation.y, idle_yaw, clampf(delta * 6.0, 0.0, 1.0))
				_update_idle_anim(delta)
				move_and_slide()
				return

			var target_yaw := atan2(-dir.x, -dir.z)
			visual_root.rotation.y = lerp_angle(visual_root.rotation.y, target_yaw, clampf(delta * 5.2, 0.0, 1.0))

			var chase_xz := _clamp_arena_velocity(Vector2(dir.x * move_speed, dir.z * move_speed))
			velocity.x = chase_xz.x
			velocity.z = chase_xz.y

			# Heavy stalking stride with bent knees, wide flexing arms, and torso twist
			walk_phase += delta * 5.4
			var s := sin(walk_phase)
			var left_lift := maxf(0.0, sin(walk_phase + 0.50))
			var right_lift := maxf(0.0, -sin(walk_phase + 0.50))
			var blend := clampf(delta * 10.0, 0.0, 1.0)

			_smooth_joint_vec3(left_leg_pivot, Vector3(-s * 0.50, 0.0, -0.05), blend)
			left_knee_pivot.rotation.x = lerp_angle(left_knee_pivot.rotation.x, -(0.16 + left_lift * 0.72), blend)
			_smooth_joint_vec3(right_leg_pivot, Vector3(s * 0.50, 0.0, 0.05), blend)
			right_knee_pivot.rotation.x = lerp_angle(right_knee_pivot.rotation.x, -(0.16 + right_lift * 0.72), blend)

			var twist := s * 0.14
			_smooth_joint_vec3(upper_body_pivot, Vector3(-0.15, twist, -s * 0.035), blend)
			_smooth_joint_vec3(head_pivot, Vector3(0.13, -twist * 0.85, s * 0.02), blend)

			_smooth_joint_vec3(left_arm_pivot, Vector3(s * 0.36 + 0.10, 0.0, -0.26), blend)
			left_elbow_pivot.rotation.x = lerp_angle(left_elbow_pivot.rotation.x, 0.62 + maxf(0.0, s) * 0.22, blend)
			_smooth_joint_vec3(right_arm_pivot, Vector3(-s * 0.22 + 0.20, -0.10, 0.26), blend)
			right_elbow_pivot.rotation.x = lerp_angle(right_elbow_pivot.rotation.x, 0.52 + maxf(0.0, -s) * 0.16, blend)

			visual_root.position.y = lerpf(visual_root.position.y, absf(s) * 0.075 - 0.05, blend)
			visual_root.rotation.x = move_toward(visual_root.rotation.x, 0.0, delta * 8.0)
			_update_cape(delta, 5.4, 0.20, -0.22 - absf(s) * 0.10)

			if dist > 8.2 and dash_cooldown <= 0.0 and is_on_floor():
				_dash_chain_slam = true
				_enter_dash_windup(dir)
			elif dist > 5.4 and dist <= 8.6 and leap_cooldown <= 0.0 and is_on_floor():
				_enter_leap_windup()
			elif dist > 4.2 and dist <= 7.2 and strafe_cooldown <= 0.0 and is_on_floor():
				_enter_strafe()
			elif dist <= attack_radius - 0.45:
				_choose_close_attack(dir)

		State.STRAFE:
			state_timer -= delta
			body_mat.albedo_color = Color(1.0, 0.95, 0.95) if hit_flash_timer > 0.0 else base_body_color
			visor_mat.emission_energy_multiplier = lerpf(visor_mat.emission_energy_multiplier, 3.0, clampf(delta * 8.0, 0.0, 1.0))

			var target_yaw := atan2(-dir.x, -dir.z)
			visual_root.rotation.y = lerp_angle(visual_root.rotation.y, target_yaw, clampf(delta * 10.0, 0.0, 1.0))

			# Sidestep around player while maintaining engaging distance
			var tangent := Vector3(-dir.z, 0.0, dir.x) * strafe_dir
			var radial_adjust := clampf((dist - 5.2) * 0.45, -0.6, 0.8)
			var move_v := (tangent + dir * radial_adjust).normalized() * (move_speed * 1.45)
			var strafe_xz := _clamp_arena_velocity(Vector2(move_v.x, move_v.z))
			velocity.x = strafe_xz.x
			velocity.z = strafe_xz.y

			# Flip strafe direction if near arena rim
			if Vector2(global_position.x, global_position.z).length() > MAX_ARENA_RADIUS - 0.8:
				strafe_dir = -strafe_dir

			# Nimble crouched duelist footwork
			walk_phase += delta * 8.5
			var s := sin(walk_phase)
			var blend := clampf(delta * 12.0, 0.0, 1.0)
			_smooth_joint_vec3(upper_body_pivot, Vector3(-0.22, -strafe_dir * 0.24, strafe_dir * 0.14), blend)
			_smooth_joint_vec3(head_pivot, Vector3(0.18, strafe_dir * 0.22, -strafe_dir * 0.06), blend)

			_smooth_joint_vec3(left_leg_pivot, Vector3(0.28 + s * 0.22, 0.0, -0.14 - maxf(0.0, -s * strafe_dir) * 0.16), blend)
			left_knee_pivot.rotation.x = lerp_angle(left_knee_pivot.rotation.x, -0.58 - absf(s) * 0.25, blend)
			_smooth_joint_vec3(right_leg_pivot, Vector3(0.24 - s * 0.22, 0.0, 0.14 + maxf(0.0, s * strafe_dir) * 0.16), blend)
			right_knee_pivot.rotation.x = lerp_angle(right_knee_pivot.rotation.x, -0.54 - absf(s) * 0.25, blend)

			_smooth_joint_vec3(left_arm_pivot, Vector3(0.28, 0.0, -0.34), blend)
			left_elbow_pivot.rotation.x = lerp_angle(left_elbow_pivot.rotation.x, 0.84, blend)
			_smooth_joint_vec3(right_arm_pivot, Vector3(0.06, -0.26, 0.30), blend)
			right_elbow_pivot.rotation.x = lerp_angle(right_elbow_pivot.rotation.x, 0.62, blend)

			visual_root.position.y = lerpf(visual_root.position.y, -0.09 + absf(s) * 0.04, blend)
			_update_cape(delta, 9.5, 0.26, -0.34)

			if dist <= attack_radius - 0.5:
				_choose_close_attack(dir)
			elif state_timer <= 0.0:
				strafe_cooldown = randf_range(2.8, 4.2)
				if dist > 6.2 and dash_cooldown <= 0.0:
					_enter_dash_windup(dir)
				elif dist > 5.2 and leap_cooldown <= 0.0:
					_enter_leap_windup()
				else:
					state = State.CHASE

		State.DASH_WINDUP:
			state_timer -= delta
			var progress := 1.0 - clampf(state_timer / DASH_WINDUP_DURATION, 0.0, 1.0)
			var e := _ease_out_cubic(progress)

			velocity.x = move_toward(velocity.x, 0.0, 24.0 * delta)
			velocity.z = move_toward(velocity.z, 0.0, 24.0 * delta)
			dash_dir = dir
			var target_yaw := atan2(-dir.x, -dir.z)
			visual_root.rotation.y = lerp_angle(visual_root.rotation.y, target_yaw, clampf(delta * 10.0, 0.0, 1.0))

			body_mat.albedo_color = Color(1.0, 0.95, 0.95) if hit_flash_timer > 0.0 else base_body_color.lerp(Color(0.95, 0.38, 0.14), progress * 0.65)
			visor_mat.emission_energy_multiplier = lerpf(2.6, 4.5, progress)
			hammer_core_mat.emission_energy_multiplier = lerpf(1.6, 3.2, progress)

			# Coiled sprinter telegraph echoing ninja dash windup
			upper_body_pivot.rotation = _windup_start_upper.lerp(Vector3(-0.34, 0.0, 0.0), e)
			head_pivot.rotation = _windup_start_head.lerp(Vector3(0.28, 0.0, 0.0), e)
			left_leg_pivot.rotation = _windup_start_l_leg.lerp(Vector3(0.58, 0.0, -0.10), e)
			left_knee_pivot.rotation.x = lerpf(_windup_start_l_knee, -0.96, e)
			right_leg_pivot.rotation = _windup_start_r_leg.lerp(Vector3(-0.28, 0.0, 0.10), e)
			right_knee_pivot.rotation.x = lerpf(_windup_start_r_knee, -0.58, e)
			left_arm_pivot.rotation = _windup_start_l_arm.lerp(Vector3(-0.62, 0.0, -0.28), e)
			left_elbow_pivot.rotation.x = lerpf(_windup_start_l_elbow, 0.34, e)
			right_arm_pivot.rotation = _windup_start_r_arm.lerp(Vector3(-0.70, -0.12, 0.28), e)
			right_elbow_pivot.rotation.x = lerpf(_windup_start_r_elbow, 0.28, e)
			visual_root.position.y = lerpf(_windup_start_vis_y, -0.15, e)
			_update_cape(delta, 8.0, 0.22, -0.28)

			if state_timer <= 0.0:
				state = State.DASH
				state_timer = DASH_DURATION
				dash_cooldown = randf_range(3.2, 4.6)

		State.DASH:
			state_timer -= delta
			var target_yaw := atan2(-dash_dir.x, -dash_dir.z)
			visual_root.rotation.y = lerp_angle(visual_root.rotation.y, target_yaw, clampf(delta * 14.0, 0.0, 1.0))

			var dash_xz := _clamp_arena_velocity(Vector2(dash_dir.x * DASH_SPEED, dash_dir.z * DASH_SPEED))
			velocity.x = dash_xz.x
			velocity.z = dash_xz.y

			# Deep ninja dash lean & swept-back arms/hammer
			var blend := clampf(delta * 20.0, 0.0, 1.0)
			_smooth_joint_vec3(upper_body_pivot, Vector3(-0.56, -0.14, 0.0), blend)
			_smooth_joint_vec3(head_pivot, Vector3(0.42, 0.12, 0.0), blend)
			_smooth_joint_vec3(left_leg_pivot, Vector3(0.62, 0.0, -0.06), blend)
			left_knee_pivot.rotation.x = lerp_angle(left_knee_pivot.rotation.x, -1.02, blend)
			_smooth_joint_vec3(right_leg_pivot, Vector3(-0.66, 0.0, 0.06), blend)
			right_knee_pivot.rotation.x = lerp_angle(right_knee_pivot.rotation.x, -0.74, blend)
			_smooth_joint_vec3(left_arm_pivot, Vector3(-0.96, 0.0, -0.28), blend)
			left_elbow_pivot.rotation.x = lerp_angle(left_elbow_pivot.rotation.x, 0.24, blend)
			_smooth_joint_vec3(right_arm_pivot, Vector3(-1.02, -0.14, 0.30), blend)
			right_elbow_pivot.rotation.x = lerp_angle(right_elbow_pivot.rotation.x, 0.20, blend)
			visual_root.position.y = lerpf(visual_root.position.y, -0.10, blend)
			_update_cape(delta, 18.0, 0.38, -0.96)

			if dist <= attack_radius - 0.55 or state_timer <= 0.0:
				velocity.x = 0.0
				velocity.z = 0.0
				if _dash_chain_slam:
					_dash_chain_slam = false
					_capture_windup_start()
					_enter_slam_windup(DASH_SLAM_WINDUP_DURATION)
				elif dist <= attack_radius + 0.3:
					_choose_close_attack(dir)
				else:
					state = State.CHASE

		State.LEAP_WINDUP:
			state_timer -= delta
			var progress := 1.0 - clampf(state_timer / LEAP_WINDUP_DURATION, 0.0, 1.0)
			var e := _ease_out_cubic(progress)

			velocity.x = move_toward(velocity.x, 0.0, 24.0 * delta)
			velocity.z = move_toward(velocity.z, 0.0, 24.0 * delta)
			var target_yaw := atan2(-dir.x, -dir.z)
			visual_root.rotation.y = lerp_angle(visual_root.rotation.y, target_yaw, clampf(delta * 9.0, 0.0, 1.0))

			body_mat.albedo_color = Color(1.0, 0.95, 0.95) if hit_flash_timer > 0.0 else base_body_color.lerp(Color(1.0, 0.48, 0.12), progress * 0.75)
			visor_mat.emission_energy_multiplier = lerpf(2.6, 4.2, progress)

			# Deep spring crouch before leaping skyward
			upper_body_pivot.rotation = _windup_start_upper.lerp(Vector3(-0.36, 0.0, 0.0), e)
			head_pivot.rotation = _windup_start_head.lerp(Vector3(0.32, 0.0, 0.0), e)
			left_leg_pivot.rotation = _windup_start_l_leg.lerp(Vector3(0.66, 0.0, -0.14), e)
			left_knee_pivot.rotation.x = lerpf(_windup_start_l_knee, -1.16, e)
			right_leg_pivot.rotation = _windup_start_r_leg.lerp(Vector3(0.56, 0.0, 0.14), e)
			right_knee_pivot.rotation.x = lerpf(_windup_start_r_knee, -1.06, e)
			left_arm_pivot.rotation = _windup_start_l_arm.lerp(Vector3(-0.32, 0.0, -0.34), e)
			left_elbow_pivot.rotation.x = lerpf(_windup_start_l_elbow, 0.65, e)
			right_arm_pivot.rotation = _windup_start_r_arm.lerp(Vector3(-0.28, 0.0, 0.34), e)
			right_elbow_pivot.rotation.x = lerpf(_windup_start_r_elbow, 0.58, e)
			visual_root.position.y = lerpf(_windup_start_vis_y, -0.22, e)
			_update_cape(delta, 7.0, 0.20, -0.14)

			if state_timer <= 0.0:
				# Compute safe landing spot clamped inside floating island
				var raw_target := player_ref.global_position
				var target_xz := Vector2(raw_target.x, raw_target.z)
				if target_xz.length() > MAX_ARENA_RADIUS - 0.6:
					target_xz = target_xz.normalized() * (MAX_ARENA_RADIUS - 0.6)
				var flight_time := (2.0 * LEAP_UP_SPEED) / gravity
				var delta_xz := target_xz - Vector2(global_position.x, global_position.z)
				leap_vel = Vector3(delta_xz.x / maxf(flight_time, 0.2), LEAP_UP_SPEED, delta_xz.y / maxf(flight_time, 0.2))
				velocity = leap_vel
				leap_elapsed = 0.0
				leap_cooldown = randf_range(5.2, 7.0)
				state = State.LEAP
				telegraph_ring.visible = true

		State.LEAP:
			leap_elapsed += delta
			var approx_flight := (2.0 * LEAP_UP_SPEED) / gravity
			var lp := clampf(leap_elapsed / maxf(approx_flight, 0.2), 0.0, 1.0)

			var leap_xz := _clamp_arena_velocity(Vector2(leap_vel.x, leap_vel.z))
			velocity.x = leap_xz.x
			velocity.z = leap_xz.y

			body_mat.albedo_color = Color(1.0, 0.95, 0.95) if hit_flash_timer > 0.0 else base_body_color.lerp(Color(1.0, 0.55, 0.12), lp)
			hammer_core_mat.emission_energy_multiplier = lerpf(2.8, 4.4, lp)

			# Airborne jump pose echoing player.gd's tucked rise -> overhead descending slam
			var blend := clampf(delta * 10.0, 0.0, 1.0)
			if velocity.y > 0.5:
				_smooth_joint_vec3(upper_body_pivot, Vector3(0.14, 0.0, 0.0), blend)
				_smooth_joint_vec3(head_pivot, Vector3(-0.08, 0.0, 0.0), blend)
				_smooth_joint_vec3(left_leg_pivot, Vector3(0.66, 0.0, -0.10), blend)
				left_knee_pivot.rotation.x = lerp_angle(left_knee_pivot.rotation.x, -1.16, blend)
				_smooth_joint_vec3(right_leg_pivot, Vector3(0.28, 0.0, 0.10), blend)
				right_knee_pivot.rotation.x = lerp_angle(right_knee_pivot.rotation.x, -0.92, blend)
			else:
				_smooth_joint_vec3(upper_body_pivot, Vector3(0.24, -0.16, 0.0), blend)
				_smooth_joint_vec3(head_pivot, Vector3(-0.14, 0.14, 0.0), blend)
				_smooth_joint_vec3(left_leg_pivot, Vector3(0.42, 0.0, -0.12), blend)
				left_knee_pivot.rotation.x = lerp_angle(left_knee_pivot.rotation.x, -0.62, blend)
				_smooth_joint_vec3(right_leg_pivot, Vector3(-0.16, 0.0, 0.12), blend)
				right_knee_pivot.rotation.x = lerp_angle(right_knee_pivot.rotation.x, -0.44, blend)

			# Raise both arms high overhead with explicit lerpf while soaring
			left_arm_pivot.rotation = left_arm_pivot.rotation.lerp(Vector3(2.05, 0.08, -0.24), clampf(delta * 9.0, 0.0, 1.0))
			left_elbow_pivot.rotation.x = lerpf(left_elbow_pivot.rotation.x, 0.72, clampf(delta * 9.0, 0.0, 1.0))
			right_arm_pivot.rotation = right_arm_pivot.rotation.lerp(Vector3(1.92, -0.10, 0.22), clampf(delta * 9.0, 0.0, 1.0))
			right_elbow_pivot.rotation.x = lerpf(right_elbow_pivot.rotation.x, 0.57, clampf(delta * 9.0, 0.0, 1.0))

			visual_root.position.y = lerpf(visual_root.position.y, 0.0, blend)
			_update_cape(delta, 14.0, 0.36, -0.48)

			# Keep telegraph projected on ground plane beneath the leaping boss
			var ring_scale := 0.45 + lp * 0.55
			telegraph_ring.position.y = -global_position.y + 0.14
			telegraph_ring.scale = Vector3(ring_scale, 1.0, ring_scale)
			telegraph_mat.albedo_color.a = lerpf(0.14, 0.44, lp)
			telegraph_rim_mat.albedo_color.a = lerpf(0.40, 0.96, lp)

			if (leap_elapsed > 0.16 and is_on_floor() and velocity.y <= 0.0) or leap_elapsed > 1.35:
				velocity.x = 0.0
				velocity.z = 0.0
				telegraph_ring.position.y = 0.04
				telegraph_ring.visible = false
				state = State.SLAM
				state_timer = SLAM_DURATION
				_capture_slam_start()
				_perform_slam()

		State.WINDUP:
			state_timer -= delta
			var progress := 1.0 - clampf(state_timer / maxf(_windup_duration_active, 0.01), 0.0, 1.0)
			var raise := _ease_out_cubic(minf(progress * 1.18, 1.0))

			body_mat.albedo_color = Color(1.0, 0.95, 0.95) if hit_flash_timer > 0.0 else base_body_color.lerp(Color(1.0, 0.55, 0.12), progress)
			visor_mat.emission_energy_multiplier = lerpf(2.6, 4.2, progress)
			hammer_core_mat.emission_energy_multiplier = lerpf(1.6, 4.0, progress)

			# Slowly track player only during first half of windup
			if progress < 0.5:
				var target_yaw := atan2(-dir.x, -dir.z)
				visual_root.rotation.y = lerp_angle(visual_root.rotation.y, target_yaw, clampf(delta * 3.8, 0.0, 1.0))

			# Dramatic wide crouch, torso coiled back, BOTH arms raised high overhead with bent elbows
			upper_body_pivot.rotation = _windup_start_upper.lerp(Vector3(0.26, -0.24, 0.0), raise)
			head_pivot.rotation = _windup_start_head.lerp(Vector3(-0.14, 0.22, 0.0), raise)

			left_leg_pivot.rotation = _windup_start_l_leg.lerp(Vector3(0.60, 0.0, -0.14), raise)
			left_knee_pivot.rotation.x = lerpf(_windup_start_l_knee, -0.95, raise)
			right_leg_pivot.rotation = _windup_start_r_leg.lerp(Vector3(-0.18, 0.0, 0.14), raise)
			right_knee_pivot.rotation.x = lerpf(_windup_start_r_knee, -0.58, raise)

			# Explicit lerpf so arms swing UP through the front (+0.2 -> +2.05) instead of wrapping behind
			left_arm_pivot.rotation = _windup_start_l_arm.lerp(Vector3(2.05, 0.10, -0.24), raise)
			left_elbow_pivot.rotation.x = lerpf(_windup_start_l_elbow, 0.72, raise)
			right_arm_pivot.rotation = _windup_start_r_arm.lerp(Vector3(1.92, -0.12, 0.22), raise)
			right_elbow_pivot.rotation.x = lerpf(_windup_start_r_elbow, 0.57, raise)

			visual_root.position.y = lerpf(_windup_start_vis_y, -0.16, raise)
			visual_root.rotation.x = move_toward(visual_root.rotation.x, 0.0, delta * 8.0)
			_update_cape(delta, 7.5, 0.18, -0.10)

			var ring_scale := 0.45 + progress * 0.55
			telegraph_ring.position.y = 0.04
			telegraph_ring.scale = Vector3(ring_scale, 1.0, ring_scale)
			telegraph_mat.albedo_color.a = lerpf(0.12, 0.40, progress)
			telegraph_rim_mat.albedo_color.a = lerpf(0.35, 0.92, progress)

			if state_timer <= 0.0:
				state = State.SLAM
				state_timer = SLAM_DURATION
				telegraph_ring.visible = false
				_capture_slam_start()
				_perform_slam()

		State.SLAM:
			state_timer -= delta
			var progress := 1.0 - clampf(state_timer / SLAM_DURATION, 0.0, 1.0)
			var snap := pow(progress, 0.52)

			body_mat.albedo_color = Color(1.0, 0.95, 0.95) if hit_flash_timer > 0.0 else Color(1.0, 0.55, 0.12).lerp(base_body_color, progress * 0.45)
			hammer_core_mat.emission_energy_multiplier = lerpf(4.4, 2.8, progress)

			# Explosive forward torso lunge, elbows straightening as both arms smash down
			upper_body_pivot.rotation = _slam_start_upper.lerp(Vector3(-0.56, 0.18, 0.0), snap)
			head_pivot.rotation = _slam_start_head.lerp(Vector3(0.36, -0.12, 0.0), snap)

			left_arm_pivot.rotation = _slam_start_l_arm.lerp(Vector3(0.52, 0.0, -0.34), snap)
			left_elbow_pivot.rotation.x = lerpf(_slam_start_l_elbow, 0.22, snap)
			right_arm_pivot.rotation = _slam_start_r_arm.lerp(Vector3(0.35, 0.08, 0.14), snap)
			right_elbow_pivot.rotation.x = lerpf(_slam_start_r_elbow, 0.08, snap)

			# Low planted impact lunge
			left_leg_pivot.rotation = left_leg_pivot.rotation.lerp(Vector3(0.55, 0.0, -0.10), clampf(delta * 20.0, 0.0, 1.0))
			left_knee_pivot.rotation.x = lerpf(left_knee_pivot.rotation.x, -0.75, clampf(delta * 20.0, 0.0, 1.0))
			right_leg_pivot.rotation = right_leg_pivot.rotation.lerp(Vector3(-0.40, 0.0, 0.10), clampf(delta * 20.0, 0.0, 1.0))
			right_knee_pivot.rotation.x = lerpf(right_knee_pivot.rotation.x, -0.16, clampf(delta * 20.0, 0.0, 1.0))

			visual_root.position.y = lerpf(_slam_start_vis_y, -0.125, snap)
			_update_cape(delta, 14.0, 0.34, -0.76)

			if state_timer <= 0.0:
				_enter_recover(RECOVER_DURATION)

		State.COMBO_WINDUP:
			state_timer -= delta
			var progress := 1.0 - clampf(state_timer / COMBO_WINDUP_DURATION, 0.0, 1.0)
			var e := _ease_out_cubic(progress)

			velocity.x = move_toward(velocity.x, 0.0, 22.0 * delta)
			velocity.z = move_toward(velocity.z, 0.0, 22.0 * delta)

			if progress < 0.72:
				combo_dir = dir
				var target_yaw := atan2(-dir.x, -dir.z)
				visual_root.rotation.y = lerp_angle(visual_root.rotation.y, target_yaw, clampf(delta * 7.5, 0.0, 1.0))

			body_mat.albedo_color = Color(1.0, 0.95, 0.95) if hit_flash_timer > 0.0 else base_body_color.lerp(Color(1.0, 0.42, 0.14), progress * 0.75)
			visor_mat.emission_energy_multiplier = lerpf(2.6, 4.0, progress)
			hammer_core_mat.emission_energy_multiplier = lerpf(1.6, 3.6, progress)

			# Coiled right-side stance telegraphing a wide horizontal kanabo sweep
			upper_body_pivot.rotation = _windup_start_upper.lerp(Vector3(-0.16, -0.68, 0.0), e)
			head_pivot.rotation = _windup_start_head.lerp(Vector3(0.14, 0.56, 0.0), e)
			right_arm_pivot.rotation = _windup_start_r_arm.lerp(Vector3(-0.08, -1.20, 0.28), e)
			right_elbow_pivot.rotation.x = lerpf(_windup_start_r_elbow, 0.54, e)
			left_arm_pivot.rotation = _windup_start_l_arm.lerp(Vector3(0.24, 0.0, -0.36), e)
			left_elbow_pivot.rotation.x = lerpf(_windup_start_l_elbow, 0.80, e)
			left_leg_pivot.rotation = _windup_start_l_leg.lerp(Vector3(0.42, 0.0, -0.10), e)
			left_knee_pivot.rotation.x = lerpf(_windup_start_l_knee, -0.58, e)
			right_leg_pivot.rotation = _windup_start_r_leg.lerp(Vector3(-0.32, 0.0, 0.10), e)
			right_knee_pivot.rotation.x = lerpf(_windup_start_r_knee, -0.32, e)
			visual_root.position.y = lerpf(_windup_start_vis_y, -0.09, e)
			_update_cape(delta, 7.5, 0.20, -0.22)

			if state_timer <= 0.0:
				state = State.COMBO_1
				state_timer = COMBO_1_DURATION
				combo_hit_done = false
				sweep_mesh.visible = true
				sweep_mesh.position = Vector3(0.0, 1.62, -1.45)

		State.COMBO_1:
			state_timer -= delta
			var progress := 1.0 - clampf(state_timer / COMBO_1_DURATION, 0.0, 1.0)
			var e := _ease_out_cubic(progress)
			var alpha := sin(clampf(progress, 0.0, 1.0) * PI) * 0.82

			# Forward lunge echoing player.gd's katana combo step
			var lunge := maxf(0.0, 1.0 - (progress / 0.65)) * 7.2
			var c1_xz := _clamp_arena_velocity(Vector2(combo_dir.x * lunge, combo_dir.z * lunge))
			velocity.x = c1_xz.x
			velocity.z = c1_xz.y

			# Crisp horizontal Right -> Left sweep
			upper_body_pivot.rotation = Vector3(lerpf(-0.16, -0.24, e), lerpf(-0.68, 0.72, e), 0.0)
			head_pivot.rotation = Vector3(0.14, -upper_body_pivot.rotation.y * 0.76, 0.0)
			right_arm_pivot.rotation = Vector3(lerpf(-0.08, -0.22, e), lerpf(-1.20, 1.15, e), lerpf(0.28, -0.18, e))
			right_elbow_pivot.rotation.x = lerpf(0.54, 0.16, e)
			left_arm_pivot.rotation = Vector3(lerpf(0.24, -0.44, e), 0.0, -0.36)
			left_elbow_pivot.rotation.x = 0.76
			left_leg_pivot.rotation = Vector3(0.46, 0.0, -0.08)
			left_knee_pivot.rotation.x = -0.58
			right_leg_pivot.rotation = Vector3(-0.36, 0.0, 0.08)
			right_knee_pivot.rotation.x = -0.28
			visual_root.position.y = -0.08
			_update_cape(delta, 14.0, 0.34, -0.56)

			sweep_mesh.rotation = Vector3(0.0, lerpf(-0.88, 0.88, e), 0.04)
			var s1 := 0.94 + e * 0.34
			sweep_mesh.scale = Vector3(s1, 0.11, s1)
			sweep_mat.albedo_color = Color(1.0, 0.48, 0.16, alpha)
			sweep_mat.emission = Color(1.0, 0.40, 0.10)

			if not combo_hit_done and progress >= 0.28:
				combo_hit_done = true
				_check_sweep_hit(attack_radius + 0.35, 0.05, attack_damage * 0.72, 8.5)

			if state_timer <= 0.0:
				state = State.COMBO_2
				state_timer = COMBO_2_DURATION
				combo_hit_done = false
				combo_dir = dir
				sweep_mesh.position = Vector3(0.0, 1.72, -1.52)

		State.COMBO_2:
			state_timer -= delta
			var progress := 1.0 - clampf(state_timer / COMBO_2_DURATION, 0.0, 1.0)
			var target_yaw := atan2(-combo_dir.x, -combo_dir.z)
			visual_root.rotation.y = lerp_angle(visual_root.rotation.y, target_yaw, clampf(delta * 10.0, 0.0, 1.0))

			# Brief coil then explosive reverse diagonal Left -> Right heavy cleave
			if progress < 0.26:
				var wp := progress / 0.26
				velocity.x = move_toward(velocity.x, 0.0, 20.0 * delta)
				velocity.z = move_toward(velocity.z, 0.0, 20.0 * delta)
				sweep_mat.albedo_color = Color(1.0, 0.38, 0.12, wp * 0.22)
				sweep_mesh.rotation = Vector3(0.0, 0.85, -0.36)
				upper_body_pivot.rotation = Vector3(-0.14, lerpf(0.72, 0.78, wp), -0.06 * wp)
				right_arm_pivot.rotation = Vector3(lerpf(-0.22, 0.42, wp), lerpf(1.15, 1.08, wp), lerpf(-0.18, -0.30, wp))
				right_elbow_pivot.rotation.x = lerpf(0.16, 0.62, wp)
			else:
				var sp := (progress - 0.26) / 0.74
				var se := _ease_out_cubic(sp)
				var alpha := sin(clampf(sp, 0.0, 1.0) * PI) * 0.90

				var lunge := maxf(0.0, 1.0 - (sp / 0.62)) * 8.4
				var c2_xz := _clamp_arena_velocity(Vector2(combo_dir.x * lunge, combo_dir.z * lunge))
				velocity.x = c2_xz.x
				velocity.z = c2_xz.y

				upper_body_pivot.rotation = Vector3(lerpf(-0.14, -0.30, se), lerpf(0.78, -0.68, se), lerpf(-0.06, 0.08, se))
				head_pivot.rotation = Vector3(0.18, -upper_body_pivot.rotation.y * 0.74, 0.0)
				right_arm_pivot.rotation = Vector3(lerpf(0.42, -0.36, se), lerpf(1.08, -1.14, se), lerpf(-0.30, 0.56, se))
				right_elbow_pivot.rotation.x = lerpf(0.62, 0.18, se)
				left_arm_pivot.rotation = Vector3(lerpf(-0.44, 0.28, se), 0.0, -0.38)
				left_elbow_pivot.rotation.x = 0.72
				left_leg_pivot.rotation = Vector3(0.50, 0.0, -0.10)
				left_knee_pivot.rotation.x = -0.62
				right_leg_pivot.rotation = Vector3(-0.38, 0.0, 0.10)
				right_knee_pivot.rotation.x = -0.32
				visual_root.position.y = -0.09
				_update_cape(delta, 15.0, 0.36, -0.66)

				sweep_mesh.rotation = Vector3(0.0, lerpf(0.88, -0.88, se), -0.38)
				var s2 := 1.02 + se * 0.42
				sweep_mesh.scale = Vector3(s2, 0.13, s2)
				sweep_mat.albedo_color = Color(1.0, 0.36, 0.10, alpha)
				sweep_mat.emission = Color(1.0, 0.28, 0.06)

				if not combo_hit_done and sp >= 0.24:
					combo_hit_done = true
					_check_sweep_hit(attack_radius + 0.55, -0.05, attack_damage * 0.90, 10.0)

			if state_timer <= 0.0:
				sweep_mesh.visible = false
				_enter_recover(0.76)

		State.RECOVER:
			state_timer -= delta
			var rec_progress := 1.0 - clampf(state_timer / maxf(_last_recover_duration, 0.01), 0.0, 1.0)
			var rise := smoothstep(0.45, 1.0, rec_progress)
			var pant := sin(idle_time * 7.0) * (1.0 - rise)
			var blend := clampf(delta * 7.5, 0.0, 1.0)

			velocity.x = move_toward(velocity.x, 0.0, 20.0 * delta)
			velocity.z = move_toward(velocity.z, 0.0, 20.0 * delta)
			sweep_mesh.visible = false

			body_mat.albedo_color = Color(1.0, 0.95, 0.95) if hit_flash_timer > 0.0 else base_body_color
			visor_mat.emission_energy_multiplier = lerpf(visor_mat.emission_energy_multiplier, 2.2, clampf(delta * 5.0, 0.0, 1.0))
			hammer_core_mat.emission_energy_multiplier = lerpf(hammer_core_mat.emission_energy_multiplier, 1.6, clampf(delta * 4.0, 0.0, 1.0))

			# Exhausted hunched recovery with heavy breathing, slowly rising back toward chase
			_smooth_joint_vec3(upper_body_pivot, Vector3(lerpf(-0.30, -0.10, rise) + pant * 0.04, 0.0, 0.0), blend)
			_smooth_joint_vec3(head_pivot, Vector3(lerpf(-0.20, 0.08, rise) - pant * 0.025, 0.0, 0.0), blend)

			_smooth_joint_vec3(left_arm_pivot, Vector3(lerpf(0.18, 0.12, rise), 0.0, -0.26), blend)
			left_elbow_pivot.rotation.x = lerp_angle(left_elbow_pivot.rotation.x, lerpf(0.30, 0.58, rise), blend)
			_smooth_joint_vec3(right_arm_pivot, Vector3(lerpf(0.14, 0.18, rise), -0.06, 0.22), blend)
			right_elbow_pivot.rotation.x = lerp_angle(right_elbow_pivot.rotation.x, lerpf(0.22, 0.52, rise), blend)

			_smooth_joint_vec3(left_leg_pivot, Vector3(lerpf(0.36, 0.14, rise), 0.0, -0.08), blend)
			left_knee_pivot.rotation.x = lerp_angle(left_knee_pivot.rotation.x, lerpf(-0.56, -0.24, rise), blend)
			_smooth_joint_vec3(right_leg_pivot, Vector3(lerpf(-0.26, -0.08, rise), 0.0, 0.08), blend)
			right_knee_pivot.rotation.x = lerp_angle(right_knee_pivot.rotation.x, lerpf(-0.28, -0.18, rise), blend)

			visual_root.position.y = lerpf(visual_root.position.y, lerpf(-0.10, -0.03, rise), blend)
			_update_cape(delta, 3.0, 0.12, lerpf(-0.32, -0.16, rise))

			if state_timer <= 0.0:
				state = State.CHASE
				if test_mode:
					_test_attack_active = false

	move_and_slide()


func _enter_slam_windup(duration: float) -> void:
	_windup_duration_active = duration
	state = State.WINDUP
	state_timer = duration
	telegraph_ring.position.y = 0.04
	telegraph_ring.visible = true


func _choose_close_attack(dir: Vector3) -> void:
	velocity.x = 0.0
	velocity.z = 0.0
	sweep_mesh.visible = false
	_capture_windup_start()
	if _next_close_attack % 2 == 0:
		_enter_slam_windup(WINDUP_DURATION)
	else:
		state = State.COMBO_WINDUP
		state_timer = COMBO_WINDUP_DURATION
		combo_dir = dir
		telegraph_ring.visible = false
	_next_close_attack += 1


func _enter_strafe() -> void:
	state = State.STRAFE
	state_timer = randf_range(0.75, 1.15)
	strafe_dir = -1.0 if randf() < 0.5 else 1.0
	telegraph_ring.visible = false
	sweep_mesh.visible = false


func _enter_dash_windup(dir: Vector3) -> void:
	state = State.DASH_WINDUP
	state_timer = DASH_WINDUP_DURATION
	dash_dir = dir
	velocity.x = 0.0
	velocity.z = 0.0
	telegraph_ring.visible = false
	sweep_mesh.visible = false
	_capture_windup_start()


func _enter_leap_windup() -> void:
	state = State.LEAP_WINDUP
	state_timer = LEAP_WINDUP_DURATION
	velocity.x = 0.0
	velocity.z = 0.0
	telegraph_ring.visible = false
	sweep_mesh.visible = false
	_capture_windup_start()


func _enter_recover(duration: float) -> void:
	state = State.RECOVER
	_last_recover_duration = duration
	state_timer = duration
	sweep_mesh.visible = false


func _capture_windup_start() -> void:
	_windup_start_upper = upper_body_pivot.rotation
	_windup_start_head = head_pivot.rotation
	_windup_start_l_arm = left_arm_pivot.rotation
	_windup_start_l_elbow = left_elbow_pivot.rotation.x
	_windup_start_r_arm = right_arm_pivot.rotation
	_windup_start_r_elbow = right_elbow_pivot.rotation.x
	_windup_start_l_leg = left_leg_pivot.rotation
	_windup_start_l_knee = left_knee_pivot.rotation.x
	_windup_start_r_leg = right_leg_pivot.rotation
	_windup_start_r_knee = right_knee_pivot.rotation.x
	_windup_start_vis_y = visual_root.position.y


func _capture_slam_start() -> void:
	_slam_start_upper = upper_body_pivot.rotation
	_slam_start_head = head_pivot.rotation
	_slam_start_l_arm = left_arm_pivot.rotation
	_slam_start_l_elbow = left_elbow_pivot.rotation.x
	_slam_start_r_arm = right_arm_pivot.rotation
	_slam_start_r_elbow = right_elbow_pivot.rotation.x
	_slam_start_vis_y = visual_root.position.y


func _check_sweep_hit(reach: float, min_dot: float, dmg: float, knockback_speed: float) -> void:
	if not is_instance_valid(player_ref) or player_ref.is_dead:
		return
	var flat_diff := player_ref.global_position - global_position
	flat_diff.y = 0.0
	var height_diff := absf(player_ref.global_position.y - global_position.y)
	var dist := flat_diff.length()
	if dist <= reach and height_diff < 2.6:
		var facing := Vector3(-sin(visual_root.rotation.y), 0.0, -cos(visual_root.rotation.y))
		var dot := facing.dot(flat_diff.normalized()) if dist > 0.01 else 1.0
		if dist <= 1.8 or dot >= min_dot:
			var push_dir := flat_diff.normalized() if dist > 0.01 else Vector3.BACK
			player_ref.take_damage(dmg, push_dir * knockback_speed)


func _perform_slam() -> void:
	shockwave_timer = 0.35
	shockwave_ring.visible = true
	slam_impact.emit()

	if is_instance_valid(player_ref) and not player_ref.is_dead:
		var flat_diff := player_ref.global_position - global_position
		flat_diff.y = 0.0
		var height_diff := player_ref.global_position.y - global_position.y
		if flat_diff.length() <= attack_radius and height_diff < 1.8:
			var push_dir := flat_diff.normalized() if flat_diff.length_squared() > 0.001 else Vector3.BACK
			player_ref.take_damage(attack_damage, push_dir * 10.5)


func take_damage(amount: float) -> void:
	if is_dead:
		return
	hp = maxf(0.0, hp - amount)
	hit_flash_timer = 0.12
	if test_mode and hp <= 0.0:
		hp = max_hp
		hp_changed.emit(hp, max_hp)
		return
	hp_changed.emit(hp, max_hp)
	if hp <= 0.0:
		is_dead = true
		telegraph_ring.visible = false
		sweep_mesh.visible = false
		death_timer = 0.0
		_death_start_vis_y = visual_root.position.y
		_death_start_upper = upper_body_pivot.rotation
		_death_start_head = head_pivot.rotation
		_death_start_l_arm = left_arm_pivot.rotation
		_death_start_r_arm = right_arm_pivot.rotation
		died.emit()
