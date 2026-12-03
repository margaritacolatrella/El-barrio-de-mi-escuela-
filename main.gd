extends Node2D

const W := 960.0
const H := 540.0
const GROUND := 430.0
const LEVELS := [
	{"name": "Calle Chilavert", "length": 3000.0, "next": "Unanue", "sky": Color("#7fc9ff"), "horizon": Color("#dff3ff")},
	{"name": "Avenida Unanue", "length": 4000.0, "next": "Bustamante", "sky": Color("#61b8ff"), "horizon": Color("#ffe9c2")},
	{"name": "Calle Bustamante", "length": 5000.0, "next": "el Instituto Ayelén", "sky": Color("#ff9d5c"), "horizon": Color("#ffe2ae")}
]

var state := "menu"
var level := 0
var elapsed := 0.0
var level_clock := 0.0
var overlay_time := 0.0
var camera_x := 0.0
var player := {}
var obstacles: Array[Dictionary] = []
var particles: Array[Dictionary] = []
var muted := false
var shake := 0.0
var keys := {}
var touch_left := false
var touch_right := false
var touch_jump := false
var font: Font

func _ready() -> void:
	font = ThemeDB.fallback_font
	player = _new_player()
	_build_level(0)
	set_process(true)
	set_process_input(true)

func _new_player() -> Dictionary:
	return {
		"x": 200.0, "y": GROUND, "vx": 0.0, "vy": 0.0,
		"hp": 5, "inv": 0.0, "stun": 0.0, "on_ground": true,
		"score": 0, "coins": 0, "facing": 1.0, "anim": 0.0,
		"dead": false
	}

func _goal() -> float:
	return float(LEVELS[level]["length"]) + (260.0 if level < 2 else 170.0)

func _can_start() -> bool:
	return state == "menu" or ((state == "over" or state == "win") and overlay_time > 0.7)

func _start_game() -> void:
	player = _new_player()
	level = 0
	_build_level(0)
	state = "play"
	overlay_time = 0.0

func _build_level(index: int) -> void:
	level = index
	obstacles.clear()
	particles.clear()
	var rng := RandomNumberGenerator.new()
	rng.seed = 77 + index * 13
	var px := 1000.0
	var length := float(LEVELS[index]["length"])
	while px < length - 500.0:
		var q := rng.randf()
		var q2 := rng.randf()
		var kind := "light" if q2 < 0.16 else ""
		if kind == "":
			if index == 0:
				kind = "dog" if q < 0.35 else ("cone" if q < 0.65 else ("puddle" if q < 0.85 else "coins"))
			else:
				kind = "dog" if q < 0.2 else ("cone" if q < 0.4 else ("puddle" if q < 0.55 else ("car" if q < 0.8 else "coins")))
		if kind == "coins":
			for k in range(4):
				obstacles.append({"type":"coin", "x":px + k * 48.0, "y":GROUND - 100.0 - sin(float(k) / 3.0 * PI) * 60.0, "got":false})
			px += 330.0
			continue
		var colors := [Color("#e5484d"), Color("#2f9e44"), Color("#1c7ed6"), Color("#f59f00")]
		obstacles.append({
			"type":kind, "x":px, "x0":px, "on":false, "speed":170.0 + index * 60.0 + rng.randf_range(0,60),
			"color":colors[rng.randi_range(0,3)], "timer":0.0, "phase":"walk",
			"bark":0.0, "width":170.0, "done":false, "cooldown":0.0
		})
		px += (380.0 if kind == "car" else (400.0 if kind == "light" else 280.0)) + rng.randf_range(0,160)
	player["x"] = 200.0
	player["y"] = GROUND
	player["vx"] = 0.0
	player["vy"] = 0.0
	player["hp"] = 5
	player["inv"] = 0.0
	player["stun"] = 0.0
	player["on_ground"] = true
	player["dead"] = false
	camera_x = 0.0
	shake = 0.0

func _input(event: InputEvent) -> void:
	if event is InputEventKey:
		if event.pressed and not event.echo:
			if event.keycode == KEY_M:
				muted = not muted
			elif event.keycode == KEY_P and (state == "play" or state == "paused"):
				state = "paused" if state == "play" else "play"
			elif (event.keycode == KEY_ENTER or event.keycode == KEY_SPACE) and _can_start():
				_start_game()
		if event.keycode in [KEY_LEFT, KEY_RIGHT, KEY_UP, KEY_A, KEY_D, KEY_W, KEY_SPACE]:
			keys[event.keycode] = event.pressed
	if event is InputEventScreenTouch:
		if event.pressed:
			_handle_pointer(event.position)
		else:
			touch_left = false
			touch_right = false
			touch_jump = false
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT and event.pressed:
		_handle_pointer(event.position)
	if event is InputEventMouseMotion and Input.is_mouse_button_pressed(MOUSE_BUTTON_LEFT):
		_set_touch_zone(event.position)

func _handle_pointer(pos: Vector2) -> void:
	if _can_start():
		_start_game()
		return
	if state == "paused":
		state = "play"
		return
	_set_touch_zone(pos)

func _set_touch_zone(pos: Vector2) -> void:
	var px := pos.x / maxf(1.0, get_viewport_rect().size.x)
	touch_left = px < 0.33
	touch_right = px > 0.66
	touch_jump = px >= 0.33 and px <= 0.66

func _process(delta: float) -> void:
	var d := minf(delta, 0.05)
	elapsed += d
	_update_particles(d)
	shake = maxf(0.0, shake - d * 40.0)
	if state == "over" or state == "win":
		overlay_time += d
	if state == "clear":
		level_clock -= d
		if level_clock <= 0.0:
			_build_level(level + 1)
			state = "play"
	if state == "play":
		_update_game(d)
		camera_x = lerpf(camera_x, float(player["x"]) - 340.0, minf(1.0, d * 7.0))
		camera_x = clampf(camera_x, 0.0, float(LEVELS[level]["length"]) + 760.0 - W)
	queue_redraw()

func _update_particles(d: float) -> void:
	for p in particles:
		p["vy"] += 1200.0 * d
		p["x"] += p["vx"] * d
		p["y"] += p["vy"] * d
		p["life"] -= d
	var keep: Array[Dictionary] = []
	for p in particles:
		if float(p["life"]) > 0.0:
			keep.append(p)
	particles = keep

func _update_game(d: float) -> void:
	player["inv"] = maxf(0.0, float(player["inv"]) - d)
	player["stun"] = maxf(0.0, float(player["stun"]) - d)
	var ax := 0.0
	if float(player["stun"]) <= 0.0:
		if bool(keys.get(KEY_LEFT, false)) or bool(keys.get(KEY_A, false)) or touch_left:
			ax -= 1.0
		if bool(keys.get(KEY_RIGHT, false)) or bool(keys.get(KEY_D, false)) or touch_right:
			ax += 1.0
	player["vx"] = lerpf(float(player["vx"]), ax * 280.0, minf(1.0, d * 16.0))
	if ax != 0.0:
		player["facing"] = ax
	player["x"] = maxf(40.0, float(player["x"]) + float(player["vx"]) * d)
	player["anim"] = float(player["anim"]) + d * absf(float(player["vx"])) / 280.0
	var jump_pressed := bool(keys.get(KEY_UP, false)) or bool(keys.get(KEY_W, false)) or bool(keys.get(KEY_SPACE, false)) or touch_jump
	if jump_pressed and bool(player["on_ground"]) and float(player["stun"]) <= 0.0:
		player["vy"] = -920.0
		player["on_ground"] = false
	if not jump_pressed and float(player["vy"]) < -320.0:
		player["vy"] = float(player["vy"]) * 0.86
	player["vy"] = float(player["vy"]) + 2500.0 * d
	player["y"] = float(player["y"]) + float(player["vy"]) * d
	if float(player["y"]) >= GROUND:
		player["y"] = GROUND
		player["vy"] = 0.0
		player["on_ground"] = true
	else:
		player["on_ground"] = false

	var px := float(player["x"])
	var py := float(player["y"])
	var bx := px - 16.0
	var by := py - 70.0
	for o in obstacles:
		var kind := str(o["type"])
		if kind == "coin":
			if not bool(o["got"]) and absf(float(o["x"]) - px) < 36.0 and absf(float(o["y"]) - (py - 40.0)) < 52.0:
				o["got"] = true
				player["coins"] = int(player["coins"]) + 1
				player["score"] = int(player["score"]) + 10
				_burst(float(o["x"]), float(o["y"]), 8, Color("#ffe066"))
			continue
		if kind == "light":
			if not bool(o["on"]) and px > float(o["x"]) - 620.0:
				o["on"] = true
			if not bool(o["on"]):
				continue
			o["timer"] = float(o["timer"]) + d
			var wait_time := 3.0 if str(o["phase"]) == "walk" else 2.4
			if float(o["timer"]) > wait_time:
				o["timer"] = 0.0
				o["phase"] = "wait" if str(o["phase"]) == "walk" else "walk"
				if str(o["phase"]) == "wait" and px > float(o["x"]) and px < float(o["x"]) + float(o["width"]):
					_hurt()
			if str(o["phase"]) == "wait" and px + 16.0 > float(o["x"]) and px - 16.0 < float(o["x"]) + float(o["width"]):
				if px < float(o["x"]) + float(o["width"]) / 2.0:
					player["x"] = float(o["x"]) - 18.0
					if float(player["vx"]) > 0.0: player["vx"] = 0.0
				else:
					player["x"] = float(o["x"]) + float(o["width"]) + 18.0
					if float(player["vx"]) < 0.0: player["vx"] = 0.0
			continue
		if kind == "car":
			if not bool(o["on"]) and px > float(o["x0"]) - 1000.0:
				o["on"] = true
			if not bool(o["on"]) or bool(o["done"]):
				continue
			o["x"] = float(o["x"]) - float(o["speed"]) * d
			if float(o["x"]) < px - 700.0:
				o["done"] = true
				continue
			if bx < float(o["x"]) + 62.0 and bx + 32.0 > float(o["x"]) - 62.0 and by + 70.0 > GROUND - 58.0:
				_hurt()
			continue
		if kind == "dog":
			var distance := absf(float(o["x"]) - px)
			if bx < float(o["x"]) + 26.0 and bx + 32.0 > float(o["x"]) - 26.0 and by + 70.0 > GROUND - 46.0:
				_hurt()
			continue
		if kind == "cone":
			if bx < float(o["x"]) + 17.0 and bx + 32.0 > float(o["x"]) - 17.0 and by + 70.0 > GROUND - 42.0:
				_hurt()
			continue
		if kind == "puddle":
			o["cooldown"] = maxf(0.0, float(o["cooldown"]) - d)
			if bool(player["on_ground"]) and float(o["cooldown"]) <= 0.0 and absf(float(o["x"]) - px) < 50.0:
				o["cooldown"] = 1.0
				player["stun"] = 0.3
				player["vx"] = float(player["vx"]) * 0.2
				_burst(px, GROUND - 6.0, 10, Color("#7cc4ff"))

	if float(player["x"]) >= _goal():
		player["score"] = int(player["score"]) + 100
		_burst(float(player["x"]), float(player["y"]) - 60.0, 30, Color("#ffe066"))
		if level == 2:
			state = "win"
			overlay_time = 0.0
		else:
			state = "clear"
			level_clock = 2.2

func _hurt() -> void:
	if float(player["inv"]) > 0.0 or bool(player["dead"]):
		return
	player["hp"] = int(player["hp"]) - 1
	player["inv"] = 1.6
	player["stun"] = 0.35
	player["vy"] = -400.0
	player["vx"] = -float(player["facing"]) * 250.0
	shake = 12.0
	_burst(float(player["x"]), float(player["y"]) - 40.0, 12, Color("#ff4d6d"))
	if int(player["hp"]) <= 0:
		player["dead"] = true
		state = "over"
		overlay_time = 0.0

func _burst(x: float, y: float, count: int, color: Color) -> void:
	for i in range(count):
		var angle := randf() * TAU
		var speed := randf_range(100.0, 300.0)
		particles.append({"x":x, "y":y, "vx":cos(angle)*speed, "vy":sin(angle)*speed-100.0, "life":0.6, "color":color})

func _draw() -> void:
	if state == "menu":
		_draw_menu()
		return
	_draw_background()
	_draw_finish()
	_draw_obstacles()
	_draw_particles()
	_draw_player()
	_draw_hud()
	if state == "paused":
		draw_rect(Rect2(0,0,W,H), Color(0.02,0.04,0.08,0.72))
		_center_text("PAUSA", H/2, 56, Color.WHITE)
	elif state == "clear":
		draw_rect(Rect2(0,H/2-90,W,180), Color(0.03,0.06,0.11,0.75))
		_center_text("¡BUEN CAMINO!", H/2-10, 50, Color("#63e6be"))
		_center_text("Siguiente: " + str(LEVELS[level]["next"]), H/2+44, 26, Color.WHITE)
	elif state == "over":
		draw_rect(Rect2(0,0,W,H), Color(0.08,0.01,0.04,0.8))
		_center_text("¡UY! TE QUEDASTE SIN VIDAS", H/2-30, 42, Color("#ff6b6b"))
		_center_text("ENTER o tocá para reintentar", H/2+40, 25, Color("#ffe066"))
	elif state == "win":
		draw_rect(Rect2(0,0,W,H), Color(0.17,0.10,0.29,0.82))
		for i in range(80):
			var cx := fposmod(float(i*97) + sin(elapsed+i)*40.0, W)
			var cy := fposmod(float(i*57) + elapsed*90.0, H+60.0)-30.0
			draw_rect(Rect2(cx,cy,7,11), [Color("#ffd43b"),Color("#63e6be"),Color("#ff6b9d"),Color("#74c0fc")][i%4])
		_center_text("¡LLEGASTE AL AYELÉN!", H/2-60, 52, Color("#ffe066"))
		_center_text("La profe Margarita te recibió con una sonrisa", H/2, 22, Color.WHITE)
		_center_text(str(player["score"]) + " puntos · " + str(player["coins"]) + " monedas", H/2+46, 24, Color("#8ecae6"))
		_center_text("ENTER o tocá para jugar otra vez", H/2+110, 21, Color("#ffe066"))

func _draw_menu() -> void:
	draw_rect(Rect2(0,0,W,H), Color("#172644"))
	for i in range(16):
		var bh := 60.0 + float((i*53)%90)
		draw_rect(Rect2(float(i*64-20), H-120.0-bh, 60.0+float((i*37)%50), bh), Color(0.04,0.07,0.12,0.9))
	_center_text("EL BARRIO DE MI ESCUELA", 170.0 + sin(elapsed*2.0)*4.0, 54, Color("#ffe066"))
	_center_text("Villa Celina · ¡Llegá al Instituto Ayelén!", 222, 22, Color("#a5d8ff"))
	_center_text("▶  ENTER o TOCÁ para jugar", 320.0 + sin(elapsed*6.0)*2.0, 30, Color("#63e6be"))
	_center_text("← → mover     ↑ / ESPACIO saltar", 395, 18, Color("#cdd9e8"))
	_center_text("Celular: izquierda / centro (salto) / derecha", 430, 16, Color("#cdd9e8"))
	_center_text("Esperá el semáforo y esquivá perros, autos, conos y charcos", 462, 15, Color("#cdd9e8"))

func _draw_background() -> void:
	var sky := Color(LEVELS[level]["sky"])
	var horizon := Color(LEVELS[level]["horizon"])
	draw_rect(Rect2(0,0,W,H), sky)
	draw_rect(Rect2(0,220,W,210), horizon)
	draw_circle(Vector2(790,100), 38, Color("#fff8c8"))
	for i in range(6):
		var cloud_x := fposmod(float(i*400)-camera_x*0.15+elapsed*10.0, 2400.0)-300.0
		draw_circle(Vector2(cloud_x, 70.0+float((i*22)%120)), 20, Color(1,1,1,0.8))
		draw_circle(Vector2(cloud_x+30, 70.0+float((i*22)%120)-8), 25, Color(1,1,1,0.8))
		draw_circle(Vector2(cloud_x+55, 70.0+float((i*22)%120)), 19, Color(1,1,1,0.8))
	var building_colors := [Color("#f6dcb4"),Color("#cfe4f7"),Color("#f8c9c4"),Color("#d5f0cd"),Color("#efe1bb")]
	for i in range(40):
		var bw := 150.0 + float((i*37)%80)
		var bh := 110.0 + float((i*53)%60)
		var hx := float(i)*230.0-camera_x*0.5
		if hx < -300 or hx > W+50: continue
		var col: Color = building_colors[i%building_colors.size()]
		draw_rect(Rect2(hx,GROUND-bh,bw,bh),col)
		var roof := PackedVector2Array([Vector2(hx-10,GROUND-bh),Vector2(hx+bw/2,GROUND-bh-36),Vector2(hx+bw+10,GROUND-bh)])
		draw_colored_polygon(roof,Color("#b5543f"))
		draw_rect(Rect2(hx+bw*0.42,GROUND-50,30,50),Color("#6b4a2f"))
		draw_rect(Rect2(hx+14,GROUND-bh+22,30,26),Color("#bfe3ff"))
		draw_rect(Rect2(hx+bw-44,GROUND-bh+22,30,26),Color("#bfe3ff"))
	draw_rect(Rect2(0,GROUND,W,50),Color("#c3ccd8"))
	for a in range(-2,14):
		var xx := float(a)*84.0-fposmod(camera_x,84.0)
		draw_line(Vector2(xx,GROUND),Vector2(xx,GROUND+50),Color(0.35,0.43,0.51,0.3),2)
	draw_rect(Rect2(0,GROUND+50,W,12),Color("#efe9dc"))
	draw_rect(Rect2(0,GROUND+62,W,H-GROUND-62),Color("#4a5059"))
	for a in range(-2,12):
		var xx := float(a)*120.0-fposmod(camera_x,120.0)
		draw_rect(Rect2(xx,GROUND+90,70,6),Color("#ffd600"))

func _draw_finish() -> void:
	var e := float(LEVELS[level]["length"]) + 260.0-camera_x
	if e < -300 or e > W+300: return
	if level < 2:
		draw_rect(Rect2(e-4,GROUND-120,8,120),Color("#8a949e"))
		draw_rect(Rect2(e-100,GROUND-160,200,46),Color("#1c7ed6"))
		_center_text_at(str(LEVELS[level]["next"]).to_upper(),Vector2(e,GROUND-130),20,Color.WHITE)
		return
	draw_rect(Rect2(e-60,GROUND-260,470,260),Color("#fdf6e3"))
	draw_colored_polygon(PackedVector2Array([Vector2(e-84,GROUND-260),Vector2(e+175,GROUND-316),Vector2(e+434,GROUND-260)]),Color("#4a7fb5"))
	draw_rect(Rect2(e+15,GROUND-232,320,56),Color("#1c7ed6"))
	_center_text_at("INSTITUTO AYELÉN",Vector2(e+175,GROUND-196),27,Color.WHITE)
	for a in range(4):
		draw_rect(Rect2(e-20+a*105,GROUND-150,66,52),Color("#bfe3ff"))
	draw_rect(Rect2(e+133,GROUND-90,84,90),Color("#5b3a22"))
	_draw_teacher(e-40)

func _draw_teacher(xpos: float) -> void:
	var bob := sin(elapsed*4.0)*2.0
	draw_rect(Rect2(xpos-20,GROUND-128+bob,40,100),Color("#3a2415"))
	draw_rect(Rect2(xpos-14,GROUND-46,12,46),Color("#2f3a4d"))
	draw_rect(Rect2(xpos+2,GROUND-46,12,46),Color("#2f3a4d"))
	draw_rect(Rect2(xpos-21,GROUND-104,42,62),Color.WHITE)
	draw_line(Vector2(xpos+19,GROUND-96),Vector2(xpos+45,GROUND-126+bob),Color("#e8b98e"),8)
	draw_circle(Vector2(xpos,GROUND-118+bob),17,Color("#f3c79b"))
	draw_arc(Vector2(xpos,GROUND-118+bob),17,PI,TAU,16,Color("#3a2415"),8)
	draw_circle(Vector2(xpos-6,GROUND-118+bob),2.4,Color("#20160e"))
	draw_circle(Vector2(xpos+6,GROUND-118+bob),2.4,Color("#20160e"))
	_draw_text("¡Hola!",Vector2(xpos+67,GROUND-148),16,Color("#1c7ed6"))

func _draw_obstacles() -> void:
	for o in obstacles:
		var sx := float(o["x"])-camera_x
		if sx < -200 or sx > W+200: continue
		var kind := str(o["type"])
		if kind == "coin":
			if bool(o["got"]): continue
			var cy := float(o["y"])+sin(elapsed*3.0+float(o["x"]))*5.0
			draw_circle(Vector2(sx,cy),13,Color("#ffd43b"))
			draw_arc(Vector2(sx,cy),13,0,TAU,24,Color("#e8a800"),3)
		elif kind == "dog":
			draw_rect(Rect2(sx-26,GROUND-34,52,26),Color("#c98b4a"))
			draw_rect(Rect2(sx-20,GROUND-12,9,12),Color("#c98b4a"))
			draw_rect(Rect2(sx+8,GROUND-12,9,12),Color("#c98b4a"))
			draw_circle(Vector2(sx-24,GROUND-44),15,Color("#d69a58"))
			_draw_ellipse(Vector2(sx-33,GROUND-56),Vector2(6,11),Color("#a9702f"))
			draw_circle(Vector2(sx-42,GROUND-42),3,Color("#2b1b10"))
			draw_line(Vector2(sx+20,GROUND-30),Vector2(sx+30,GROUND-58+sin(elapsed*14)*6),Color("#b8793d"),6)
		elif kind == "cone":
			draw_colored_polygon(PackedVector2Array([Vector2(sx,GROUND-44),Vector2(sx+18,GROUND),Vector2(sx-18,GROUND)]),Color("#f76707"))
			draw_rect(Rect2(sx-11,GROUND-22,22,8),Color.WHITE)
		elif kind == "puddle":
			_draw_ellipse(Vector2(sx,GROUND-2),Vector2(48,9),Color(0.35,0.67,0.94,0.65))
		elif kind == "light":
			for k in range(6):
				draw_rect(Rect2(sx+8+k*26,GROUND+4,16,42),Color.WHITE)
			draw_rect(Rect2(sx-50,GROUND-190,8,190),Color("#4b5563"))
			draw_rect(Rect2(sx-68,GROUND-236,44,60),Color("#22262e"))
			var walk := str(o["phase"]) == "walk"
			draw_circle(Vector2(sx-46,GROUND-206),15,Color("#37b24d") if walk else Color("#f03e3e"))
			draw_rect(Rect2(sx-92,GROUND-266,92,26),Color("#37b24d") if walk else Color("#f03e3e"))
			_center_text_at("PASÁ" if walk else "ESPERÁ",Vector2(sx-46,GROUND-247),13,Color.WHITE)
			if not walk:
				draw_line(Vector2(sx,GROUND-48),Vector2(sx+float(o["width"]),GROUND-48),Color("#ffd43b"),8)
		elif kind == "car" and bool(o["on"]):
			var car_col: Color = o["color"]
			draw_rect(Rect2(sx-62,GROUND-46,124,34),car_col)
			draw_rect(Rect2(sx-34,GROUND-70,70,30),car_col)
			draw_rect(Rect2(sx-28,GROUND-64,26,20),Color("#aee1ff"))
			draw_rect(Rect2(sx+2,GROUND-64,26,20),Color("#aee1ff"))
			draw_circle(Vector2(sx-34,GROUND-12),13,Color("#22262e"))
			draw_circle(Vector2(sx+34,GROUND-12),13,Color("#22262e"))

func _draw_particles() -> void:
	for p in particles:
		var life := clampf(float(p["life"]) / 0.6, 0.0, 1.0)
		var pos := Vector2(float(p["x"]) - camera_x, float(p["y"]))
		var radius := 2.0 + 4.0 * life
		draw_circle(pos, radius, Color(p["color"]).lerp(Color(1, 1, 1, 0.0), 1.0 - life))

func _draw_player() -> void:
	var inv := float(player["inv"]) > 0.0 and int(float(player["inv"])*10.0)%2 == 0
	if inv: return
	var sx := float(player["x"])-camera_x
	var sy := float(player["y"])
	var moving := absf(float(player["vx"])) > 25.0 and bool(player["on_ground"])
	var swing := sin(float(player["anim"])*14.0) if moving else (0.55 if not bool(player["on_ground"]) else 0.0)
	draw_set_transform(Vector2(sx,sy),0.0,Vector2(float(player["facing"]),1))
	draw_rect(Rect2(-22,-56,20,34),Color("#e8483f"))
	draw_line(Vector2(-6,-24),Vector2(-6+swing*13,-3),Color("#f3c79b"),8)
	draw_line(Vector2(6,-24),Vector2(6-swing*13,-3),Color("#f3c79b"),8)
	draw_rect(Rect2(-11+swing*13,-6,15,8),Color("#2b3a55"))
	draw_rect(Rect2(1-swing*13,-6,15,8),Color("#2b3a55"))
	draw_rect(Rect2(-14,-56,28,20),Color("#ffd166"))
	draw_rect(Rect2(-13,-48,26,30),Color.WHITE)
	draw_circle(Vector2(0,-68),13,Color("#f3c79b"))
	draw_arc(Vector2(0,-68),13.5,PI,TAU,16,Color("#59331a"),7)
	draw_circle(Vector2(4,-67),2.2,Color("#20160e"))
	draw_circle(Vector2(10,-67),2.2,Color("#20160e"))
	draw_line(Vector2(5,-61),Vector2(10,-61),Color("#a4472f"),2)
	draw_set_transform(Vector2.ZERO)

func _draw_hud() -> void:
	draw_rect(Rect2(12,12,250,62),Color(0.05,0.07,0.12,0.55))
	for i in range(5):
		_draw_heart(Vector2(38+i*36,26),15,Color("#ff4d6d") if i < int(player["hp"]) else Color(1,1,1,0.18))
	_draw_text("★ " + str(player["score"]),Vector2(26,62),17,Color("#ffe066"))
	_draw_text("◉ " + str(player["coins"]),Vector2(130,62),17,Color.WHITE)
	draw_rect(Rect2(W-280,12,268,46),Color(0.05,0.07,0.12,0.6))
	_draw_text("NIVEL " + str(level+1) + " / 3",Vector2(W-26,29),15,Color.WHITE,true)
	_draw_text(str(LEVELS[level]["name"]).to_upper(),Vector2(W-26,50),18,Color("#8ecae6"),true)
	draw_rect(Rect2(330,24,300,14),Color(0,0,0,0.35))
	var progress := clampf((float(player["x"])-200.0)/maxf(1.0,_goal()-200.0),0.0,1.0)
	draw_rect(Rect2(332,26,maxf(4.0,296.0*progress),10),Color("#63e6be"))

func _draw_heart(pos: Vector2, size: float, color: Color) -> void:
	var points := PackedVector2Array([
		pos+Vector2(0,5),pos+Vector2(-5,-2),pos+Vector2(-14,0),pos+Vector2(-14,7),
		pos+Vector2(-5,18),pos+Vector2(0,22),pos+Vector2(5,18),pos+Vector2(14,7),
		pos+Vector2(14,0),pos+Vector2(5,-2)
	])
	draw_colored_polygon(points,color)

func _center_text(value: String, y: float, size: int, color: Color) -> void:
	_center_text_at(value,Vector2(W/2.0,y),size,color)

func _center_text_at(value: String, pos: Vector2, size: int, color: Color) -> void:
	if font == null: return
	var width := font.get_string_size(value,HORIZONTAL_ALIGNMENT_LEFT,-1,size).x
	_draw_text(value,Vector2(pos.x-width/2.0,pos.y),size,color)

func _draw_text(value: String, pos: Vector2, size: int, color: Color, right_align: bool = false) -> void:
	if font == null: return
	var p := pos
	if right_align:
		p.x -= font.get_string_size(value,HORIZONTAL_ALIGNMENT_LEFT,-1,size).x
	draw_string(font,p,value,HORIZONTAL_ALIGNMENT_LEFT,-1,size,color)

func _draw_ellipse(center: Vector2, radius: Vector2, color: Color) -> void:
	var points := PackedVector2Array()
	for i in range(24):
		var a := TAU*float(i)/24.0
		points.append(center+Vector2(cos(a)*radius.x,sin(a)*radius.y))
	draw_colored_polygon(points,color)
