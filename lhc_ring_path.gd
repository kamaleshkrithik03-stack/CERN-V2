@tool
extends Path3D
const LENGTH := 2662 #ik i promised 1-on-1 but my GPU is cooked
@export var rebuild_ring := false : set = _set_rebuild_ring 

func _set_rebuild_ring(value: bool) -> void:
	if not value:
		return
	rebuild_ring = false
	build_lhc_ring()

func build_lhc_ring() -> void:
	var c := Curve3D.new()
	c.bake_interval = 0.5
	var octants := 8
	var arc_steps := 5
	var radius := 1.0

	for o in range(octants):
		var a0 := (TAU * float(o)) / float(octants)
		var a1 := (TAU * float(o + 1)) / float(octants)
		var arc_end := lerpf(a0, a1, 0.78) 

		for s in range(arc_steps):
			var t := float(s) / float(arc_steps)
			var ang := lerpf(a0, arc_end, t)
			var pt := Vector3(cos(ang) * radius, 0.0, sin(ang) * radius)
			var tangent := Vector3(-sin(ang), 0.0, cos(ang)) * 0.14
			c.add_point(pt, -tangent, tangent)

		var end_pt := Vector3(cos(a1) * radius, 0.0, sin(a1) * radius)
		var end_dir := Vector3(-sin(a1), 0.0, cos(a1)) * 0.08
		c.add_point(end_pt, -end_dir, end_dir)

	c.closed = true
	curve = c
	var baked_len := curve.get_baked_length()
	if baked_len > 0.0:
		var s := LENGTH / baked_len
		scale = Vector3(s, 1.0, s)
	print("ring is ready:", curve.get_baked_length() * scale.x, "m")
