extends Node2D
## Blockcraft — Godot slice.
## One-script sandbox: procedural tile world, AABB tile physics, mine/build,
## day/night, slimes, touch buttons. Mirrors the HTML prototype's approach:
## the world is a byte grid, drawn directly (visible tiles only).

const TILE := 32
const COLS := 160
const ROWS := 64
const SEA_Y := 42
const GRAVITY := 1150.0
const FALL_GRAVITY := 1650.0
const MOVE_SPEED := 252.0
const GROUND_ACCEL := 2800.0
const AIR_ACCEL := 1750.0
const GROUND_FRICTION := 3200.0
const JUMP_SPEED := 525.0
const MAX_FALL_SPEED := 840.0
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
var touch_jump_held := false
var jump_queued := false
var jump_held_prev := false
var jump_buffer := 0.0
var jump_hold_timer := 0.0
var coyote_time := 0.0
var step_visual_offset := 0.0
var squash_timer := 0.0
var stretch_timer := 0.0
var dust_timer := 0.0
var camera_dip := 0.0
var particles: Array = []

var camera: Camera2D
var player_sprite: Sprite2D
var darkness: ColorRect
var hud_label: Label
var clock_label: Label
var health_bar: ColorRect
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
	camera.position_smoothing_speed = 6.2
	add_child(camera)
	camera.make_current()

	player_sprite = Sprite2D.new()
	player_sprite.texture = tex_player_idle
	player_sprite.scale = Vector2(2.35, 2.35)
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
	var stepped_amount := 0.0

	var start_y := pos.y
	pos.x += vel.x * dt
	if vel.x != 0.0 and _rect_hits_solid(pos, size):
		# Step-up assist: climb a single-tile step instead of stopping dead.
		# The caller smooths the visual pop with stepped_amount.
		var stepped := Vector2(pos.x, start_y - TILE)
		if vel.y >= 0.0 and not _rect_hits_solid(stepped, size):
			pos = stepped
			stepped_amount = TILE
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
	return {"pos": pos, "vel": vel, "on_ground": grounded, "stepped": stepped_amount}


# -------------------------------------------------------------------- update

func _process(dt: float) -> void:
	elapsed += dt
	_update_day(dt)
	_update_player(dt)
	_update_particles(dt)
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

	# Acceleration and friction instead of instant start/stop. Turning around
	# gets extra bite so direction changes feel responsive, not slippery.
	if dir != 0:
		var accel := GROUND_ACCEL if on_ground else AIR_ACCEL
		if signf(player_vel.x) != 0.0 and signf(player_vel.x) != float(dir):
			accel *= 1.8
			if on_ground and absf(player_vel.x) > 150.0:
				_spawn_dust(player_pos + Vector2(player_size.x * 0.5, player_size.y), 2, -dir)
		player_vel.x = move_toward(player_vel.x, dir * MOVE_SPEED, accel * dt)
		walk_time += dt * clampf(absf(player_vel.x) / MOVE_SPEED, 0.25, 1.15)
	elif on_ground:
		player_vel.x = move_toward(player_vel.x, 0.0, GROUND_FRICTION * dt)
	else:
		player_vel.x = move_toward(player_vel.x, 0.0, 220.0 * dt)

	var jump_held := Input.is_physical_key_pressed(KEY_SPACE) \
		or Input.is_physical_key_pressed(KEY_W) \
		or Input.is_physical_key_pressed(KEY_UP) \
		or touch_jump_held
	if (jump_held and not jump_held_prev) or jump_queued:
		jump_buffer = 0.15
	jump_held_prev = jump_held
	jump_queued = false
	jump_buffer = maxf(0.0, jump_buffer - dt)
	jump_hold_timer = maxf(0.0, jump_hold_timer - dt)
	coyote_time = 0.12 if on_ground else maxf(0.0, coyote_time - dt)
	if jump_buffer > 0.0 and (on_ground or coyote_time > 0.0):
		player_vel.y = -JUMP_SPEED
		on_ground = false
		jump_buffer = 0.0
		jump_hold_timer = 0.18
		coyote_time = 0.0
		stretch_timer = 0.16
		_spawn_dust(player_pos + Vector2(player_size.x * 0.5, player_size.y), 5, 0)
		sfx["jump"].play()

	# Snappier arc: float a touch at the apex, fall faster than you rose,
	# and cut the jump short if the button is released early.
	var gravity := GRAVITY
	if player_vel.y > 0.0:
		gravity = FALL_GRAVITY
	elif absf(player_vel.y) < 95.0:
		gravity *= 0.55
	if player_vel.y < 0.0 and not jump_held and jump_hold_timer <= 0.0:
		gravity *= 2.1
	player_vel.y = minf(player_vel.y + gravity * dt, MAX_FALL_SPEED)

	var was_grounded := on_ground
	var fall_speed := player_vel.y
	var result := _move_body(player_pos, player_size, player_vel, dt)
	player_pos = result.pos
	player_vel = result.vel
	on_ground = result.on_ground
	if result.stepped > 0.0:
		step_visual_offset = result.stepped
	step_visual_offset = move_toward(step_visual_offset, 0.0, 300.0 * dt)

	if on_ground and not was_grounded and fall_speed > 240.0:
		squash_timer = clampf(fall_speed / 2600.0, 0.10, 0.24)
		camera_dip = clampf(fall_speed / 90.0, 2.0, 8.0)
		_spawn_dust(player_pos + Vector2(player_size.x * 0.5, player_size.y), 7, 0)
	camera_dip = move_toward(camera_dip, 0.0, 42.0 * dt)
	squash_timer = maxf(0.0, squash_timer - dt)
	stretch_timer = maxf(0.0, stretch_timer - dt)

	if on_ground and dir != 0 and absf(player_vel.x) > 155.0:
		dust_timer -= dt
		if dust_timer <= 0.0:
			dust_timer = 0.13
			_spawn_dust(player_pos + Vector2(player_size.x * 0.5 - facing * 8.0, player_size.y), 1, -facing)

	iframes = maxf(0.0, iframes - dt)
	if health < 100.0 and iframes <= 0.0:
		health = minf(100.0, health + 4.0 * dt)

	# Sprite feel: bigger on screen, run bob and lean, squash on landing,
	# stretch on jump, gentle idle breathing. Feet stay planted through it.
	var base_scale := 2.35
	var scale_x := base_scale
	var scale_y := base_scale
	if squash_timer > 0.0:
		var k := squash_timer / 0.24
		scale_x = base_scale * (1.0 + 0.20 * k)
		scale_y = base_scale * (1.0 - 0.24 * k)
	elif stretch_timer > 0.0:
		var k := stretch_timer / 0.16
		scale_x = base_scale * (1.0 - 0.12 * k)
		scale_y = base_scale * (1.0 + 0.16 * k)
	elif on_ground and dir == 0:
		scale_y = base_scale * (1.0 + sin(elapsed * 2.3) * 0.018)

	var bob := 0.0
	if on_ground and absf(player_vel.x) > 30.0:
		bob = -absf(sin(walk_time * 11.0)) * 3.0
	var sprite_height := 24.0 * scale_y
	player_sprite.position = Vector2(
		player_pos.x + player_size.x * 0.5,
		player_pos.y + player_size.y - sprite_height * 0.5 + 2.0 + bob + step_visual_offset)
	player_sprite.scale = Vector2(scale_x, scale_y)
	player_sprite.rotation = clampf(player_vel.x * 0.00032, -0.09, 0.09) \
		+ (clampf(player_vel.y * 0.00010, -0.06, 0.08) * facing if not on_ground else 0.0)
	player_sprite.flip_h = facing < 0
	if not on_ground:
		player_sprite.texture = tex_player_jump
	elif absf(player_vel.x) > 30.0:
		player_sprite.texture = tex_player_walk[int(walk_time * 9.0) % 2]
	else:
		player_sprite.texture = tex_player_idle
	player_sprite.modulate = Color(1, 0.45, 0.45) if iframes > 0.0 else Color.WHITE


func _spawn_dust(at: Vector2, count: int, drift_dir: int) -> void:
	for i in count:
		if particles.size() > 180:
			return
		particles.append({
			"pos": at + Vector2(rng.randf_range(-9.0, 9.0), rng.randf_range(-3.0, 0.0)),
			"vel": Vector2(drift_dir * rng.randf_range(18.0, 55.0) + rng.randf_range(-24.0, 24.0),
				rng.randf_range(-46.0, -10.0)),
			"life": rng.randf_range(0.28, 0.55),
			"max_life": 0.55,
			"size": rng.randf_range(2.5, 5.5),
			"color": Color(0.92, 0.86, 0.74),
			"gravity": -55.0,
		})


func _spawn_block_burst(tx: int, ty: int, block: int) -> void:
	var colors := {
		Block.GRASS: Color(0.35, 0.78, 0.32), Block.DIRT: Color(0.55, 0.36, 0.20),
		Block.STONE: Color(0.62, 0.64, 0.68), Block.SAND: Color(0.92, 0.82, 0.55),
		Block.WOOD: Color(0.48, 0.30, 0.16), Block.LEAVES: Color(0.20, 0.55, 0.24),
	}
	var center := Vector2(tx * TILE + TILE * 0.5, ty * TILE + TILE * 0.5)
	for i in 12:
		if particles.size() > 200:
			return
		var angle := rng.randf_range(0.0, TAU)
		var speed := rng.randf_range(45.0, 175.0)
		particles.append({
			"pos": center + Vector2(rng.randf_range(-10.0, 10.0), rng.randf_range(-10.0, 10.0)),
			"vel": Vector2(cos(angle) * speed, sin(angle) * speed - 70.0),
			"life": rng.randf_range(0.32, 0.62),
			"max_life": 0.62,
			"size": rng.randf_range(2.5, 6.0),
			"color": colors.get(block, Color.WHITE),
			"gravity": 620.0,
		})


func _update_particles(dt: float) -> void:
	for i in range(particles.size() - 1, -1, -1):
		var p: Dictionary = particles[i]
		p.life -= dt
		if p.life <= 0.0:
			particles.remove_at(i)
			continue
		p.vel.y += p.gravity * dt
		p.vel.x = move_toward(p.vel.x, 0.0, 130.0 * dt)
		p.pos += p.vel * dt
		particles[i] = p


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
			s.vel = Vector2(signf(dx) * 82.0, -335.0)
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
	# Look where the player is heading, dip a little on hard landings, and
	# follow the smoothed step-up instead of snapping a full tile.
	target.x += facing * 34.0 + player_vel.x * 0.10
	target.y += clampf(player_vel.y * 0.035, -26.0, 34.0) + camera_dip + step_visual_offset * 0.65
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
	_spawn_block_burst(tx, ty, b)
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
	_spawn_block_burst(tx, ty, b)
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
	label.add_theme_color_override("font_outline_color", Color(0.05, 0.08, 0.12, 0.9))
	label.add_theme_constant_override("outline_size", 6)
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
	btn.add_theme_color_override("font_color", Color(0.96, 0.98, 1.0))
	btn.add_theme_color_override("font_hover_color", Color.WHITE)
	btn.add_theme_color_override("font_pressed_color", Color(1.0, 0.92, 0.72))
	for state in ["normal", "hover", "pressed"]:
		var style := StyleBoxFlat.new()
		style.bg_color = Color(0.07, 0.11, 0.17, 0.62 if state == "normal" else 0.82)
		if state == "pressed":
			style.bg_color = Color(0.16, 0.28, 0.20, 0.88)
		style.border_color = Color(1, 1, 1, 0.28)
		style.set_border_width_all(1)
		style.set_corner_radius_all(12)
		style.content_margin_top = 6
		style.content_margin_bottom = 6
		btn.add_theme_stylebox_override(state, style)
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

	var health_bg := ColorRect.new()
	health_bg.position = Vector2(14, 12)
	health_bg.size = Vector2(224, 18)
	health_bg.color = Color(0.05, 0.07, 0.10, 0.72)
	health_bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	layer.add_child(health_bg)
	health_bar = ColorRect.new()
	health_bar.position = Vector2(16, 14)
	health_bar.size = Vector2(220, 14)
	health_bar.color = Color(0.36, 0.82, 0.38, 0.95)
	health_bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	layer.add_child(health_bar)

	hud_label = _make_label(layer, Vector2(14, 36), 20)
	clock_label = _make_label(layer, Vector2(14, 64), 18)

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
	jump_btn.button_up.connect(_release_jump)


func _set_touch(which: String, pressed: bool) -> void:
	if which == "left":
		touch_left = pressed
	elif which == "right":
		touch_right = pressed


func _queue_jump() -> void:
	jump_queued = true
	touch_jump_held = true


func _release_jump() -> void:
	touch_jump_held = false


func _update_hud() -> void:
	if hud_label == null:
		return
	var selected: int = BUILDABLE[selected_index]
	var cost: int = Block.DIRT if selected == Block.GRASS else selected
	if health_bar:
		health_bar.size.x = 220.0 * clampf(health / 100.0, 0.0, 1.0)
		health_bar.color = Color(0.88, 0.30, 0.26, 0.95) if health < 32.0 \
			else Color(0.36, 0.82, 0.38, 0.95)
	hud_label.text = "Wood %d  Stone %d  Dirt %d  Sand %d  Leaves %d" % [
		resources[Block.WOOD], resources[Block.STONE],
		resources[Block.DIRT], resources[Block.SAND], resources[Block.LEAVES],
	]
	var night := _daylight() < 0.25
	clock_label.text = "%s %d" % ["Night" if night else "Day", day_count]
	mode_button.text = "Build" if build_mode else "Mine"
	select_button.text = "%s (%d)" % [BLOCK_NAMES[selected], resources.get(cost, 0)]
	darkness.color.a = (1.0 - _daylight()) * 0.45


# ------------------------------------------------------------------- drawing

func _hash2(x: int, y: int, salt: int = 0) -> float:
	return fposmod(sin(float(x * 127 + y * 311 + salt * 74)) * 43758.5453, 1.0)


func _draw_shadow(pos: Vector2, size: Vector2) -> void:
	var tx := int(floor((pos.x + size.x * 0.5) / TILE))
	var start_ty := int(floor((pos.y + size.y) / TILE))
	for ty in range(start_ty, mini(start_ty + 9, ROWS)):
		if _is_solid(tx, ty):
			var ground_y := ty * TILE
			var distance := clampf(ground_y - (pos.y + size.y), 0.0, 220.0)
			var width := size.x * lerpf(1.05, 0.45, distance / 220.0)
			var alpha := lerpf(0.30, 0.08, distance / 220.0)
			var shadow := PackedVector2Array()
			for si in 20:
				var ang := si * TAU / 20.0
				shadow.append(Vector2(pos.x + size.x * 0.5 + cos(ang) * width * 0.5,
					ground_y + 4.0 + sin(ang) * 5.0))
			draw_colored_polygon(shadow, Color(0.02, 0.05, 0.03, alpha))
			return


func _draw() -> void:
	var view := get_viewport_rect().size
	var center := camera.position if camera else player_pos
	var top_left := center - view * 0.5
	var daylight := _daylight()
	var bg_alpha := clampf(1.0 - (center.y - 1280.0) / 760.0, 0.12, 1.0)

	# Layered sky: deep blue up top, pale/warm at the horizon.
	var sky_top := Color(0.025, 0.04, 0.14).lerp(Color(0.20, 0.52, 0.92), daylight)
	var sunset := clampf(1.0 - absf(daylight - 0.32) * 3.2, 0.0, 1.0)
	var sky_horizon := Color(0.10, 0.13, 0.30).lerp(Color(0.72, 0.86, 0.98), daylight)
	sky_horizon = sky_horizon.lerp(Color(0.98, 0.62, 0.38), sunset * 0.55)
	var bands := 14
	for i in bands:
		var t0 := float(i) / bands
		var band_rect := Rect2(top_left.x - 90.0, top_left.y - 90.0 + (view.y + 180.0) * t0,
			view.x + 180.0, (view.y + 180.0) / bands + 1.0)
		draw_rect(band_rect, sky_top.lerp(sky_horizon, pow(t0, 1.35)))

	if daylight < 0.6:
		var star_alpha := (0.6 - daylight) / 0.6
		for i in 90:
			var sx := top_left.x + fposmod(i * 173.3 - center.x * 0.15, view.x)
			var sy := top_left.y + fposmod(i * 97.7, view.y * 0.65)
			var twinkle := 0.65 + 0.35 * sin(elapsed * 2.0 + i * 1.7)
			draw_texture_rect(tex_star, Rect2(sx, sy, 8, 8), false,
				Color(1, 1, 1, star_alpha * twinkle))

	# Sun and moon ride opposite arcs, each with a soft glow.
	var sun_t := day_time
	var sun_pos := Vector2(
		top_left.x + sun_t * view.x,
		top_left.y + view.y * 0.72 - sin(sun_t * TAU) * view.y * 0.55)
	if daylight > 0.03:
		draw_circle(sun_pos, 74.0, Color(1.0, 0.82, 0.42, 0.05 * daylight))
		draw_circle(sun_pos, 52.0, Color(1.0, 0.86, 0.48, 0.08 * daylight))
	draw_texture_rect(tex_sun, Rect2(sun_pos - Vector2(36, 36), Vector2(72, 72)), false)
	var moon_t := fposmod(day_time + 0.5, 1.0)
	var moon_pos := Vector2(
		top_left.x + moon_t * view.x,
		top_left.y + view.y * 0.72 - sin(moon_t * TAU) * view.y * 0.55)
	if daylight < 0.75:
		draw_circle(moon_pos, 54.0, Color(0.78, 0.86, 1.0, 0.10 * (1.0 - daylight)))
	draw_texture_rect(tex_moon, Rect2(moon_pos - Vector2(30, 30), Vector2(60, 60)), false)

	# Two cloud layers drifting at different speeds.
	for layer_i in 2:
		var factor := 0.22 if layer_i == 0 else 0.42
		var cloud_w := 92.0 if layer_i == 0 else 140.0
		for i in 7:
			var cx := top_left.x + fposmod(i * 311.0 + layer_i * 157.0 + elapsed * (4.0 + layer_i * 4.0)
				- center.x * factor, view.x + 260.0) - 130.0
			var cy := top_left.y + 24.0 + layer_i * 42.0 + fposmod(i * 83.0 + layer_i * 37.0, view.y * 0.26)
			draw_texture_rect(tex_cloud[(i + layer_i) % 2],
				Rect2(cx, cy, cloud_w, cloud_w * 0.5), false,
				Color(1, 1, 1, (0.20 + daylight * 0.42) * (0.65 if layer_i == 0 else 1.0)))

	# Distant blocky mountains, then two parallax hill layers with tree
	# silhouettes, so the world has depth behind the playable tiles.
	var mountain_color := Color(0.16, 0.26, 0.42).lerp(Color(0.42, 0.58, 0.76), daylight)
	mountain_color.a = 0.62 * bg_alpha
	var mountain := PackedVector2Array()
	var m_base := top_left.y + view.y * 0.86
	mountain.append(Vector2(top_left.x - 90.0, m_base + 90.0))
	var mx := -90.0
	while mx <= view.x + 90.0:
		var sample := mx + center.x * 0.14
		var peak := 95.0 + 72.0 * (0.5 + 0.5 * sin(sample * 0.011 + 1.3)) \
			+ 34.0 * sin(sample * 0.031)
		mountain.append(Vector2(top_left.x + mx, m_base - peak))
		mx += 72.0
	mountain.append(Vector2(top_left.x + view.x + 90.0, m_base + 90.0))
	draw_colored_polygon(mountain, mountain_color)

	for hill_i in 2:
		var factor := 0.30 if hill_i == 0 else 0.48
		var base_ratio := 0.87 if hill_i == 0 else 0.93
		var amp := 92.0 if hill_i == 0 else 68.0
		var hill_color := Color(0.08, 0.20, 0.18).lerp(
			Color(0.34, 0.62, 0.42) if hill_i == 0 else Color(0.22, 0.50, 0.32), daylight)
		hill_color.a = (0.72 if hill_i == 0 else 0.88) * bg_alpha
		var hill := PackedVector2Array()
		hill.append(Vector2(top_left.x - 90.0, top_left.y + view.y + 90.0))
		var hx := -90.0
		while hx <= view.x + 90.0:
			var sample := hx + center.x * factor
			var height := amp * (0.55 + 0.45 * sin(sample * 0.009 + hill_i * 2.1)) \
				+ 18.0 * sin(sample * 0.027 + hill_i)
			hill.append(Vector2(top_left.x + hx, top_left.y + view.y * base_ratio - height))
			hx += 36.0
		hill.append(Vector2(top_left.x + view.x + 90.0, top_left.y + view.y + 90.0))
		draw_colored_polygon(hill, hill_color)

		if hill_i == 1:
			var spacing := 196.0
			var first := int(floor((center.x * factor - 120.0) / spacing))
			for ti in range(first, first + int(view.x / spacing) + 3):
				if _hash2(ti, 7, 3) < 0.22:
					continue
				var sample := ti * spacing + _hash2(ti, 8, 4) * 74.0
				var sx := top_left.x + sample - center.x * factor
				var height := amp * (0.55 + 0.45 * sin(sample * 0.009 + 2.1)) \
					+ 18.0 * sin(sample * 0.027 + 1.0)
				var ground_y := top_left.y + view.y * base_ratio - height + 4.0
				var tree_color := Color(0.05, 0.16, 0.13).lerp(Color(0.15, 0.40, 0.24), daylight)
				tree_color.a = 0.92 * bg_alpha
				var trunk_h := 34.0 + _hash2(ti, 9, 5) * 24.0
				draw_rect(Rect2(sx - 3.0, ground_y - trunk_h, 6.0, trunk_h), tree_color)
				draw_circle(Vector2(sx, ground_y - trunk_h - 12.0), 24.0, tree_color)
				draw_circle(Vector2(sx - 17.0, ground_y - trunk_h - 2.0), 16.0, tree_color)
				draw_circle(Vector2(sx + 17.0, ground_y - trunk_h - 2.0), 16.0, tree_color)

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
				draw_texture_rect(water_textures[water_frame], rect, false, Color(1, 1, 1, 0.82))
				if _get_tile(tx, ty - 1) == Block.EMPTY:
					var wave := PackedVector2Array()
					for wi in 5:
						var wx := rect.position.x + wi * 8.0
						wave.append(Vector2(wx, rect.position.y + 3.0
							+ sin(elapsed * 3.2 + tx * 1.4 + wi * 1.1) * 1.6))
					draw_polyline(wave, Color(0.78, 0.94, 1.0, 0.75), 2.0)
				continue

			# Per-tile tint variation and depth shading break up the flat grid.
			var variation := 0.92 + _hash2(tx, ty, 1) * 0.15
			var depth := ty - _surface_y(tx)
			var shade := clampf(1.0 - maxf(0.0, float(depth)) * 0.032, 0.52, 1.0)
			var tint_value := variation * shade
			draw_texture_rect(tile_textures[b], rect, false,
				Color(tint_value, tint_value, tint_value))

			# Speckles on earth and stone.
			if b == Block.DIRT or b == Block.STONE or b == Block.SAND:
				for si in 3:
					var px := rect.position.x + 4.0 + _hash2(tx, ty, 10 + si) * 24.0
					var py := rect.position.y + 5.0 + _hash2(tx, ty, 20 + si) * 23.0
					var speckle := Color(0, 0, 0, 0.16) if si < 2 else Color(1, 1, 1, 0.13)
					draw_rect(Rect2(px, py, 3.0, 2.0), speckle)

			# Exposed-edge lighting: bright tops, shaded sides and undersides.
			var above := _get_tile(tx, ty - 1)
			if above == Block.EMPTY or above == Block.WATER:
				var top_color := Color(0.55, 0.95, 0.42, 0.55) if b == Block.GRASS \
					else Color(1, 1, 1, 0.20)
				draw_rect(Rect2(rect.position, Vector2(TILE, 3.0)), top_color)
			if _get_tile(tx - 1, ty) == Block.EMPTY:
				draw_rect(Rect2(rect.position, Vector2(3.0, TILE)), Color(1, 1, 1, 0.10))
			if _get_tile(tx + 1, ty) == Block.EMPTY:
				draw_rect(Rect2(rect.position + Vector2(TILE - 4.0, 0), Vector2(4.0, TILE)),
					Color(0, 0, 0, 0.20))
			if _get_tile(tx, ty + 1) == Block.EMPTY:
				draw_rect(Rect2(rect.position + Vector2(0, TILE - 5.0), Vector2(TILE, 5.0)),
					Color(0, 0, 0, 0.28))

			# Grass blades and the odd flower on exposed grass.
			if b == Block.GRASS and above == Block.EMPTY:
				for gi in 4:
					var gx := rect.position.x + 4.0 + gi * 8.0 + _hash2(tx, ty, 30 + gi) * 3.0
					var gh := 4.0 + _hash2(tx, ty, 40 + gi) * 5.0
					var sway := sin(elapsed * 1.8 + tx * 0.9 + gi) * 1.4
					draw_line(Vector2(gx, rect.position.y + 1.0),
						Vector2(gx + sway, rect.position.y - gh),
						Color(0.30, 0.78, 0.30, 0.95), 2.0)
				if _hash2(tx, ty, 55) < 0.07:
					var fx := rect.position.x + 8.0 + _hash2(tx, ty, 56) * 16.0
					var fy := rect.position.y - 9.0
					draw_line(Vector2(fx, rect.position.y), Vector2(fx, fy),
						Color(0.25, 0.65, 0.28), 2.0)
					var petal: Color = [Color(0.98, 0.55, 0.72), Color(0.99, 0.85, 0.35),
						Color(0.96, 0.96, 0.98)][int(_hash2(tx, ty, 57) * 3.0) % 3]
					for pi in 4:
						var ang := pi * TAU / 4.0
						draw_circle(Vector2(fx + cos(ang) * 3.4, fy + sin(ang) * 3.4), 2.7, petal)
					draw_circle(Vector2(fx, fy), 2.2, Color(0.99, 0.78, 0.30))

			# Leaf highlights on top, shadow underneath.
			if b == Block.LEAVES:
				if above == Block.EMPTY:
					for li in 4:
						var lx := rect.position.x + 4.0 + _hash2(tx, ty, 60 + li) * 24.0
						draw_rect(Rect2(lx, rect.position.y + 2.0, 4.0, 3.0),
							Color(0.62, 0.95, 0.48, 0.55))
				if _get_tile(tx, ty + 1) == Block.EMPTY:
					draw_rect(Rect2(rect.position + Vector2(0, TILE - 7.0), Vector2(TILE, 7.0)),
						Color(0.02, 0.16, 0.05, 0.35))

	_draw_shadow(player_pos, player_size)
	for s in slimes:
		_draw_shadow(s.pos, Vector2(28, 24))
		var frame := int(elapsed * 5.0 + s.pos.x * 0.01) % 2
		var squash := 1.0
		if not s.on_ground:
			squash = clampf(1.0 - s.vel.y * 0.00045, 0.82, 1.18)
		var sw := 34.0 / squash
		var sh := 29.0 * squash
		draw_texture_rect(tex_slime[frame],
			Rect2(s.pos.x + 14.0 - sw * 0.5, s.pos.y + 24.0 - sh, sw, sh), false)

	for p in particles:
		var ratio := clampf(p.life / p.max_life, 0.0, 1.0)
		var pcolor: Color = p.color
		pcolor.a = ratio * 0.9
		var psize: float = p.size * (0.55 + ratio * 0.45)
		draw_rect(Rect2(p.pos - Vector2(psize, psize) * 0.5, Vector2(psize, psize)), pcolor)

	# Highlight the tile under the pointer when it is in reach.
	var mouse := get_global_mouse_position()
	var mtx := int(floor(mouse.x / TILE))
	var mty := int(floor(mouse.y / TILE))
	var tile_center := Vector2(mtx * TILE + TILE * 0.5, mty * TILE + TILE * 0.5)
	if tile_center.distance_to(player_pos + player_size * 0.5) <= REACH:
		var pulse := 0.65 + 0.30 * sin(elapsed * 6.0)
		draw_rect(Rect2(mtx * TILE, mty * TILE, TILE, TILE), Color(1, 1, 1, 0.13))
		draw_rect(Rect2(mtx * TILE, mty * TILE, TILE, TILE), Color(1, 1, 1, pulse), false, 2.0)

	# Soft vignette to settle the frame.
	for vi in 5:
		var va: float = [0.055, 0.040, 0.027, 0.016, 0.007][vi]
		var inset := vi * 13.0
		draw_rect(Rect2(top_left.x, top_left.y + inset, view.x, 13.0),
			Color(0.02, 0.04, 0.08, va))
		draw_rect(Rect2(top_left.x, top_left.y + view.y - 13.0 - inset, view.x, 13.0),
			Color(0.02, 0.04, 0.08, va))
		draw_rect(Rect2(top_left.x + inset, top_left.y, 13.0, view.y),
			Color(0.02, 0.04, 0.08, va))
		draw_rect(Rect2(top_left.x + view.x - 13.0 - inset, top_left.y, 13.0, view.y),
			Color(0.02, 0.04, 0.08, va))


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
