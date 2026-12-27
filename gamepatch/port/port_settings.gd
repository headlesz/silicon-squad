extends Node

# Settings added by the native macOS build: vertical sync, a frame rate cap, a frame rate
# counter, hardware ray traced reflections and rendering on a thread of its own. They show up
# in the game's own settings screen and are stored in a file of their own, so the game's
# settings file is not touched. With ray traced reflections on, the player's body shows in
# them (the add-on in player_body.gd does that work); there is no separate option for it.

const SAVE_PATH = "user://port_settings.cfg"

const CAP_MIN = 60
const CAP_MAX = 1000
const CAP_STEP = 10
const CAP_OFF = CAP_MAX + CAP_STEP # slider position one step past the highest cap: no cap

var vsync = true
var fps_cap = 0 # 0: no cap
var show_fps = false
var ray_tracing = false
var ray_tracing_available = false
# Rendering on its own thread is decided when the game starts (the engine reads the choice from
# the same file, section "engine"), so a change here applies from the next start on.
var render_thread = true
var render_thread_running = true
var _render_thread_chosen = false

var _vsync_box = null
var _cap_label = null
var _cap_slider = null
var _fps_box = null
var _rt_box = null
var _thread_box = null
var _reflections_box = null

var _fps_layer = null
var _fps_label = null
var _fps_frames = 0
var _fps_since = 0


func _ready():
	pause_mode = Node.PAUSE_MODE_PROCESS
	# The engine says whether this Mac can ray trace at all.
	if ProjectSettings.has_setting("rendering/quality/reflections/ray_tracing_available"):
		ray_tracing_available = bool(ProjectSettings.get_setting("rendering/quality/reflections/ray_tracing_available"))
	# The engine notes here how it was started.
	render_thread_running = int(ProjectSettings.get_setting("rendering/threads/thread_model")) == 2
	render_thread = render_thread_running
	_load()
	_apply()
	call_deferred("_build_ui")


func _load():
	var cfg = ConfigFile.new()
	if cfg.load(SAVE_PATH) != OK:
		return
	vsync = bool(cfg.get_value("display", "vsync", vsync))
	fps_cap = int(cfg.get_value("display", "fps_cap", fps_cap))
	show_fps = bool(cfg.get_value("display", "show_fps", show_fps))
	ray_tracing = bool(cfg.get_value("rendering", "ray_tracing", ray_tracing))
	if cfg.has_section_key("engine", "render_thread"):
		render_thread = bool(cfg.get_value("engine", "render_thread"))
		_render_thread_chosen = true
	if fps_cap != 0:
		fps_cap = int(clamp(fps_cap, CAP_MIN, CAP_MAX))


func _save():
	var cfg = ConfigFile.new()
	cfg.set_value("display", "vsync", vsync)
	cfg.set_value("display", "fps_cap", fps_cap)
	cfg.set_value("display", "show_fps", show_fps)
	cfg.set_value("rendering", "ray_tracing", ray_tracing)
	if _render_thread_chosen:
		cfg.set_value("engine", "render_thread", render_thread)
	cfg.save(SAVE_PATH)


func _apply():
	OS.vsync_enabled = vsync
	# With vsync the display paces the frames; the cap only applies without it.
	if vsync or fps_cap <= 0:
		Engine.target_fps = 0
	else:
		Engine.target_fps = fps_cap
	ProjectSettings.set_setting("rendering/quality/reflections/ray_traced", ray_tracing and ray_tracing_available)
	# The player's body shows in ray traced reflections whenever they are on; without them its
	# add-on does nothing at all.
	var body = get_node_or_null("/root/PortBody")
	if body != null:
		body.set_enabled(ray_tracing and ray_tracing_available)
	_update_fps_counter()


# Frame rate counter

func _update_fps_counter():
	if show_fps and _fps_layer == null:
		_fps_layer = CanvasLayer.new()
		_fps_layer.layer = 120
		_fps_label = Label.new()
		_fps_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_fps_label.add_color_override("font_color", Color(1, 1, 0.2))
		_fps_label.add_color_override("font_color_shadow", Color(0, 0, 0))
		_fps_label.add_constant_override("shadow_offset_x", 1)
		_fps_label.add_constant_override("shadow_offset_y", 1)
		_fps_label.add_constant_override("shadow_as_outline", 1)
		_fps_label.rect_position = Vector2(8, 6)
		_fps_layer.add_child(_fps_label)
		add_child(_fps_layer)
		_fps_frames = 0
		_fps_since = OS.get_ticks_usec()
		_fps_label.text = ""
	if _fps_layer != null:
		_fps_layer.visible = show_fps
	set_process(show_fps)


func _process(_delta):
	if _fps_label == null:
		return
	_fps_frames += 1
	var now = OS.get_ticks_usec()
	var elapsed = now - _fps_since
	if elapsed >= 250000:
		_fps_label.text = str(int(round(_fps_frames * 1000000.0 / elapsed))) + " FPS"
		_fps_frames = 0
		_fps_since = now
		# Keep the text a readable size at any resolution.
		var s = max(1.0, floor(get_viewport().size.y / 540.0))
		_fps_label.rect_scale = Vector2(s, s)


# Settings screen

func _build_ui():
	var global = get_node_or_null("/root/Global")
	if global == null:
		return
	var menu = global.get("menu")
	if menu == null or not is_instance_valid(menu):
		return
	var display_box = menu.get_node_or_null("Settings/GridContainer/PanelContainer5")
	var lower_box = menu.get_node_or_null("Settings/GridContainer/PanelContainer3/VBoxContainer2")
	if display_box == null or lower_box == null:
		return

	_vsync_box = CheckBox.new()
	_vsync_box.name = "PortVSync"
	_vsync_box.text = "VSync"
	_vsync_box.pressed = vsync
	display_box.add_child(_vsync_box)
	display_box.move_child(_vsync_box, 1) # right under "Full Screen"
	_vsync_box.connect("toggled", self, "_on_vsync_toggled")

	_cap_label = Label.new()
	_cap_label.name = "PortFpsCapLabel"
	lower_box.add_child(_cap_label)

	_cap_slider = HSlider.new()
	_cap_slider.name = "PortFpsCap"
	_cap_slider.min_value = CAP_MIN
	_cap_slider.max_value = CAP_OFF
	_cap_slider.step = CAP_STEP
	_cap_slider.value = CAP_OFF if fps_cap <= 0 else fps_cap
	lower_box.add_child(_cap_slider)
	_cap_slider.connect("value_changed", self, "_on_cap_changed")

	_fps_box = CheckBox.new()
	_fps_box.name = "PortShowFps"
	_fps_box.text = "Show FPS"
	_fps_box.pressed = show_fps
	lower_box.add_child(_fps_box)
	_fps_box.connect("toggled", self, "_on_show_fps_toggled")

	_rt_box = CheckBox.new()
	_rt_box.name = "PortRayTracing"
	_rt_box.text = "Ray Tracing"
	_rt_box.pressed = ray_tracing and ray_tracing_available
	lower_box.add_child(_rt_box)
	_rt_box.connect("toggled", self, "_on_ray_tracing_toggled")

	_thread_box = CheckBox.new()
	_thread_box.name = "PortRenderThread"
	_thread_box.pressed = render_thread
	lower_box.add_child(_thread_box)
	_thread_box.connect("toggled", self, "_on_render_thread_toggled")

	# Ray tracing replaces the game's reflections, so it follows that option.
	_reflections_box = menu.get_node_or_null("Settings/GridContainer/PanelContainer6/VBoxContainer3/Reflections")
	if _reflections_box != null:
		_reflections_box.connect("toggled", self, "_on_reflections_toggled")

	_refresh_ui()


func _refresh_ui():
	if _cap_label == null:
		return
	if fps_cap <= 0:
		_cap_label.text = "FPS Cap: Off"
	else:
		_cap_label.text = "FPS Cap: " + str(fps_cap)
	# The cap does nothing while vsync is on.
	_cap_slider.editable = not vsync
	var dim = 0.35 if vsync else 1.0
	_cap_slider.modulate.a = dim
	_cap_label.modulate.a = dim

	var reflections = true
	if _reflections_box != null:
		reflections = _reflections_box.pressed
	var rt_usable = reflections and ray_tracing_available
	_rt_box.disabled = not rt_usable
	_rt_box.modulate.a = 1.0 if rt_usable else 0.35

	if render_thread == render_thread_running:
		_thread_box.text = "Render Thread"
	else:
		_thread_box.text = "Render Thread (after restart)"


func _on_vsync_toggled(pressed):
	vsync = pressed
	_apply()
	_refresh_ui()
	_save()


func _on_cap_changed(value):
	if value >= CAP_OFF:
		fps_cap = 0
	else:
		fps_cap = int(value)
	_apply()
	_refresh_ui()
	_save()


func _on_show_fps_toggled(pressed):
	show_fps = pressed
	_apply()
	_save()


func _on_ray_tracing_toggled(pressed):
	ray_tracing = pressed
	_apply()
	_refresh_ui()
	_save()


func _on_render_thread_toggled(pressed):
	render_thread = pressed
	_render_thread_chosen = true
	_refresh_ui()
	_save()


func _on_reflections_toggled(_pressed):
	_refresh_ui()
