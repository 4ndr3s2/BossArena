extends Node3D

@export var island_radius := 16.0

var floating_chunks: Array[Dictionary] = []
var cloud_nodes: Array[Dictionary] = []
var time_acc := 0.0


func _ready() -> void:
	_build_grass_top()
	_build_rock_underside()
	_build_arena_markings()
	_build_rim_details()
	_build_hanging_vines()
	_build_floating_chunks()
	_build_sky_clouds()


func _process(delta: float) -> void:
	time_acc += delta

	for item in floating_chunks:
		var node: Node3D = item["node"]
		var base_y: float = item["base_y"]
		var speed: float = item["speed"]
		var amp: float = item["amp"]
		var phase: float = item["phase"]
		node.position.y = base_y + sin(time_acc * speed + phase) * amp
		node.rotation.y += delta * item["spin"]

	for item in cloud_nodes:
		var node: Node3D = item["node"]
		var speed: float = item["speed"]
		node.position.x += delta * speed
		if node.position.x > 75.0:
			node.position.x = -75.0


func _build_grass_top() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 4201

	# Organic scalloped grass cap slightly overhanging the rock cliff
	var segs := 36
	var outer_pts: Array[Vector3] = []
	for i in range(segs):
		var a := (float(i) / float(segs)) * TAU
		var r := island_radius + 0.35 + sin(a * 5.0) * 0.45 + cos(a * 9.0 + 0.8) * 0.25 + rng.randf_range(-0.18, 0.18)
		outer_pts.append(Vector3(cos(a) * r, 0.0, sin(a) * r))

	var grass_mat := StandardMaterial3D.new()
	grass_mat.albedo_color = Color(0.32, 0.66, 0.28)
	grass_mat.roughness = 0.92

	var turf_side_mat := StandardMaterial3D.new()
	turf_side_mat.albedo_color = Color(0.24, 0.50, 0.22)
	turf_side_mat.roughness = 0.95

	# Flat top disc (perfectly level at y=0.0 so combat matches collision)
	var top_st := SurfaceTool.new()
	top_st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var center := Vector3(0.0, 0.0, 0.0)
	for i in range(segs):
		var p1 := outer_pts[i]
		var p2 := outer_pts[(i + 1) % segs]
		top_st.set_normal(Vector3.UP)
		top_st.add_vertex(center)
		top_st.set_normal(Vector3.UP)
		top_st.add_vertex(p1)
		top_st.set_normal(Vector3.UP)
		top_st.add_vertex(p2)
	var top_inst := MeshInstance3D.new()
	top_inst.name = "GrassTop"
	top_inst.mesh = top_st.commit()
	top_inst.material_override = grass_mat
	add_child(top_inst)

	# Overhanging mossy grass lip dipping unevenly down the edge
	var lip_st := SurfaceTool.new()
	lip_st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var lip_bottom: Array[Vector3] = []
	for i in range(segs):
		var p := outer_pts[i]
		var drop := 0.85 + absf(sin(float(i) * 1.15)) * 0.55 + rng.randf_range(0.0, 0.35)
		lip_bottom.append(Vector3(p.x * 0.97, -drop, p.z * 0.97))

	for i in range(segs):
		var ni := (i + 1) % segs
		_add_flat_quad(lip_st, outer_pts[i], outer_pts[ni], lip_bottom[ni], lip_bottom[i])
	var lip_inst := MeshInstance3D.new()
	lip_inst.name = "GrassLip"
	lip_inst.mesh = lip_st.commit()
	lip_inst.material_override = turf_side_mat
	add_child(lip_inst)


func _build_rock_underside() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 7731

	var segs := 28
	var rings: Array[Array] = []
	var ring_specs := [
		{"y": -0.75, "r": island_radius * 0.98, "wob": 0.65},
		{"y": -2.4, "r": island_radius * 0.86, "wob": 1.1},
		{"y": -4.8, "r": island_radius * 0.64, "wob": 1.25},
		{"y": -7.8, "r": island_radius * 0.39, "wob": 1.0},
		{"y": -10.8, "r": island_radius * 0.17, "wob": 0.55},
	]

	for spec in ring_specs:
		var pts: Array[Vector3] = []
		var base_y: float = spec["y"]
		var base_r: float = spec["r"]
		var wob: float = spec["wob"]
		for i in range(segs):
			var a := (float(i) / float(segs)) * TAU
			var r := base_r + sin(a * 4.0 + base_y) * wob * 0.6 + rng.randf_range(-wob, wob) * 0.55
			var y := base_y + rng.randf_range(-0.45, 0.45)
			pts.append(Vector3(cos(a) * r, y, sin(a) * r))
		rings.append(pts)

	var tip := Vector3(rng.randf_range(-0.9, 0.9), -13.6, rng.randf_range(-0.9, 0.9))

	var rock_st := SurfaceTool.new()
	rock_st.begin(Mesh.PRIMITIVE_TRIANGLES)

	# Band colors for subtle strata from warm earth near grass to cool slate at tip
	var band_colors := [
		Color(0.46, 0.36, 0.27),
		Color(0.42, 0.37, 0.33),
		Color(0.36, 0.35, 0.36),
		Color(0.30, 0.31, 0.35),
	]

	for b in range(rings.size() - 1):
		var r_top: Array = rings[b]
		var r_bot: Array = rings[b + 1]
		var base_col: Color = band_colors[b]
		for i in range(segs):
			var ni := (i + 1) % segs
			var tint := rng.randf_range(-0.045, 0.045)
			var c := Color(
				clampf(base_col.r + tint, 0.0, 1.0),
				clampf(base_col.g + tint, 0.0, 1.0),
				clampf(base_col.b + tint, 0.0, 1.0)
			)
			_add_flat_quad_colored(rock_st, r_top[i], r_top[ni], r_bot[ni], r_bot[i], c)

	# Bottom cone to jagged tip
	var last_ring: Array = rings[rings.size() - 1]
	for i in range(segs):
		var ni := (i + 1) % segs
		var tint := rng.randf_range(-0.04, 0.04)
		var c := Color(0.26 + tint, 0.28 + tint, 0.33 + tint)
		_add_flat_tri_colored(rock_st, last_ring[i], last_ring[ni], tip, c)

	var rock_mat := StandardMaterial3D.new()
	rock_mat.vertex_color_use_as_albedo = true
	rock_mat.roughness = 0.94

	var rock_inst := MeshInstance3D.new()
	rock_inst.name = "RockUnderside"
	rock_inst.mesh = rock_st.commit()
	rock_inst.material_override = rock_mat
	add_child(rock_inst)


func _build_arena_markings() -> void:
	# Subtle compacted dirt / ancient stone battle circle in the center for visual clarity
	var dirt_mat := StandardMaterial3D.new()
	dirt_mat.albedo_color = Color(0.76, 0.70, 0.56)
	dirt_mat.roughness = 0.95

	var center_disc := MeshInstance3D.new()
	var disc_mesh := CylinderMesh.new()
	disc_mesh.top_radius = 9.4
	disc_mesh.bottom_radius = 9.6
	disc_mesh.height = 0.04
	disc_mesh.radial_segments = 32
	center_disc.mesh = disc_mesh
	center_disc.material_override = dirt_mat
	center_disc.position = Vector3(0.0, 0.005, 0.0)
	add_child(center_disc)

	# Weathered stone border ring around the arena
	var stone_mat := StandardMaterial3D.new()
	stone_mat.albedo_color = Color(0.58, 0.59, 0.57)
	stone_mat.roughness = 0.88

	var ring := MeshInstance3D.new()
	var torus := TorusMesh.new()
	torus.inner_radius = 9.15
	torus.outer_radius = 9.65
	torus.rings = 32
	torus.ring_segments = 8
	ring.mesh = torus
	ring.material_override = stone_mat
	ring.position = Vector3(0.0, 0.02, 0.0)
	ring.scale = Vector3(1.0, 0.14, 1.0)
	add_child(ring)

	# Small decorative stone tiles around the center
	var rng := RandomNumberGenerator.new()
	rng.seed = 909
	for i in range(10):
		var a := (float(i) / 10.0) * TAU + rng.randf_range(-0.12, 0.12)
		var r := rng.randf_range(10.6, 13.0)
		var slab := MeshInstance3D.new()
		var slab_mesh := CylinderMesh.new()
		slab_mesh.top_radius = rng.randf_range(0.45, 0.9)
		slab_mesh.bottom_radius = slab_mesh.top_radius * 1.1
		slab_mesh.height = 0.08
		slab_mesh.radial_segments = 6
		slab.mesh = slab_mesh
		slab.material_override = stone_mat
		slab.position = Vector3(cos(a) * r, 0.01, sin(a) * r)
		slab.rotation.y = rng.randf_range(0.0, TAU)
		add_child(slab)


func _build_rim_details() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 1337

	var rock_mat := StandardMaterial3D.new()
	rock_mat.albedo_color = Color(0.50, 0.51, 0.52)
	rock_mat.roughness = 0.9

	var bush_mat := StandardMaterial3D.new()
	bush_mat.albedo_color = Color(0.22, 0.54, 0.24)
	bush_mat.roughness = 0.9

	var bush_mat_alt := StandardMaterial3D.new()
	bush_mat_alt.albedo_color = Color(0.30, 0.62, 0.25)
	bush_mat_alt.roughness = 0.9

	var trunk_mat := StandardMaterial3D.new()
	trunk_mat.albedo_color = Color(0.42, 0.28, 0.17)
	trunk_mat.roughness = 0.92

	# Low boulders & grass bushes along the outer rim (never blocking the camera)
	for i in range(18):
		var a := (float(i) / 18.0) * TAU + rng.randf_range(-0.1, 0.1)
		var r := island_radius - rng.randf_range(0.6, 1.8)
		var pos := Vector3(cos(a) * r, 0.0, sin(a) * r)

		if i % 2 == 0:
			var rock := MeshInstance3D.new()
			var r_mesh := SphereMesh.new()
			r_mesh.radius = rng.randf_range(0.38, 0.72)
			r_mesh.height = r_mesh.radius * 1.4
			r_mesh.radial_segments = 6
			r_mesh.rings = 3
			rock.mesh = r_mesh
			rock.material_override = rock_mat
			rock.position = pos + Vector3(0.0, r_mesh.radius * 0.25, 0.0)
			rock.scale = Vector3(rng.randf_range(0.9, 1.4), rng.randf_range(0.55, 0.9), rng.randf_range(0.9, 1.3))
			rock.rotation.y = rng.randf_range(0.0, TAU)
			add_child(rock)
		else:
			var bush := MeshInstance3D.new()
			var b_mesh := SphereMesh.new()
			b_mesh.radius = rng.randf_range(0.36, 0.62)
			b_mesh.height = b_mesh.radius * 1.5
			b_mesh.radial_segments = 7
			b_mesh.rings = 4
			bush.mesh = b_mesh
			bush.material_override = bush_mat if (i % 4 == 1) else bush_mat_alt
			bush.position = pos + Vector3(0.0, b_mesh.radius * 0.42, 0.0)
			bush.scale = Vector3(1.15, 0.8, 1.15)
			add_child(bush)

	# 3 small stylized cliff trees perched on outer ledges away from initial camera line
	var tree_angles := [-2.35, -0.78, 2.55]
	for idx in range(tree_angles.size()):
		var a: float = tree_angles[idx]
		var r := island_radius - 0.55
		var tree := Node3D.new()
		tree.name = "CliffTree_%d" % idx
		tree.position = Vector3(cos(a) * r, -0.25, sin(a) * r)
		tree.rotation.y = a + rng.randf_range(-0.3, 0.3)
		add_child(tree)

		var trunk := MeshInstance3D.new()
		var t_mesh := CylinderMesh.new()
		t_mesh.top_radius = 0.14
		t_mesh.bottom_radius = 0.24
		t_mesh.height = 1.9
		t_mesh.radial_segments = 7
		trunk.mesh = t_mesh
		trunk.material_override = trunk_mat
		trunk.position = Vector3(0.0, 0.85, 0.0)
		trunk.rotation.z = 0.18
		tree.add_child(trunk)

		# Layered pine/leaf tufts
		for tier in range(3):
			var leaves := MeshInstance3D.new()
			var c_mesh := CylinderMesh.new()
			c_mesh.top_radius = 0.08
			c_mesh.bottom_radius = 1.25 - float(tier) * 0.28
			c_mesh.height = 1.15
			c_mesh.radial_segments = 7
			leaves.mesh = c_mesh
			leaves.material_override = bush_mat if tier % 2 == 0 else bush_mat_alt
			leaves.position = Vector3(-0.18 - float(tier) * 0.06, 1.65 + float(tier) * 0.7, 0.0)
			tree.add_child(leaves)


func _build_hanging_vines() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 5150

	var vine_mat := StandardMaterial3D.new()
	vine_mat.albedo_color = Color(0.20, 0.44, 0.19)
	vine_mat.roughness = 0.9

	for i in range(16):
		var a := (float(i) / 16.0) * TAU + rng.randf_range(-0.15, 0.15)
		var r := island_radius + rng.randf_range(-0.4, 0.15)
		var length := rng.randf_range(1.6, 4.4)
		var vine := MeshInstance3D.new()
		var v_mesh := CylinderMesh.new()
		v_mesh.top_radius = 0.09
		v_mesh.bottom_radius = 0.03
		v_mesh.height = length
		v_mesh.radial_segments = 5
		vine.mesh = v_mesh
		vine.material_override = vine_mat
		vine.position = Vector3(cos(a) * r, -0.7 - length * 0.5, sin(a) * r)
		vine.rotation.z = rng.randf_range(-0.08, 0.08)
		add_child(vine)


func _build_floating_chunks() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 8080

	var rock_mat := StandardMaterial3D.new()
	rock_mat.albedo_color = Color(0.42, 0.38, 0.35)
	rock_mat.roughness = 0.94

	var grass_mat := StandardMaterial3D.new()
	grass_mat.albedo_color = Color(0.32, 0.65, 0.28)
	grass_mat.roughness = 0.92

	for i in range(7):
		var a := (float(i) / 7.0) * TAU + rng.randf_range(-0.22, 0.22)
		var dist := rng.randf_range(20.5, 29.0)
		var base_y := rng.randf_range(-7.5, 1.5)
		var chunk_scale := rng.randf_range(0.75, 1.85)

		var chunk := Node3D.new()
		chunk.name = "FloatingChunk_%d" % i
		chunk.position = Vector3(cos(a) * dist, base_y, sin(a) * dist)
		add_child(chunk)

		var rock := MeshInstance3D.new()
		var cone := CylinderMesh.new()
		cone.top_radius = 1.45 * chunk_scale
		cone.bottom_radius = 0.22 * chunk_scale
		cone.height = 2.6 * chunk_scale
		cone.radial_segments = 6
		rock.mesh = cone
		rock.material_override = rock_mat
		rock.position = Vector3(0.0, -1.3 * chunk_scale, 0.0)
		chunk.add_child(rock)

		if i % 2 == 0:
			var cap := MeshInstance3D.new()
			var cap_mesh := CylinderMesh.new()
			cap_mesh.top_radius = 1.5 * chunk_scale
			cap_mesh.bottom_radius = 1.45 * chunk_scale
			cap_mesh.height = 0.32 * chunk_scale
			cap_mesh.radial_segments = 6
			cap.mesh = cap_mesh
			cap.material_override = grass_mat
			cap.position = Vector3(0.0, 0.08 * chunk_scale, 0.0)
			chunk.add_child(cap)

		floating_chunks.append({
			"node": chunk,
			"base_y": base_y,
			"speed": rng.randf_range(0.6, 1.3),
			"amp": rng.randf_range(0.35, 0.85),
			"phase": rng.randf_range(0.0, TAU),
			"spin": rng.randf_range(-0.08, 0.08),
		})


func _build_sky_clouds() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 2026

	var cloud_mat := StandardMaterial3D.new()
	cloud_mat.albedo_color = Color(0.96, 0.98, 1.0, 0.92)
	cloud_mat.roughness = 1.0
	cloud_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA

	for i in range(12):
		var cloud := Node3D.new()
		cloud.name = "Cloud_%d" % i
		cloud.position = Vector3(
			rng.randf_range(-65.0, 65.0),
			rng.randf_range(-16.0, -4.5),
			rng.randf_range(-60.0, 40.0)
		)
		# Keep clouds outside the direct center underside so they frame the island
		if absf(cloud.position.x) < 16.0 and absf(cloud.position.z) < 16.0:
			cloud.position.y -= 9.0
		add_child(cloud)

		var puff_count := rng.randi_range(3, 5)
		for p in range(puff_count):
			var puff := MeshInstance3D.new()
			var s_mesh := SphereMesh.new()
			s_mesh.radius = rng.randf_range(2.6, 4.8)
			s_mesh.height = s_mesh.radius * 1.1
			s_mesh.radial_segments = 10
			s_mesh.rings = 6
			puff.mesh = s_mesh
			puff.material_override = cloud_mat
			puff.position = Vector3(
				(float(p) - float(puff_count) * 0.5) * rng.randf_range(2.8, 3.8),
				rng.randf_range(-0.6, 0.9),
				rng.randf_range(-2.2, 2.2)
			)
			puff.scale = Vector3(1.4, 0.55, 1.15)
			cloud.add_child(puff)

		cloud_nodes.append({
			"node": cloud,
			"speed": rng.randf_range(0.55, 1.5),
		})


func _add_flat_quad(st: SurfaceTool, a: Vector3, b: Vector3, c: Vector3, d: Vector3) -> void:
	# CW winding for Godot front faces when looking from outside
	var n1 := (c - a).cross(d - a).normalized()
	st.set_normal(n1); st.add_vertex(a)
	st.set_normal(n1); st.add_vertex(d)
	st.set_normal(n1); st.add_vertex(c)

	var n2 := (b - a).cross(c - a).normalized()
	st.set_normal(n2); st.add_vertex(a)
	st.set_normal(n2); st.add_vertex(c)
	st.set_normal(n2); st.add_vertex(b)


func _add_flat_quad_colored(st: SurfaceTool, a: Vector3, b: Vector3, c: Vector3, d: Vector3, col: Color) -> void:
	var n1 := (c - a).cross(d - a).normalized()
	st.set_color(col); st.set_normal(n1); st.add_vertex(a)
	st.set_color(col); st.set_normal(n1); st.add_vertex(d)
	st.set_color(col); st.set_normal(n1); st.add_vertex(c)

	var n2 := (b - a).cross(c - a).normalized()
	st.set_color(col); st.set_normal(n2); st.add_vertex(a)
	st.set_color(col); st.set_normal(n2); st.add_vertex(c)
	st.set_color(col); st.set_normal(n2); st.add_vertex(b)


func _add_flat_tri_colored(st: SurfaceTool, a: Vector3, b: Vector3, c: Vector3, col: Color) -> void:
	var n := (b - a).cross(c - a).normalized()
	st.set_color(col); st.set_normal(n); st.add_vertex(a)
	st.set_color(col); st.set_normal(n); st.add_vertex(c)
	st.set_color(col); st.set_normal(n); st.add_vertex(b)
