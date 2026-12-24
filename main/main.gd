extends Node2D
## Blockcraft — Godot slice.
## One-script sandbox: procedural tile world, AABB tile physics, mine/build,
## day/night, slimes, touch buttons. Mirrors the HTML prototype's approach:
## the world is a byte grid, drawn directly (visible tiles only).

const TILE := 32
const COLS := 160
const ROWS := 64
const SEA_Y := 42
const GRAVITY := 950.0
const MOVE_SPEED := 230.0
const JUMP_SPEED := 455.0
const REACH := 5.5 * TILE

enum Block { EMPTY, GRASS, DIRT, STONE, SAND, WOOD, LEAVES, BEDROCK, WATER }

const SOLID := [Block.GRASS, Block.DIRT, Block.STONE, Block.SAND, Block.WOOD, Block.LEAVES, Block.BEDROCK]
const BUILDABLE := [Block.WOOD, Block.STONE, Block.DIRT, Block.GRASS, Block.SAND, Block.LEAVES]
const BLOCK_NAMES := {
	Block.GRASS: "Grass", Block.DIRT: "Dirt", Block.STONE: "Stone",
	Block.SAND: "Sand", Block.WOOD: "Wood", Block.LEAVES: "Leaves",
	Block.BEDROCK: "Bedrock", Block.WATER: "Water",
}

var tile_textures := {
	Block.GRASS: preload("res://assets/tiles/grass.png"),
	Block.DIRT: preload("res://assets/tiles/dirt.png"),
	Block.STONE: preload("res://assets/tiles/stone.png"),
	Block.SAND: preload("res://assets/tiles/sand.png"),
	Block.WOOD: preload("res://assets/tiles/wood.png"),
	Block.LEAVES: preload("res://assets/tiles/leaves.png"),
	Block.BEDROCK: preload("res://assets/tiles/bedrock.png"),
}
var water_textures := [
	preload("res://assets/tiles/water_0.png"),
	preload("res://assets/tiles/water_1.png"),
]
var tex_player_idle := preload("res://assets/sprites/player_idle.png")
var tex_player_walk := [
	preload("res://assets/sprites/player_walk0.png"),
	preload("res://assets/sprites/player_walk1.png"),
]
var tex_player_jump := preload("res://assets/sprites/player_jump.png")
var tex_slime := [
	preload("res://assets/sprites/slime0.png"),
	preload("res://assets/sprites/slime1.png"),
]
var tex_sun := preload("res://assets/sprites/sun.png")
var tex_moon := preload("res://assets/sprites/moon.png")
var tex_cloud := [
	preload("res://assets/sprites/cloud_0.png"),
	preload("res://assets/sprites/cloud_1.png"),
]
var tex_star := preload("res://assets/sprites/star.png")

var world := PackedByteArray()
var rng := RandomNumberGenerator.new()

var player_pos := Vector2.ZERO
var player_size := Vector2(24, 44)
var player_vel := Vector2.ZERO
var on_ground := false
var facing := 1
var walk_time := 0.0
var health := 100.0
var iframes := 0.0

var resources := {}
var build_mode := false
var selected_index := 0

var slimes: Array = []
var slime_spawn_timer := 0.0
var day_time := 0.30
var day_count := 1
var elapsed := 0.0

var touch_left := false
var touch_right := false
var jump_queued := false
var jump_held_prev := false
var jump_buffer := 0.0
var coyote_time := 0.0

var camera: Camera2D
var player_sprite: Sprite2D
var darkness: ColorRect
var hud_label: Label
var clock_label: Label
var mode_button: Button
var select_button: Button
var sfx := {}

var autotest := false
var screenshot_path := ""


func _ready() -> void:
	rng.seed = 20261223
	for b in BUILDABLE:
		resources[b] = 0
	resources[Block.WOOD] = 5

	_generate_world()
	_respawn_player()

	camera = Camera2D.new()
	camera.position_smoothing_enabled = true
	camera.position_smoothing_speed = 8.0
	add_child(camera)
	camera.make_current()

	player_sprite = Sprite2D.new()
	player_sprite.texture = tex_player_idle
	player_sprite.scale = Vector2(2, 2)
	player_sprite.z_index = 10
	add_child(player_sprite)

	for sound_name in ["jump", "mine", "build", "hurt"]:
		var player := AudioStreamPlayer.new()
		player.stream = load("res://assets/beeps/%s.wav" % sound_name)
		add_child(player)
		sfx[sound_name] = player

	_build_hud()
	_update_camera(true)
	_update_hud()

	for arg in OS.get_cmdline_user_args():
		if arg == "--autotest":
			autotest = true
		elif arg.begins_with("--screenshot="):
			screenshot_path = arg.trim_prefix("--screenshot=")
	if autotest:
		call_deferred("_run_autotest")


# ---------------------------------------------------------------- world gen

func _surface_y(x: int) -> int:
	var h := 36.0 + sin(x * 0.11) * 3.0 + sin(x * 0.031 + 1.7) * 4.0 + sin(x * 0.53) * 1.0
	return clampi(int(round(h)), 26, 46)


func _generate_world() -> void:
	world.resize(COLS * ROWS)
	for x in COLS:
		var surf := _surface_y(x)
		for y in ROWS:
			var b := Block.EMPTY
			if y >= ROWS - 2:
				b = Block.BEDROCK
			elif y > surf + 4:
				b = Block.STONE if rng.randf() > 0.12 else Block.DIRT
			elif y > surf:
				b = Block.DIRT
			elif y == surf:
				b = Block.SAND if surf >= SEA_Y - 1 else Block.GRASS
			elif y >= SEA_Y and surf > SEA_Y:
				b = Block.WATER
			_set_tile(x, y, b)

	# Trees on grass, away from spawn.
	var x := 4
	while x < COLS - 4:
		var surf := _surface_y(x)
		if _get_tile(x, surf) == Block.GRASS and absi(x - COLS / 2) > 5 and rng.randf() < 0.55:
			var trunk := 3 + rng.randi_range(0, 2)
			for i in range(1, trunk + 1):
				_set_tile(x, surf - i, Block.WOOD)
			for dy in range(-2, 1):
				for dx in range(-2, 3):
					if dx == 0 and dy == 0:
						continue
					if absi(dx) == 2 and dy == -2 and rng.randf() < 0.6:
						continue
					var lx := x + dx
					var ly := surf - trunk + dy
					if _get_tile(lx, ly) == Block.EMPTY:
						_set_tile(lx, ly, Block.LEAVES)
			x += rng.randi_range(6, 11)
		else:
			x += rng.randi_range(2, 5)


func _respawn_player() -> void:
	var sx := COLS / 2
	var surf := _surface_y(sx)
	player_pos = Vector2(sx * TILE + 4, (surf - 2) * TILE)
	player_vel = Vector2.ZERO
	health = 100.0
	iframes = 0.0


func _get_tile(x: int, y: int) -> int:
	if x < 0 or x >= COLS or y < 0 or y >= ROWS:
		return Block.BEDROCK
	return world[y * COLS + x]


func _set_tile(x: int, y: int, b: int) -> void:
	if x < 0 or x >= COLS or y < 0 or y >= ROWS:
		return
	world[y * COLS + x] = b


func _is_solid(x: int, y: int) -> bool:
	return _get_tile(x, y) in SOLID


# ------------------------------------------------------------------- physics

func _rect_hits_solid(pos: Vector2, size: Vector2) -> bool:
	var x0 := int(floor(pos.x / TILE))
	var x1 := int(floor((pos.x + size.x - 0.01) / TILE))
	var y0 := int(floor(pos.y / TILE))
	var y1 := int(floor((pos.y + size.y - 0.01) / TILE))
	for ty in range(y0, y1 + 1):
		for tx in range(x0, x1 + 1):
			if _is_solid(tx, ty):
				return true
	return false


## Move an AABB through the tile grid, one axis at a time.
## Returns {pos, vel, on_ground}.
func _move_body(pos: Vector2, size: Vector2, vel: Vector2, dt: float) -> Dictionary:
	var grounded := false

	var start_y := pos.y
	pos.x += vel.x * dt
	if vel.x != 0.0 and _rect_hits_solid(pos, size):
		# Step-up assist: climb a single-tile step instead of stopping dead.
		var stepped := Vector2(pos.x, start_y - TILE)
		if vel.y >= 0.0 and not _rect_hits_solid(stepped, size):
			pos = stepped
		elif vel.x > 0.0:
			var tx := int(floor((pos.x + size.x) / TILE))
			pos.x = tx * TILE - size.x - 0.01
			vel.x = 0.0
		else:
			var tx := int(floor(pos.x / TILE))
			pos.x = (tx + 1) * TILE + 0.01
			vel.x = 0.0

	pos.y += vel.y * dt
	if vel.y > 0.0 and _rect_hits_solid(pos, size):
		var ty := int(floor((pos.y + size.y) / TILE))
		pos.y = ty * TILE - size.y - 0.01
		vel.y = 0.0
		grounded = true
	elif vel.y < 0.0 and _rect_hits_solid(pos, size):
		var ty := int(floor(pos.y / TILE))
		pos.y = (ty + 1) * TILE + 0.01
		vel.y = 0.0

	pos.x = clampf(pos.x, 0.0, COLS * TILE - size.x)
	pos.y = minf(pos.y, ROWS * TILE - size.y)
	return {"pos": pos, "vel": vel, "on_ground": grounded}


# -------------------------------------------------------------------- update

func _process(dt: float) -> void:
	elapsed += dt
	_update_day(dt)
	_update_player(dt)
	_update_slimes(dt)
	_update_camera(false)
	_update_hud()
	queue_redraw()


func _update_day(dt: float) -> void:
	if autotest:
		return
	day_time += dt / 180.0
	if day_time >= 1.0:
		day_time -= 1.0
		day_count += 1


func _daylight() -> float:
	return clampf(sin(day_time * TAU) * 1.5 + 0.3, 0.0, 1.0)


func _update_player(dt: float) -> void:
	var dir := 0
	if Input.is_physical_key_pressed(KEY_A) or Input.is_physical_key_pressed(KEY_LEFT) or touch_left:
		dir -= 1
	if Input.is_physical_key_pressed(KEY_D) or Input.is_physical_key_pressed(KEY_RIGHT) or touch_right:
		dir += 1
	if dir != 0:
		facing = dir
		walk_time += dt
	player_vel.x = dir * MOVE_SPEED

	var jump_held := Input.is_physical_key_pressed(KEY_SPACE) \
		or Input.is_physical_key_pressed(KEY_W) \
		or Input.is_physical_key_pressed(KEY_UP)
	if (jump_held and not jump_held_prev) or jump_queued:
		jump_buffer = 0.15
	jump_held_prev = jump_held
	jump_queued = false
	jump_buffer = maxf(0.0, jump_buffer - dt)
	coyote_time = 0.10 if on_ground else maxf(0.0, coyote_time - dt)
	if jump_buffer > 0.0 and (on_ground or coyote_time > 0.0):
		player_vel.y = -JUMP_SPEED
		on_ground = false
		jump_buffer = 0.0
		coyote_time = 0.0
		sfx["jump"].play()

	player_vel.y = minf(player_vel.y + GRAVITY * dt, 900.0)
	var result := _move_body(player_pos, player_size, player_vel, dt)
	player_pos = result.pos
	player_vel = result.vel
	on_ground = result.on_ground

	iframes = maxf(0.0, iframes - dt)
	if health < 100.0 and iframes <= 0.0:
		health = minf(100.0, health + 4.0 * dt)

	player_sprite.position = player_pos + player_size * 0.5 + Vector2(0, -2)
	player_sprite.flip_h = facing < 0
	if not on_ground:
		player_sprite.texture = tex_player_jump
	elif dir != 0:
		player_sprite.texture = tex_player_walk[int(walk_time * 8.0) % 2]
	else:
		player_sprite.texture = tex_player_idle
	player_sprite.modulate = Color(1, 0.45, 0.45) if iframes > 0.0 else Color.WHITE


func _update_slimes(dt: float) -> void:
	if _daylight() < 0.25 and not autotest:
		slime_spawn_timer -= dt
		if slime_spawn_timer <= 0.0 and slimes.size() < 4:
			slime_spawn_timer = rng.randf_range(2.0, 5.0)
			_spawn_slime()

	var player_rect := Rect2(player_pos, player_size)
	for i in range(slimes.size() - 1, -1, -1):
		var s: Dictionary = slimes[i]
		s.t -= dt
		if s.on_ground and s.t <= 0.0:
			var dx: float = (player_pos.x + player_size.x * 0.5) - (s.pos.x + 14.0)
			s.vel = Vector2(signf(dx) * 75.0, -300.0)
			s.t = rng.randf_range(0.7, 1.4)
			s.on_ground = false
		s.vel.y = minf(s.vel.y + GRAVITY * dt, 900.0)
		var result := _move_body(s.pos, Vector2(28, 24), s.vel, dt)
		s.pos = result.pos
		s.vel = result.vel
		s.on_ground = result.on_ground
		slimes[i] = s

		if Rect2(s.pos, Vector2(28, 24)).intersects(player_rect) and iframes <= 0.0:
			health -= 14.0
			iframes = 1.1
			player_vel = Vector2(signf(player_pos.x - s.pos.x) * 220.0, -260.0)
			sfx["hurt"].play()
			if health <= 0.0:
				slimes.clear()
				_respawn_player()
				_update_camera(true)
				return


func _spawn_slime() -> void:
	var side := -1 if rng.randf() < 0.5 else 1
	var tx := clampi(int(player_pos.x / TILE) + side * rng.randi_range(14, 20), 2, COLS - 3)
	var surf := _surface_y(tx)
	slimes.append({
		"pos": Vector2(tx * TILE + 2, (surf - 1) * TILE),
		"vel": Vector2.ZERO,
		"t": rng.randf_range(0.2, 0.8),
		"on_ground": false,
	})


func _update_camera(snap: bool) -> void:
	var view := get_viewport_rect().size
	var target := player_pos + player_size * 0.5
	target.x = clampf(target.x, view.x * 0.5, COLS * TILE - view.x * 0.5)
	target.y = clampf(target.y, view.y * 0.5, ROWS * TILE - view.y * 0.5)
	if snap:
		camera.position = target
		camera.reset_smoothing()
	else:
		camera.position = target


# --------------------------------------------------------------------- input

func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo:
		if event.physical_keycode == KEY_Q or event.physical_keycode == KEY_TAB:
			_cycle_selected()
		elif event.physical_keycode == KEY_B:
			_toggle_build_mode()
		return

	# Touch is emulated as mouse (see project settings), so one path covers both.
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT and event.pressed:
		_tap_world(get_global_mouse_position())


func _tap_world(world_pos: Vector2) -> void:
	var tx := int(floor(world_pos.x / TILE))
	var ty := int(floor(world_pos.y / TILE))
	var tile_center := Vector2(tx * TILE + TILE * 0.5, ty * TILE + TILE * 0.5)
	if tile_center.distance_to(player_pos + player_size * 0.5) > REACH:
		return
	if build_mode:
		_build_tile(tx, ty)
	else:
		_mine_tile(tx, ty)


func _mine_tile(tx: int, ty: int) -> bool:
	var b := _get_tile(tx, ty)
	if b == Block.EMPTY or b == Block.WATER or b == Block.BEDROCK:
		return false
	_set_tile(tx, ty, Block.EMPTY)
	var gain: int = Block.DIRT if b == Block.GRASS else b
	if resources.has(gain):
		resources[gain] += 1
	sfx["mine"].play()
	queue_redraw()
	return true


func _build_tile(tx: int, ty: int) -> bool:
	var b: int = BUILDABLE[selected_index]
	var cost: int = Block.DIRT if b == Block.GRASS else b
	if resources.get(cost, 0) <= 0:
		return false
	var here := _get_tile(tx, ty)
	if here != Block.EMPTY and here != Block.WATER:
		return false
	var has_neighbor := _is_solid(tx + 1, ty) or _is_solid(tx - 1, ty) \
		or _is_solid(tx, ty + 1) or _is_solid(tx, ty - 1)
	if not has_neighbor:
		return false
	var tile_rect := Rect2(tx * TILE, ty * TILE, TILE, TILE)
	if tile_rect.intersects(Rect2(player_pos, player_size)):
		return false
	_set_tile(tx, ty, b)
	resources[cost] -= 1
	sfx["build"].play()
	queue_redraw()
	return true


func _toggle_build_mode() -> void:
	build_mode = not build_mode
	_update_hud()


func _cycle_selected() -> void:
	selected_index = (selected_index + 1) % BUILDABLE.size()
	_update_hud()


# ----------------------------------------------------------------------- HUD

func _make_label(parent: Node, pos: Vector2, size: int) -> Label:
	var label := Label.new()
	label.position = pos
	label.add_theme_font_size_override("font_size", size)
	label.add_theme_color_override("font_color", Color.WHITE)
	label.add_theme_color_override("font_shadow_color", Color(0, 0, 0, 0.8))
	label.add_theme_constant_override("shadow_offset_x", 2)
	label.add_theme_constant_override("shadow_offset_y", 2)
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	parent.add_child(label)
	return label


func _make_button(parent: Node, text: String, anchors: Vector4, offsets: Vector4) -> Button:
	var btn := Button.new()
	btn.text = text
	btn.focus_mode = Control.FOCUS_NONE
	btn.anchor_left = anchors.x
	btn.anchor_top = anchors.y
	btn.anchor_right = anchors.z
	btn.anchor_bottom = anchors.w
	btn.offset_left = offsets.x
	btn.offset_top = offsets.y
	btn.offset_right = offsets.z
	btn.offset_bottom = offsets.w
	btn.add_theme_font_size_override("font_size", 22)
	btn.modulate = Color(1, 1, 1, 0.85)
	parent.add_child(btn)
	return btn


func _build_hud() -> void:
	var layer := CanvasLayer.new()
	add_child(layer)

	darkness = ColorRect.new()
	darkness.set_anchors_preset(Control.PRESET_FULL_RECT)
	darkness.color = Color(0.02, 0.03, 0.12, 0.0)
	darkness.mouse_filter = Control.MOUSE_FILTER_IGNORE
	layer.add_child(darkness)

	hud_label = _make_label(layer, Vector2(14, 10), 20)
	clock_label = _make_label(layer, Vector2(14, 38), 18)

	mode_button = _make_button(layer, "Mine", Vector4(1, 0, 1, 0), Vector4(-150, 12, -14, 64))
	mode_button.pressed.connect(_toggle_build_mode)
	select_button = _make_button(layer, "Wood", Vector4(1, 0, 1, 0), Vector4(-150, 72, -14, 124))
	select_button.pressed.connect(_cycle_selected)

	var left_btn := _make_button(layer, "<", Vector4(0, 1, 0, 1), Vector4(16, -92, 92, -16))
	left_btn.button_down.connect(_set_touch.bind("left", true))
	left_btn.button_up.connect(_set_touch.bind("left", false))
	var right_btn := _make_button(layer, ">", Vector4(0, 1, 0, 1), Vector4(104, -92, 180, -16))
	right_btn.button_down.connect(_set_touch.bind("right", true))
	right_btn.button_up.connect(_set_touch.bind("right", false))
	var jump_btn := _make_button(layer, "Jump", Vector4(1, 1, 1, 1), Vector4(-116, -92, -16, -16))
	jump_btn.button_down.connect(_queue_jump)


func _set_touch(which: String, pressed: bool) -> void:
	if which == "left":
		touch_left = pressed
	elif which == "right":
		touch_right = pressed


func _queue_jump() -> void:
	jump_queued = true


func _update_hud() -> void:
	if hud_label == null:
		return
	var selected: int = BUILDABLE[selected_index]
	var cost: int = Block.DIRT if selected == Block.GRASS else selected
	hud_label.text = "HP %d   Wood %d  Stone %d  Dirt %d  Sand %d  Leaves %d" % [
		int(ceil(health)), resources[Block.WOOD], resources[Block.STONE],
		resources[Block.DIRT], resources[Block.SAND], resources[Block.LEAVES],
	]
	var night := _daylight() < 0.25
	clock_label.text = "%s %d" % ["Night" if night else "Day", day_count]
	mode_button.text = "Build" if build_mode else "Mine"
	select_button.text = "%s (%d)" % [BLOCK_NAMES[selected], resources.get(cost, 0)]
	darkness.color.a = (1.0 - _daylight()) * 0.45


# ------------------------------------------------------------------- drawing

func _draw() -> void:
	var view := get_viewport_rect().size
	var center := camera.position if camera else player_pos
	var top_left := center - view * 0.5
	var daylight := _daylight()

	var sky := Color(0.04, 0.06, 0.18).lerp(Color(0.38, 0.68, 0.96), daylight)
	draw_rect(Rect2(top_left - Vector2(80, 80), view + Vector2(160, 160)), sky)

	if daylight < 0.6:
		var star_alpha := (0.6 - daylight) / 0.6
		for i in 90:
			var sx := top_left.x + fposmod(i * 173.3 - center.x * 0.15, view.x)
			var sy := top_left.y + fposmod(i * 97.7, view.y * 0.65)
			draw_texture_rect(tex_star, Rect2(sx, sy, 8, 8), false, Color(1, 1, 1, star_alpha))

	# Sun and moon ride opposite arcs.
	var sun_t := day_time
	var sun_pos := Vector2(
		top_left.x + sun_t * view.x,
		top_left.y + view.y * 0.72 - sin(sun_t * TAU) * view.y * 0.55)
	draw_texture_rect(tex_sun, Rect2(sun_pos - Vector2(36, 36), Vector2(72, 72)), false)
	var moon_t := fposmod(day_time + 0.5, 1.0)
	var moon_pos := Vector2(
		top_left.x + moon_t * view.x,
		top_left.y + view.y * 0.72 - sin(moon_t * TAU) * view.y * 0.55)
	draw_texture_rect(tex_moon, Rect2(moon_pos - Vector2(30, 30), Vector2(60, 60)), false)

	for i in 7:
		var cx := top_left.x + fposmod(i * 311.0 + elapsed * 6.0 - center.x * 0.35, view.x + 220.0) - 110.0
		var cy := top_left.y + 30.0 + fposmod(i * 83.0, view.y * 0.3)
		draw_texture_rect(tex_cloud[i % 2], Rect2(cx, cy, 128, 64), false,
			Color(1, 1, 1, 0.35 + daylight * 0.5))

	var x0 := maxi(0, int(floor(top_left.x / TILE)) - 1)
	var x1 := mini(COLS - 1, int(floor((top_left.x + view.x) / TILE)) + 1)
	var y0 := maxi(0, int(floor(top_left.y / TILE)) - 1)
	var y1 := mini(ROWS - 1, int(floor((top_left.y + view.y) / TILE)) + 1)
	var water_frame := int(elapsed * 2.0) % 2
	for ty in range(y0, y1 + 1):
		for tx in range(x0, x1 + 1):
			var b := _get_tile(tx, ty)
			if b == Block.EMPTY:
				continue
			var rect := Rect2(tx * TILE, ty * TILE, TILE, TILE)
			if b == Block.WATER:
				draw_texture_rect(water_textures[water_frame], rect, false, Color(1, 1, 1, 0.85))
			else:
				draw_texture_rect(tile_textures[b], rect, false)

	for s in slimes:
		var frame := int(elapsed * 5.0 + s.pos.x * 0.01) % 2
		draw_texture_rect(tex_slime[frame], Rect2(s.pos - Vector2(2, 4), Vector2(32, 28)), false)

	# Highlight the tile under the pointer when it is in reach.
	var mouse := get_global_mouse_position()
	var mtx := int(floor(mouse.x / TILE))
	var mty := int(floor(mouse.y / TILE))
	var tile_center := Vector2(mtx * TILE + TILE * 0.5, mty * TILE + TILE * 0.5)
	if tile_center.distance_to(player_pos + player_size * 0.5) <= REACH:
		draw_rect(Rect2(mtx * TILE, mty * TILE, TILE, TILE), Color(1, 1, 1, 0.8), false, 2.0)


# ------------------------------------------------------------------ autotest

func _run_autotest() -> void:
	await get_tree().create_timer(0.4).timeout
	var start_x := player_pos.x
	var ground_y := player_pos.y

	touch_right = true
	await get_tree().create_timer(0.7).timeout
	touch_right = false
	var moved := player_pos.x > start_x + 30.0

	# Jump from the clear spawn area (walking right can end under a tree).
	_respawn_player()
	_update_camera(true)
	await get_tree().create_timer(0.5).timeout
	ground_y = player_pos.y
	print("BLOCKCRAFT_AUTOTEST jump_start pos=%s on_ground=%s" % [player_pos, on_ground])
	jump_queued = true
	await get_tree().create_timer(0.28).timeout
	var jumped := player_pos.y < ground_y - 25.0
	await get_tree().create_timer(0.9).timeout
	var landed := on_ground and absf(player_pos.y - ground_y) < 40.0

	# Mine the solid tile at the player's feet, then build it back.
	var tx := int(floor((player_pos.x + player_size.x * 0.5) / TILE))
	var ty := int(floor((player_pos.y + player_size.y + 4.0) / TILE))
	var mined := _mine_tile(tx, ty)
	var built := false
	if mined:
		await get_tree().create_timer(0.15).timeout
		# Step aside in data only: build where we mined once clear of it.
		player_pos.x += TILE * 1.5
		selected_index = BUILDABLE.find(Block.DIRT)
		built = _build_tile(tx, ty)

	if screenshot_path != "":
		await RenderingServer.frame_post_draw
		var image := get_viewport().get_texture().get_image()
		image.save_png(screenshot_path)

	var ok := moved and jumped and landed and mined and built
	print("BLOCKCRAFT_AUTOTEST %s moved=%s jumped=%s landed=%s mined=%s built=%s pos=%s resources=%s" % [
		"PASS" if ok else "FAIL", moved, jumped, landed, mined, built, player_pos, resources])
	get_tree().quit(0 if ok else 1)
