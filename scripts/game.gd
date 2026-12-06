extends Node3D

var player: CharacterBody3D
var camera: Camera3D
var drone: Node3D
var hud: Label
var message: Label
var mobile_move := Vector2.ZERO
var mobile_sprint := false
var interact_requested := false
var battery_count := 0
var terminal_fixed := false
var game_over := false
var elapsed := 0.0
var yaw := 0.0
var pitch := 0.0

const WALK_SPEED := 4.0
const SPRINT_SPEED := 6.4

func _ready() -> void:
	_build_world()
	_build_player()
	_build_drone()
	_build_ui()
	_update_hud()
	message.text = "找到两块电池，修复控制台，然后前往出口。"

func _build_world() -> void:
	var floor_mat := _material(Color(0.07, 0.12, 0.17), Color.BLACK)
	var wall_mat := _material(Color(0.12, 0.19, 0.25), Color.BLACK)
	var glow_mat := _material(Color(0.12, 0.55, 0.75), Color(0.02, 0.35, 0.65))
	var hazard_mat := _material(Color(0.65, 0.12, 0.08), Color(0.6, 0.04, 0.01))

	_box("地板", Vector3(12, 0.3, 38), Vector3.ZERO, floor_mat)
	_box("左舱壁", Vector3(0.4, 4, 38), Vector3(-6, 1.8, 0), wall_mat)
	_box("右舱壁", Vector3(0.4, 4, 38), Vector3(6, 1.8, 0), wall_mat)
	_box("前舱壁", Vector3(12, 4, 0.4), Vector3(0, 1.8, -19), wall_mat)
	_box("后舱壁", Vector3(12, 4, 0.4), Vector3(0, 1.8, 19), wall_mat)

	for z in range(-16, 17, 4):
		_box("舱灯", Vector3(2.2, 0.12, 0.35), Vector3(0, 3.7, z), glow_mat)

	_box("控制台", Vector3(1.6, 1.2, 0.8), Vector3(0, 0.6, -11), glow_mat)
	_box("出口舱门", Vector3(2.4, 2.8, 0.25), Vector3(0, 1.4, -17), hazard_mat)

	_add_battery(Vector3(-2.2, 0.45, 5))
	_add_battery(Vector3(2.1, 0.45, -4))

	var light := DirectionalLight3D.new()
	light.rotation_degrees = Vector3(-55, -25, 0)
	light.light_energy = 0.45
	add_child(light)

func _build_player() -> void:
	player = CharacterBody3D.new()
	player.name = "玩家"
	player.position = Vector3(0, 0, 14)
	add_child(player)

	var body := CollisionShape3D.new()
	var capsule := CapsuleShape3D.new()
	capsule.radius = 0.35
	capsule.height = 1.7
	body.shape = capsule
	body.position.y = 0.85
	player.add_child(body)

	camera = Camera3D.new()
	camera.position.y = 1.55
	camera.current = true
	player.add_child(camera)

func _build_drone() -> void:
	drone = Node3D.new()
	drone.name = "安保无人机"
	drone.position = Vector3(0, 1.2, -15)
	add_child(drone)

	var shell := MeshInstance3D.new()
	var mesh := SphereMesh.new()
	mesh.radius = 0.55
	mesh.height = 1.1
	shell.mesh = mesh
	shell.material_override = _material(Color(0.2, 0.24, 0.28), Color(0.8, 0.02, 0.01))
	drone.add_child(shell)

	var lamp := OmniLight3D.new()
	lamp.light_color = Color(1.0, 0.06, 0.02)
	lamp.light_energy = 1.5
	lamp.omni_range = 5
	drone.add_child(lamp)

func _build_ui() -> void:
	var layer := CanvasLayer.new()
	add_child(layer)

	hud = Label.new()
	hud.position = Vector2(24, 20)
	hud.size = Vector2(620, 90)
	hud.add_theme_font_size_override("font_size", 24)
	layer.add_child(hud)

	message = Label.new()
	message.position = Vector2(24, 112)
	message.size = Vector2(700, 50)
	message.add_theme_font_size_override("font_size", 20)
	message.add_theme_color_override("font_color", Color(0.5, 0.9, 1.0))
	layer.add_child(message)

	_add_touch_button(layer, "↑", Vector2(100, -205), 66, func(): mobile_move.y = -1.0, func(): mobile_move.y = 0.0)
	_add_touch_button(layer, "←", Vector2(28, -135), 66, func(): mobile_move.x = -1.0, func(): mobile_move.x = 0.0)
	_add_touch_button(layer, "↓", Vector2(100, -135), 66, func(): mobile_move.y = 1.0, func(): mobile_move.y = 0.0)
	_add_touch_button(layer, "→", Vector2(172, -135), 66, func(): mobile_move.x = 1.0, func(): mobile_move.x = 0.0)
	_add_touch_button(layer, "冲刺", Vector2(-205, -135), 96, func(): mobile_sprint = true, func(): mobile_sprint = false)
	_add_touch_button(layer, "交互", Vector2(-105, -135), 96, func(): interact_requested = true, func(): pass)

func _add_touch_button(layer: CanvasLayer, text_value: String, position: Vector2, width: float, pressed_action: Callable, released_action: Callable) -> void:
	var button := Button.new()
	button.text = text_value
	button.size = Vector2(width, 60)
	button.focus_mode = Control.FOCUS_NONE
	button.set_anchors_preset(Control.PRESET_BOTTOM_RIGHT)
	button.position = position
	button.add_theme_font_size_override("font_size", 20)
	button.button_down.connect(pressed_action)
	button.button_up.connect(released_action)
	layer.add_child(button)

func _process(delta: float) -> void:
	if game_over:
		return
	elapsed += delta
	_move_player(delta)
	_move_drone(delta)
	_check_interaction()

	if player.global_position.distance_to(drone.global_position) < 1.1:
		game_over = true
		message.text = "被安保无人机捕获。"
		_show_restart_button()
	_update_hud()

func _move_player(delta: float) -> void:
	var direction := Vector3.ZERO
	var move := mobile_move
	if Input.is_action_pressed("move_forward"): move.y -= 1.0
	if Input.is_action_pressed("move_back"): move.y += 1.0
	if Input.is_action_pressed("move_left"): move.x -= 1.0
	if Input.is_action_pressed("move_right"): move.x += 1.0

	direction = -player.global_transform.basis.z * move.y + player.global_transform.basis.x * move.x
	if direction.length() > 0.01:
		direction = direction.normalized()
		var sprinting := Input.is_action_pressed("sprint") or mobile_sprint
		var speed := SPRINT_SPEED if sprinting else WALK_SPEED
		player.global_position += direction * speed * delta

	player.global_position.x = clampf(player.global_position.x, -5.2, 5.2)
	player.global_position.z = clampf(player.global_position.z, -18.0, 18.0)

func _move_drone(delta: float) -> void:
	var direction := player.global_position - drone.global_position
	direction.y = 0
	if direction.length() > 0.1:
		drone.global_position += direction.normalized() * (1.1 + elapsed * 0.025) * delta

func _check_interaction() -> void:
	if Input.is_action_just_pressed("interact"):
		interact_requested = true
	if not interact_requested:
		return
	interact_requested = false

	for child in get_children():
		if child.name == "Battery" and is_instance_valid(child):
			if player.global_position.distance_to(child.global_position) < 2.0:
				child.queue_free()
				battery_count += 1
				message.text = "电池已收集：%d / 2" % battery_count
				return

	if player.global_position.distance_to(Vector3(0, 0, -11)) < 2.5:
		if battery_count >= 2:
			terminal_fixed = true
			message.text = "控制台已修复！前往出口。"
		else:
			message.text = "控制台缺少电池：%d / 2" % battery_count
		return

	if player.global_position.distance_to(Vector3(0, 0, -17)) < 2.5:
		if terminal_fixed:
			game_over = true
			message.text = "成功撤离！你逃出了零号甲板。"
			_show_restart_button()
		else:
			message.text = "出口锁定。先修复控制台。"

func _add_battery(pos: Vector3) -> void:
	var item := MeshInstance3D.new()
	item.name = "Battery"
	var mesh := SphereMesh.new()
	mesh.radius = 0.28
	mesh.height = 0.56
	item.mesh = mesh
	item.material_override = _material(Color(0.2, 0.9, 1.0), Color(0.0, 0.7, 1.0))
	item.position = pos
	add_child(item)

	var lamp := OmniLight3D.new()
	lamp.light_color = Color(0.0, 0.65, 1.0)
	lamp.light_energy = 0.8
	lamp.omni_range = 3
	item.add_child(lamp)

func _update_hud() -> void:
	if is_instance_valid(hud):
		hud.text = "零号甲板     电池：%d / 2     无人机：追踪中" % battery_count

func _show_restart_button() -> void:
	var button := Button.new()
	button.text = "重新开始"
	button.size = Vector2(180, 60)
	button.position = Vector2(24, 180)
	button.pressed.connect(func(): get_tree().reload_current_scene())
	get_child(0).add_child(button)

func _input(event: InputEvent) -> void:
	if event is InputEventMouseMotion:
		yaw -= event.relative.x * 0.003
		pitch = clampf(pitch - event.relative.y * 0.003, -1.0, 1.0)
		player.rotation.y = yaw
		camera.rotation.x = pitch
	elif event is InputEventScreenDrag:
		yaw -= event.relative.x * 0.003
		pitch = clampf(pitch - event.relative.y * 0.003, -1.0, 1.0)
		player.rotation.y = yaw
		camera.rotation.x = pitch

func _box(box_name: String, size: Vector3, pos: Vector3, mat: Material) -> MeshInstance3D:
	var item := MeshInstance3D.new()
	item.name = box_name
	var mesh := BoxMesh.new()
	mesh.size = size
	item.mesh = mesh
	item.position = pos
	item.material_override = mat
	add_child(item)
	return item

func _material(albedo: Color, emission: Color) -> StandardMaterial3D:
	var material := StandardMaterial3D.new()
	material.albedo_color = albedo
	if emission != Color.BLACK:
		material.emission_enabled = true
		material.emission = emission
	return material
