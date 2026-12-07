extends Node3D

const RING_LENGTH := 2665.9 # im so used to python GDscripts is def different
const VISUAL_SCALE := 0.01
const SEGMENT_SPACING := 23 #idk corrding to scaling 60 seems ok
const COLLISION_FRAC := 0.5
@export var ring_path: Path3D
@export var visuals_parent: Node3D
@export var segment_scene: PackedScene
@export var atlas_detector_node : Node3D
@export var particle_mesh: Node3D
@export var camera: Camera3D
@export var sim_time_scale := 0.05
@export var cam_move_speed := 80.0
@export var slow_mo_scale := 0.99
@export var supports_parent: Node3D
@export var supports_template: Node3D
@export var support_count := 16
@export var ring_radius := 424.5 #export list getting too long so imma do it in line 34 ig for dragging mouse

var distance_m := 0.0
var energy_gev := 450.0 #gigaelectronvolts if ur wondering
var _collision_world_pos := Vector3.ZERO
var _proton_a: MeshInstance3D = null
var _proton_b: MeshInstance3D = null
var _debris_parent : Node3D = null #i keep typing false as False as yk python
var _beams_fired := false
var _collided := false
var _proton_progress := 0.0
var _mouse_dragging := false
var _yaw := 0 #ok some deja vu from rockets
var _pitch := 0
var _orbit_enabled := false
var _collision_attempts := 0 #variable lisyt getting tooo long now
var _total_hard_collisions := 0
@export var mouse_sensitivity := 0.005
@export var orbit_distance := 40
@export var protons_per_bunch := 1.15e11 #yep that many protons in one go!
@export var crossing_rate_hz := 40e6
@export var hard_scatter_prob := 1e-9
@export var force_collision_on_key := true
func _ready() -> void:
	if not atlas_detector_node:
		atlas_detector_node = get_node_or_null("Atlasdetector") as Node3D
		if not atlas_detector_node:
			atlas_detector_node = get_node_or_null("Atlasdetector") as Node3D
	if camera:
		camera.current = true
	_clear_visuals()
	#_populate_segments()
	_place_atlas_at_collision()
	_setup_collision_nodes()
	_spawn_supports_around_ring()
func _spawn_supports_around_ring() -> void:
	if not supports_template or not supports_parent:
		return
	supports_template.visible = false
	for i in range(support_count):
		var angle := TAU * float(i) / float(support_count)
		var copy := supports_template.duplicate() as Node3D
		supports_parent.add_child(copy)
		copy.visible = true
		copy.position = Vector3(
			cos(angle) * ring_radius,
			supports_template.position.y, 
			sin(angle) * ring_radius
		)
		copy.rotation = Vector3(0, -angle, 0)
func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventMouseButton:
		if event.button_index == MOUSE_BUTTON_RIGHT:
			_mouse_dragging = event.pressed
			if event.pressed:
				_orbit_enabled = true
		elif event.button_index == MOUSE_BUTTON_WHEEL_UP and event.pressed:
			orbit_distance = max(5, orbit_distance - 3)
		elif event.button_index == MOUSE_BUTTON_WHEEL_DOWN and event.pressed:
			orbit_distance += 3

	elif event is InputEventMouseMotion and _mouse_dragging:
		_yaw -= event.relative.x * mouse_sensitivity
		_pitch -= event.relative.y * mouse_sensitivity
		_pitch = clamp(_pitch, -1.2, 1.2)

	if event is InputEventKey and event.pressed and not event.echo:
		if event.keycode == KEY_C and camera:
			print("camera pos:", camera.global_position)
		elif event.keycode == KEY_F:
			_orbit_enabled = false
			focus_atlas()
		elif event.keycode == KEY_G:
			_orbit_enabled = false
			focus_ring_center()
		elif event.keycode == KEY_P:
			fire_proton_collision()
		elif event.keycode == KEY_R:
			reset_collision_sim()
	elif event is InputEventMouseMotion and _mouse_dragging:
		_yaw -= event.relative.x * mouse_sensitivity
		_pitch -= event.relative.y * mouse_sensitivity
		_pitch = clamp(_pitch, -1.2, 1.2)
	if event is InputEventKey and event.pressed and not event.echo:
		if event.keycode == KEY_C and camera:
			print("camera pos:", camera.global_position)
		elif event.keycode == KEY_F:
			focus_atlas()
		elif event.keycode == KEY_G:
			focus_ring_center()
		elif event.keycode == KEY_P:
			fire_proton_collision()
		elif event.keycode == KEY_R:
			reset_collision_sim()
func _update_orbit_camera() -> void:
	if not camera:
		return
	var target := _collision_world_pos
	if target == Vector3.ZERO and atlas_detector_node:
		target = atlas_detector_node.global_position
	var offset := Vector3(
		sin(_yaw) * cos(_pitch),
		sin(_pitch),
		cos(_yaw) * cos(_pitch)
	) * orbit_distance
	camera.global_position = target + offset
	camera.look_at(target, Vector3.UP)
func _physics_process(delta: float) -> void:
	var active_scale := slow_mo_scale if _collided else sim_time_scale
	energy_gev = minf(energy_gev + 150.0 * active_scale * delta, 6800.0)
	var beta := _calc_beta(energy_gev)
	var speed_mps := 299792458.0 * beta
	distance_m = fposmod(distance_m + speed_mps * active_scale * delta, RING_LENGTH)

	if ring_path and ring_path.curve and particle_mesh:
		var frac := distance_m / RING_LENGTH
		var curve_dist := frac * ring_path.curve.get_baked_length()
		var xform := ring_path.curve.sample_baked_with_rotation(curve_dist, true, true)
		particle_mesh.global_position = ring_path.to_global(xform.origin)

	_update_beams_and_debris(delta)
	if _orbit_enabled:
		_update_orbit_camera()
	else:
		_move_camera_runtime(delta)
	_try_random_hard_scatter(delta)
func _try_random_hard_scatter(delta: float) -> void:
	if _collided:
		return
	_collision_attempts += 1
	if randf() < 0.0008 * delta * 60:
		if not _beams_fired:
			_beams_fired = true
			_proton_progress = 1
		_trigger_hard_collision("rare random scatter of the many protons")
func fire_proton_collision() -> void:
	if _beams_fired or _collided:
		return
	_beams_fired = true
	_proton_progress = 0.0
	if _proton_a:
		_proton_a.visible = true
	if _proton_b:
		_proton_b.visible = true
	print("fired counter-rotating protons! (press R to reset)")
func reset_collision_sim() -> void:
	_beams_fired = false
	_collided = false
	_proton_progress = 0
	if _proton_a:
		_proton_a.visible = false
	if _proton_b:
		_proton_b.visible = false
	if _debris_parent:
		for child in _debris_parent.get_children():
			child.queue_free()
	print("reset collision simulation")
func _setup_collision_nodes() -> void:
	_debris_parent = Node3D.new()
	_debris_parent.name = "CollisionDebris"
	add_child(_debris_parent)
	var p_mesh := SphereMesh.new()
	p_mesh.radius = 0.4
	p_mesh.height = 0.8
	var mat_a := StandardMaterial3D.new()
	mat_a.albedo_color = Color(0.2, 0.85, 1.0)
	mat_a.emission_enabled = true
	mat_a.emission = Color(0.2, 0.85, 1)
	mat_a.emission_energy_multiplier = 2
	var mat_b := StandardMaterial3D.new()
	mat_b.albedo_color = Color(1, 0.35, 0.75)
	mat_b.emission_enabled = true
	mat_b.emission = Color(1, 0.35, 0.75)
	mat_b.emission_energy_multiplier = 2
	
	_proton_a = MeshInstance3D.new()
	_proton_a.mesh = p_mesh
	_proton_a.material_override = mat_a
	_proton_a.visible = false
	add_child(_proton_a)
	_proton_b = MeshInstance3D.new()
	_proton_b.mesh = p_mesh
	_proton_b.material_override = mat_b
	_proton_b.visible = false
	add_child(_proton_b)
func place_barrel_coils() -> void:
	var radius := 1.7
	var coils := $ATLASDETECTOR/Barreltoroids.get_children()
	for i in range(coils.size()):
		var angle := deg_to_rad(i * 45) #that is 0 to 315 by diff of 45 evrytime
		var coil: Node3D = coils[i]
		coil.position = Vector3(
			cos(angle) * radius, 
			0,
			sin(angle) * radius
		)
		coil.rotation_degrees.y = i * 45
func _update_beams_and_debris(delta: float) -> void:
	if _beams_fired and not _collided and ring_path and ring_path.curve:
		_proton_progress = minf(_proton_progress + delta * 100, 1)
		var baked_len := ring_path.curve.get_baked_length()
		var offset_frac := (1 - _proton_progress) * 0.04
		var frac_a := fposmod(COLLISION_FRAC - offset_frac, 1)
		var frac_b := fposmod(COLLISION_FRAC + offset_frac, 1)
		
		if _proton_a:
			var xa := ring_path.curve.sample_baked_with_rotation(frac_a * baked_len, true, true)
			_proton_a.global_position = ring_path.to_global(xa.origin)
		if _proton_b:
			var xb := ring_path.curve.sample_baked_with_rotation(frac_b * baked_len, true, true)
			_proton_b.global_position = ring_path.to_global(xb.origin)
		if _proton_progress >= 1:
			_trigger_hard_collision("headon collisions demo ig (p is the key folks)")
	if _debris_parent:
		for child in _debris_parent.get_children():
			var vel: Vector3 = child.get_meta("vel", Vector3.ZERO)
			child.global_position += vel * delta
func _trigger_hard_collision(reason: String) -> void:
	if _collided:
		return
	_collided = true
	_total_hard_collisions += 1
	if _proton_a:
		_proton_a.visible = false
	if _proton_b:
		_proton_b.visible = false
	_spawn_collision_products()
	print("hard collision (%s), attempts=%s, total hard=%s" % [reason, _collision_attempts, _total_hard_collisions])
func _spawn_collision_products() -> void:
	if not _debris_parent:
		return
	for child in _debris_parent.get_children():
		child.queue_free()
	var species := [
		{"name": "quark", "color": Color(1, 0.25, 0.25), "speed": Vector2(2, 5)},
		{"name": "gluon", "color": Color(1, 0.85, 0.20), "speed": Vector2(1.5, 4)},
		{"name": "pion", "color": Color(0.3, 0.9, 0.4), "speed": Vector2(1.2, 3.5)},
		{"name": "photon", "color": Color(1, 1, 0.6), "speed": Vector2(3, 6)},#my fav particle in the multivers
		{"name": "muon", "color": Color(0.4, 0.7, 1), "speed": Vector2(4, 8)}, # how can i forget muons- well then the detector will be useless(like me)
	]
	var count := randi_range(24, 40)
	for i in range(count):
		var roll := randf()
		var pick: Dictionary
		if roll < 0.08:
			pick = species[4] #muon
		elif roll < 0.2:
			pick = species[3]# photon
		elif roll < 0.45:
			pick = species[2]# pion
		elif roll < 0.7:
			pick = species[1] #gluon
		else:
			pick = species[0] #quark
		var m := MeshInstance3D.new()
		if pick["name"] == "gluon":
			var cyl := CylinderMesh.new()
			cyl.top_radius = 0.06
			cyl.bottom_radius = 0.06
			cyl.height = 0.7 #tooo lazy to do this shi in editor
			m.mesh = cyl
		elif pick["name"] == "muon":
			var cyl2 := CylinderMesh.new()
			cyl2.top_radius = 0.05
			cyl2.bottom_radius = 0.05
			cyl2.height = 1.1
			m.mesh = cyl2
		else:
			var sph := SphereMesh.new()
			sph.radius = 0.1 if pick["name"] == "photon" else 0.14
			sph.height = sph.radius * 2
			m.mesh = sph
		var mat := StandardMaterial3D.new()
		var col: Color = pick["color"]
		mat.albedo_color = col #random note - i love godot now
		mat.emission_enabled = true
		mat.emission = col
		mat.emission_energy_multiplier = 3 if pick["name"] == "muon" else 2.2
		m.material_override = mat
		_debris_parent.add_child(m)
		m.global_position = _collision_world_pos
		var theta := float(i) * 2.399963
		var phi := acos(1 - 2 * ((float(i) + 0.5) / float(count)))
		var dir := Vector3(sin(phi) * cos(theta), cos(phi), sin(phi) * sin(theta)).normalized()
		var spd := randf_range(pick["speed"].x, pick["speed"].y)
		if pick["name"] == "muon":
			spd *= 1.4
		m.set_meta("vel", dir * spd)
		m.set_meta("is_muon", pick["name"] == "muon")
		m.set_meta("age", 0)
		
func _place_atlas_at_collision() -> void:
	if not ring_path or not ring_path.curve:
		return
	var baked_len := ring_path.curve.get_baked_length()
	var xform := ring_path.curve.sample_baked_with_rotation(COLLISION_FRAC * baked_len, true, true)
	_collision_world_pos = ring_path.to_global(xform.origin)
	
	if atlas_detector_node:
		atlas_detector_node.scale = Vector3.ONE * 8
		atlas_detector_node.global_position = _collision_world_pos
		#var tangent := (ring_path.to_global(xform.origin + xform.basis.z) - _collision_world_pos).normalized()
		#if tangent.length() > 0.001:
			# atlas_detector_node.look_at(_collision_world_pos + tangent, Vector3.UP)
func focus_atlas() -> void:
	if camera:
		camera.global_position = _collision_world_pos + Vector3(12, 8, 14)
		camera.look_at(_collision_world_pos, Vector3.UP)

func _move_camera_runtime(delta: float) -> void:
	if not camera:
		return
	var move_dir := Vector3.ZERO
	if Input.is_key_pressed(KEY_A) or Input.is_key_pressed(KEY_LEFT):
		move_dir.x -= 1.0
	if Input.is_key_pressed(KEY_D) or Input.is_key_pressed(KEY_RIGHT):
		move_dir.x += 1.0
	if Input.is_key_pressed(KEY_W) or Input.is_key_pressed(KEY_UP):
		move_dir.z -= 1.0
	if Input.is_key_pressed(KEY_S) or Input.is_key_pressed(KEY_DOWN):
		move_dir.z += 1.0
	if Input.is_key_pressed(KEY_Q):
		move_dir.y -= 1.0
	if Input.is_key_pressed(KEY_E):
		move_dir.y += 1.0

	if move_dir != Vector3.ZERO:
		var speed := cam_move_speed * (2.5 if Input.is_key_pressed(KEY_SHIFT) else 1.0)
		camera.global_position += move_dir.normalized() * speed * delta

func set_camera_xyz(x: float, y: float, z: float) -> void:
	if camera:
		camera.global_position = Vector3(x, y, z)

func focus_ring_center() -> void:
	if not camera:
		return
	var center := ring_path.global_position if ring_path else Vector3.ZERO
	camera.look_at(center, Vector3.UP)

func _clear_visuals() -> void:
	if not visuals_parent:
		return
	for child in visuals_parent.get_children():
		child.queue_free()

func _populate_segments() -> void:
	if not ring_path or not ring_path.curve or not visuals_parent or not segment_scene:
		push_warning("missing export in main.gd: ring_path=%s, visuals_parent=%s, segment_scene=%s" % [ring_path, visuals_parent, segment_scene])
		return
	var count := int(RING_LENGTH / SEGMENT_SPACING)
	var baked_len := ring_path.curve.get_baked_length()
	for i in range(count):
		var seg := segment_scene.instantiate() as Node3D
		visuals_parent.add_child(seg)
		seg.scale = Vector3.ONE * 10
		var frac := fposmod((float(i) * SEGMENT_SPACING) / RING_LENGTH, 1.0)
		var curve_dist := frac * baked_len
		var xform := ring_path.curve.sample_baked_with_rotation(curve_dist, true, true)
		seg.global_position = ring_path.to_global(xform.origin)
		var tangent := (ring_path.to_global(xform.origin + xform.basis.z) - seg.global_position).normalized()
		if tangent.length() > 0.001:
			seg.look_at(seg.global_position + tangent, Vector3.UP)

	if camera and visuals_parent.get_child_count() > 0:
		var first_seg := visuals_parent.get_child(0) as Node3D
		if first_seg:
			camera.look_at(first_seg.global_position, Vector3.UP)

	print("spawned %d segments evenly around ring (%d meshes per segment)" % [count, _count_meshes(segment_scene.instantiate())])

func _count_meshes(node: Node) -> int:
	var c := 0
	if node is MeshInstance3D and (node as MeshInstance3D).mesh != null:
		c += 1
	for child in node.get_children():
		c += _count_meshes(child)
	if node.get_parent() == null:
		node.queue_free()
	return c

func _calc_beta(e_gev: float) -> float:
	var m_gev := 0.938272
	var gamma := maxf(e_gev / m_gev, 1.0)
	return sqrt(maxf(1.0 - 1.0 / (gamma * gamma), 0.0))
