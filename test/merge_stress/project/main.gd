extends "res://scn_pool.gd"
# Entry point of the merged-draws stress test. See ../README.

var scenarios = []

func _add(name, group):
	scenarios.append([name, group, "scn_" + name])

func register():
	for s in ["static_formats", "static_no_normals_unshaded", "static_no_normals_lit", "static_materials", "static_lights",
			"static_reflection_probe", "static_layers", "static_primitives", "static_transforms", "static_large_coords",
			"static_zfight", "static_cull", "static_transparency", "static_alpha_order", "static_custom_shaders",
			"static_copies", "static_prepass_contact_shadow", "static_viewports", "static_env_effects", "static_lightmap_gi",
			"static_big_surfaces", "static_node_zoo"]:
		_add(s, "static")
	for s in ["mut_move_stop", "mut_move_every_frame", "mut_teleport", "mut_camera_moves", "mut_mirror_flip",
			"mut_material_change", "mut_material_override", "mut_surface_material", "mut_visibility", "mut_free_instance",
			"mut_free_mesh", "mut_swap_mesh", "mut_reparent", "mut_layers", "mut_update_region", "mut_surface_remove_add",
			"mut_rebuild_every_frame", "mut_add_2000", "mut_remove_2000", "mut_skeleton", "mut_blend_shapes",
			"mut_move_light", "mut_light_sweeps", "mut_toggle_while_moving", "mut_window_resize", "mut_debug_draw", "mut_node_zoo"]:
		_add(s, "mutate")
	_add("selftest_detects_change", "selftest")
	_add("dev_resize_grab", "dev")
	_add("design_copy_starvation", "design")
	_add("design_interleaved_layouts", "design")
	_add("hitch_paced_frame_times", "hitch")
	_add("hitchu_unpaced_frame_times", "hitchu")
	_add("pool_budget_turning", "pool")
	_add("pool_budget_churn", "pool")
	_add("big_many_objects", "big")
	_add("long_random", "long")
	_add("zz_final_stats", "final")

func _ready():
	out_dir = OS.get_environment("STRESS_OUT")
	slow_mode = OS.get_environment("STRESS_SLOW") == "1"
	save_all = OS.get_environment("STRESS_SAVE_ALL") == "1"
	xproc = OS.get_environment("STRESS_XPROC")
	xproc_path = OS.get_environment("STRESS_XPROC_FILE")
	if xproc == "verify":
		xproc_load()
	Engine.target_fps = 90
	OS.vsync_enabled = false
	register()
	progress_ms = OS.get_ticks_msec()
	call_deferred("run_all")

func _process(_delta):
	# A scenario that stopped making progress (a script error ends a coroutine without a word).
	if OS.get_ticks_msec() - progress_ms > 150000:
		print("WATCHDOG no progress in scenario ", scn)
		progress_ms = OS.get_ticks_msec()
		get_tree().quit()

func run_all():
	var groups = Array(OS.get_environment("STRESS_GROUPS").split(",", false))
	var re = null
	if OS.get_environment("STRESS_ONLY") != "":
		re = RegEx.new()
		re.compile(OS.get_environment("STRESS_ONLY"))
	yield(frames(3), "completed")
	var vmem0 = VisualServer.get_render_info(VisualServer.INFO_VERTEX_MEM_USED)
	print("SUITE_BEGIN adapter=", VisualServer.get_video_adapter_name(), " thread_model=", ProjectSettings.get_setting("rendering/threads/thread_model"),
			" pool_mb=", ProjectSettings.get_setting("rendering/gles3/merge_draws_pool_mb"), " viewport=", get_viewport().size, " slow=", slow_mode, " two_process_mode=", xproc,
			" image_format=", get_viewport().get_texture().get_data().get_format(), " msaa=", ProjectSettings.get_setting("rendering/quality/filters/msaa"),
			" hdr=", ProjectSettings.get_setting("rendering/quality/depth/hdr"), " depth_prepass_off_for=", ProjectSettings.get_setting("rendering/quality/depth_prepass/disable_for_vendors"),
			" ray_traced=", ProjectSettings.get_setting("rendering/quality/reflections/ray_traced"))
	yield(frames(5), "completed")
	for s in scenarios:
		if groups.size() > 0 and not (s[1] in groups):
			continue
		if re != null and re.search(s[0]) == null:
			continue
		yield(reset_world(), "completed")
		begin_scn(s[0])
		yield(call(s[2]), "completed")
		# Long enough for two census lines of its own (the first one may cover earlier frames).
		var left = 2600 - (OS.get_ticks_msec() - scn_t0)
		if left > 0:
			yield(secs(left / 1000.0), "completed")
		end_scn()
	yield(reset_world(), "completed")
	# Everything is freed now, the cached meshes too: what the renderer says it holds in vertex
	# buffers (the pool pages are counted in it) should be back where it was.
	_lib.clear()
	_b = null
	_aux = {}
	yield(frames(5), "completed")
	var vmem1 = VisualServer.get_render_info(VisualServer.INFO_VERTEX_MEM_USED)
	print("VERTEX_MEM start=", vmem0, " end=", vmem1, " ", "SAME" if vmem0 == vmem1 else "DIFFERENT")
	if xproc == "record":
		xproc_save()
	print("SUITE_DONE scenarios=", total_scn, " not_passed=", total_fail)
	get_tree().quit()
