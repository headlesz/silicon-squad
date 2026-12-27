extends Node

# The player's own body in ray traced reflections (native macOS build).
#
# The game's player scene already carries a whole body: the node "Body_Mesh", an instance of
# a model on the skeleton that the game's human characters share. The player's camera leaves
# its render layer out and the game only ever plays three of its animations on it, so it is
# never seen. With ray traced reflections switched on, this add-on
#   - asks the engine to show that layer in reflections, and to leave out of them the
#     first-person arms and weapon that hang in front of the camera,
#   - animates the body from what the player is doing: standing, walking, running, strafing,
#     backing up, being in the air, crouching, leaning, looking up and down, holding, firing
#     and lowering a weapon. The animations are the game's own, read from the body's model and
#     from the models of its armed characters,
#   - puts the weapon in use into the body's hand.
#
# Nothing here is game logic: there are no physics bodies, shapes, rays, areas, groups, timers
# or input handlers, and no game variable is written. The add-on reads the player's state and
# changes only what the player's camera never draws. Whenever the game does something of its
# own with the body (another camera is looking, the player is dead or disabled, gravity is
# reversed, the body is given another animation than the three the game normally plays on
# it), and whenever ray tracing is off, everything is put back exactly as the game left it;
# with ray tracing off nothing runs at all.
#
# There is no option of its own: the settings add-on (port_settings.gd) calls set_enabled()
# with the state of its "Ray Tracing" box. This script is an autoload named PortBody.

const SETTING_EXTRA = "rendering/quality/reflections/ray_traced_extra_layers"
const SETTING_HIDDEN = "rendering/quality/reflections/ray_traced_hidden_layers"

# Render layers, as bit values. The body is on layer 4 (value 8): the player's camera draws
# every layer but that one. The game itself puts the first-person arms on layer 3 (value 4);
# the rest of the first-person model is on layer 1 and is moved to the otherwise unused
# layer 20 (value 524288) while the body is shown, so that reflections can leave both out.
# Every camera and light of the game treats layer 20 like layer 1.
const BODY_LAYERS = 8
const VIEW_LAYER = 524288
const GAME_ARM_LAYER = 4

# Where the game keeps the camera rig above the player's origin (its player manager script).
const RIG_REST = Vector3(0, 1.481, 0)

const BONES = ["abdomen", "chest", "head",
		"right_collar", "right_upper_arm", "right_lower_arm", "right_hand", "right_fingers", "right_thumb",
		"left_collar", "left_upper_arm", "left_lower_arm", "left_hand", "left_fingers", "left_thumb",
		"right_hip", "right_thigh", "right_calf", "right_foot",
		"left_hip", "left_thigh", "left_calf", "left_foot"]
# Two animation players share the skeleton: one has the trunk and the legs, one the arms.
const LOWER = ["abdomen", "chest", "head",
		"right_hip", "right_thigh", "right_calf", "right_foot",
		"left_hip", "left_thigh", "left_calf", "left_foot"]
const UPPER = ["right_collar", "right_upper_arm", "right_lower_arm", "right_hand", "right_fingers", "right_thumb",
		"left_collar", "left_upper_arm", "left_lower_arm", "left_hand", "left_fingers", "left_thumb"]

# The models the animations come from. All of them are on the body's skeleton (same bones, same
# bind pose) but each was exported with a rest pose of its own, so every key is moved over to
# the body's rest pose when the library is built (see _convert()).
const SRC_BODY = "res://Imported_Mesh/intro_guy.glb"
const SRC_RIFLE = "res://Imported_Mesh/Enemy_Grunt.glb"
const SRC_LONG = "res://Imported_Mesh/Enemy_Cop_Shotgun.glb"
const SRC_PISTOL = "res://Imported_Mesh/Enemy_Cop_Revolver.glb"
const SRC_PISTOL2 = "res://Imported_Mesh/Enemy_Security.glb"
const SRC_GUNS = "res://Entities/Objects/real_weapon_pickup.tscn"

# The weapon in use is shown in the body's hand. false: the hands hold nothing (see the README
# on what one more mesh in the scene can do to a few unstable pixels of a level).
const WEAPON_IN_HAND = true

# Ways of holding a weapon (animations of the arms).
const HOLD_RIFLE = "hold_rifle"
const HOLD_LONG = "hold_long"
const HOLD_PISTOL = "hold_pistol"
const HOLD_PISTOL2 = "hold_pistol2"
# Which one goes with each of the game's weapon numbers.
const HOLDS = [HOLD_PISTOL2, HOLD_RIFLE, HOLD_PISTOL, HOLD_PISTOL, HOLD_LONG, HOLD_RIFLE, HOLD_LONG, HOLD_LONG,
		HOLD_RIFLE, HOLD_PISTOL, HOLD_RIFLE, HOLD_LONG, HOLD_LONG, HOLD_LONG, HOLD_RIFLE, HOLD_RIFLE,
		HOLD_RIFLE, HOLD_PISTOL, HOLD_PISTOL, HOLD_LONG, HOLD_PISTOL2, HOLD_LONG, HOLD_PISTOL2, HOLD_PISTOL,
		HOLD_RIFLE, HOLD_LONG, HOLD_PISTOL, HOLD_RIFLE, HOLD_RIFLE]
# The weapon models the game shows for weapons lying in the world, in the order of its weapon
# numbers (node names of SRC_GUNS, from the game's pickup script).
const GUN_NODES = ["Pistol_Mesh", "SMG_Mesh", "Tranq_Mesh", "Baton_Mesh", "Shotgun_Mesh", "RL_Mesh", "Sniper_Mesh",
		"AR_Mesh", "S_SMG_Mesh", "Nambu_Mesh", "Gas_Mesh", "MG3_Mesh", "Autoshotgun_Mesh", "Mauser_Mesh", "Bore_Mesh",
		"MKR_Mesh", "Rad_Mesh", "Flashlight_Mesh", "Zippy_Mesh", "AN94_Mesh", "VAG72_Mesh", "Steyr_Mesh", "DNA_Mesh",
		"Rod_Mesh", "FT_Mesh", "SKS_Mesh", "Nailer_Mesh", "SHOCK_Mesh", "Light_Mesh"]
# Where a weapon model sits in front of the right wrist for each way of holding it, in the
# body's own space (x: its right, y: up, z: back). The game's armed characters carry theirs
# upright and pointing straight ahead; these are their offsets.
const GUN_OFFSET = {
	HOLD_RIFLE: Vector3(-0.045, 0.095, -0.175),
	HOLD_LONG: Vector3(-0.065, 0.02, -0.15),
	HOLD_PISTOL: Vector3(-0.07, 0.045, -0.21),
	HOLD_PISTOL2: Vector3(-0.075, 0.035, -0.15),
}

# Crouching. The game shrinks the player's box and lets it drop, which takes the player's
# origin this far below where it is when standing; the camera comes down a little more.
const CROUCH_SINK = 0.489
const CROUCH_HEAD_DROP = 0.2
const CROUCH_LEAN_ABDOMEN = 0.30
const CROUCH_LEAN_CHEST = 0.38
const CROUCH_HEAD_BACK = 0.5
const CROUCH_STEP_LIFT = 0.3
const CROUCH_STRIDE = 0.75
# The corners of a foot's sole in the space of its bone, which runs from the ankle to the toes
# (measured on the body's model; the two feet mirror each other).
const FOOT_SOLE = [Vector3(0.06, -0.024, -0.052), Vector3(-0.06, -0.024, -0.052),
		Vector3(0.035, 0.274, -0.041), Vector3(-0.035, 0.274, -0.041)]

# How the look direction (camera pitch) is shared out along the spine.
const PITCH_ABDOMEN_DOWN = 0.22
const PITCH_CHEST_DOWN = 0.30
const PITCH_ABDOMEN_UP = 0.12
const PITCH_CHEST_UP = 0.20

# Times, in seconds.
const BLEND_MOVE = 0.16
const BLEND_STOP = 0.22
const BLEND_AIR = 0.11
const BLEND_CROUCH = 0.09
const BLEND_ARMS = 0.2
const STATIC_LENGTH = 0.4 # a pose "animation" lasts this long: longer than any blend into it
const AIR_DELAY = 0.09
const ARM_TIME = 0.2
const RECOIL_TIME = 0.085
const SMOOTH_TIME = 0.055
const RELEASE_TIME = 0.03 # the body closes in on the camera rig's place again after a crouch or a stand-up

const WALK_SPEED = 2.1 # metres per second the walk cycle covers at normal speed
const RUN_SPEED = 5.5
const RUN_ABOVE = 4.3
const WALK_BELOW = 3.5

var _enabled = false
var _global = null
var _tree = null

# The animation library (built once, shared by every level).
var _lib_ready = false
var _rest = {} # bone name -> rest pose of the body's skeleton
var _lower_lib = {} # animation name -> Animation, trunk and legs
var _upper_lib = {} # arms
var _lengths = {} # animation name -> length of a cycle (0 for a pose)
var _axis = {} # bone name -> axis to turn it around for looking up and down, in its rest frame
var _gun_xf = {} # way of holding -> where the weapon model sits in the right hand
var _gun_bounds = {} # way of holding -> the bounds the weapon model is given (see _build_library())
var _guns = [] # weapon number -> [mesh, material] or null
var _skel_path = "Armature/Skeleton"
# How far the lower ankle has come up when the legs are 0/8 .. 8/8 of the way from standing to
# crouching (see _process()): standing ready with a weapon, and standing without one.
var _raise_gun = PoolRealArray()
var _raise_plain = PoolRealArray()

# The player this is attached to.
var _pid = 0
var _rejected = 0
var _player = null
var _body = null
var _skel = null
var _stock = null
var _rig = null
var _rot = null
var _view = null
var _weapon = null
var _lower = null
var _upper = null
var _hand = null
var _gun = null
var _view_nodes = []
var _view_layers = []
var _skin_nodes = [] # parts of the body whose material reflections cannot show: [mesh instance, surface, stand-in]
var _cloak_nodes = [] # the body's own meshes, hidden while the game draws the player see-through
var _body_base = Transform()
var _base_origin = Vector3.ZERO
var _full = {} # the game's animations of the body that move every bone
var _snapshot = []
var _stock_was_active = true
var _reflections = false
var _saved_extra = 0 # the two engine settings as they were before the body was taken
var _saved_hidden = 0

var _i_abdomen = -1
var _i_chest = -1
var _i_head = -1
var _i_rcollar = -1
var _i_lcollar = -1
var _ax_abdomen = Vector3.RIGHT
var _ax_chest = Vector3.RIGHT
var _ax_head = Vector3.RIGHT
var _ax_rcollar = Vector3.RIGHT
var _ax_lcollar = Vector3.RIGHT

# State while the body is ours.
var _active = false
var _tick = -1
var _asked_full = "" # the last animation the game asked for that moves every bone
var _foreign = false # the game is playing something else on the body than its usual three animations
var _lower_name = ""
var _lower_dir = 1.0
var _upper_name = ""
var _rate = 1.0
var _synced = false
var _move = 0
var _running = false
var _air_time = 0.0
var _gun_id = -1
var _mag = -1
var _armed = 0.0
var _armed_to = 0.0
var _crouch = 0.0 # how far the legs have blended from standing (0) to crouching (1)
var _crouch_to = 0.0
var _crouch_step = 0.0 # how far the legs' animation player moves its blends on in the next frame
var _cb_w = [] # the blends it is doing between standing and crouching: what is left of each (1 .. 0), newest last
var _cb_v = [] # and what each blends out of: standing (0) or crouching (1)
var _cb_fresh = false # the newest one was asked for in the frame before: it starts now
var _raise_tab = null # _raise_gun or _raise_plain
var _hold = false # the legs are folding or stretching: the body's height goes with them, not with the rig
var _hold_lag = 0.0 # how high above the player's origin the rig carried the body before that
var _corr = 0.0 # how far the body is away from the rig's place, upwards
var _tipped = false
var _recoil = 0.0
var _tilt = 0.0
var _tilt_to = 0.0
var _lean = 0.0
var _lean_to = 0.0
var _pitch = 0.0
var _lag = Vector3.ZERO
var _w_abdomen = 0.0
var _w_chest = 0.0
var _w_head = 0.0
var _w_arms = 0.0
var _force = true


func _ready():
	pause_mode = Node.PAUSE_MODE_PROCESS
	# After the game's own nodes: the camera rig has been moved for this frame by then.
	process_priority = 100
	set_process(_enabled)


# Called by the settings add-on: on means reflections are ray traced.
func set_enabled(on):
	on = bool(on)
	if on == _enabled:
		return
	_enabled = on
	if on:
		# the animation library is built once, here, so that no level has to wait for it
		call_deferred("_prepare")
	else:
		_detach()
	set_process(on)


func _prepare():
	if _enabled and not _lib_ready:
		var body = _read_model(SRC_BODY)
		if body != null:
			_build_library(body["rest"])


func _process(delta):
	if _global == null:
		_global = get_node_or_null("/root/Global")
		_tree = get_tree()
		if _global == null or not ("player" in _global):
			_global = null
			set_process(false)
			return
	var p = _global.player
	if not is_instance_valid(p):
		if _pid != 0:
			_forget()
		return
	# The player is known by its instance id: a reference to a freed object cannot be trusted
	# (its memory may be another object's by now), an id is never used twice.
	var id = p.get_instance_id()
	if id != _pid:
		if _pid != 0:
			_detach()
		if id == _rejected or not _attach(p, id):
			return

	# Is the body ours right now? Not when the game shows or uses it in its own way.
	if _foreign:
		# it was given something else to play than standing, running and jumping: look again
		# at every tick of the game whether that is over
		var now = Engine.get_physics_frames()
		if now != _tick:
			_tick = now
			var asked = _stock.assigned_animation
			_foreign = not (asked == "Idle" or asked == "Run" or asked == "Jump" or asked == "")
	var ours = _reflections and not _foreign and not p.dead and not p.disabled and _view.current and p.max_gravity > 0
	if ours != _active:
		if not ours:
			_give_back()
		else:
			var playing = _stock.assigned_animation
			if playing == "Idle" or playing == "Run" or playing == "Jump" or playing == "":
				_take()
			else:
				_foreign = true
	# While the game is paused nothing moves; a body taken during the pause (ray tracing was
	# switched on in the settings screen) is posed and placed once.
	if not _active or (_tree.paused and not _force):
		return

	# Crouching, part one: how far the legs have blended by now. Their animation player blends
	# out of every pose it was in when it was asked for the next one, each over BLEND_CROUCH
	# (times its speed), the newest first. It starts a blend in the frame after it was asked to
	# and moves all of them on by the time the frame before took. This follows it frame by frame.
	var posed = _force
	var placed = _force
	if not _cb_w.empty():
		var i = _cb_w.size() - 1
		if _cb_fresh:
			_cb_fresh = false
			i -= 1
		while i >= 0:
			var w = _cb_w[i] - _crouch_step
			if w < 0.0:
				_cb_w.remove(i)
				_cb_v.remove(i)
			else:
				_cb_w[i] = w
			i -= 1
		var f = _crouch_to
		i = _cb_w.size() - 1
		while i >= 0:
			f += (_cb_v[i] - f) * _cb_w[i]
			i -= 1
		_crouch = f
		_crouch_step = delta * _rate / BLEND_CROUCH
		posed = true
		placed = true

	# What the game decides thirty times a second.
	var tick = Engine.get_physics_frames()
	if tick != _tick:
		_update_state(p, (tick - _tick) / float(Engine.iterations_per_second) if _tick >= 0 else 0.0)
		_tick = tick

	# What changes every frame: things gliding to their targets, the camera, the look direction.
	if _armed != _armed_to:
		_armed = move_toward(_armed, _armed_to, delta / ARM_TIME)
		posed = true
	if _recoil > 0.0:
		_recoil *= exp(-delta / RECOIL_TIME)
		if _recoil < 0.002:
			_recoil = 0.0
		posed = true
	if _tilt != _tilt_to:
		_tilt += (_tilt_to - _tilt) * (1.0 - exp(-delta / SMOOTH_TIME))
		if abs(_tilt_to - _tilt) < 0.002:
			_tilt = _tilt_to
		posed = true
	var pitch = _rot.rotation.x
	if posed or pitch != _pitch:
		_pitch = pitch
		_pose_spine()

	if _lean != _lean_to:
		_lean += (_lean_to - _lean) * (1.0 - exp(-delta / SMOOTH_TIME))
		if abs(_lean_to - _lean) < 0.001:
			_lean = _lean_to
		placed = true
	# The body rides with the camera rig, which the game moves smoothly, not with the physics
	# body, which jumps thirty times a second.
	var lag = Vector3.ZERO
	if _rig != null:
		lag = p.to_local(_rig.global_translation) - RIG_REST
	# Crouching, part two. The game moves the player's origin by the height of the crouch in
	# one go and the camera rig follows that in a few hundredths of a second, while the legs
	# take their own time to fold or stretch. Until they have, the body's height above the
	# player's origin goes by the legs, so that the feet stay on the ground; after that it
	# closes in on the rig's place again.
	var corr = 0.0
	if _hold:
		corr = _hold_lag + CROUCH_SINK * _crouch_to - _raised() - lag.y
		if _cb_w.empty():
			_hold = false
	elif _corr != 0.0:
		corr = _corr * exp(-delta / RELEASE_TIME)
		if abs(corr) < 0.0005:
			corr = 0.0
	if corr != _corr:
		_corr = corr
		placed = true
	if placed or lag != _lag:
		_lag = lag
		_place_body()
	_force = false


# ---------------------------------------------------------------------------------------------
# The player

func _attach(p, id) -> bool:
	# Only the game's real player has all of this (cutscenes put a stand-in into Global.player).
	var stock = p.get("body_mesh")
	var rot = p.get("rotation_helper")
	var view = p.get("player_view")
	var weapon = p.get("weapon")
	if not (p is KinematicBody) or not (stock is AnimationPlayer):
		_rejected = id
		return false
	if not (rot is Spatial) or not (view is Camera) or not (weapon is Spatial):
		return false # the player is not ready yet
	# everything that is read from it later on
	if not (p.get("player_velocity") is Vector3) or p.get("crouch_flag") == null or p.get("dead") == null or p.get("disabled") == null or p.get("max_gravity") == null or p.get("water") == null or p.get("ladder") == null or not (weapon.get("magazine_ammo") is Array):
		_rejected = id
		return false
	var body = stock.get_parent()
	var skel = null
	if body is Spatial:
		skel = body.get_node_or_null(_skel_path)
	if not (skel is Skeleton):
		_rejected = id
		return false
	var rest = {}
	for b in BONES:
		var i = skel.find_bone(b)
		if i < 0:
			_rejected = id
			return false
		rest[b] = skel.get_bone_rest(i)
	if not _lib_ready or not _same_rest(rest):
		_build_library(rest)
	if not _lib_ready:
		_rejected = id
		return false

	_pid = id
	_player = p
	_body = body
	_skel = skel
	_stock = stock
	_rot = rot
	_view = view
	_weapon = weapon
	_rig = rot.get_parent()
	if _rig == p or not (_rig is Spatial):
		_rig = null
	_body_base = body.transform
	_base_origin = _body_base.origin
	_i_abdomen = skel.find_bone("abdomen")
	_i_chest = skel.find_bone("chest")
	_i_head = skel.find_bone("head")
	_i_rcollar = skel.find_bone("right_collar")
	_i_lcollar = skel.find_bone("left_collar")
	_ax_abdomen = _axis["abdomen"]
	_ax_chest = _axis["chest"]
	_ax_head = _axis["head"]
	_ax_rcollar = _axis["right_collar"]
	_ax_lcollar = _axis["left_collar"]

	# Which of the body's own animations move every bone (see _give_back()).
	_full = {}
	for an in stock.get_animation_list():
		var a = stock.get_animation(an)
		var seen = {}
		for t in range(a.get_track_count()):
			var path = a.track_get_path(t)
			if path.get_subname_count() == 1:
				seen[path.get_subname(0)] = true
		_full[an] = seen.size() >= skel.get_bone_count()

	# The first-person model: everything drawn under the weapon's model, the kicking leg, the
	# other pair of arms, and what hangs on the camera itself.
	_view_nodes = []
	_view_layers = []
	for path in ["Player_Weapon", "Player_Leg", "orbarms"]:
		var n = weapon.get_node_or_null(path)
		if n != null:
			_collect_view(n)
	for c in view.get_children():
		_collect_view(c)

	# Reflections show what is drawn solid. The body's head is drawn by the second pass of a
	# material whose first pass is see-through, and its glasses are blended on top; both get the
	# solid material that looks the same while the body is shown.
	_skin_nodes = []
	_collect_skin(body)
	# The game can draw the first-person arms see-through. The body is then left out as well, and
	# only the weapon shows in reflections, as it does in the first-person view.
	_cloak_nodes = []
	var arm = weapon.get("right_arm_mesh")
	if arm is MeshInstance and arm.material_override is SpatialMaterial and arm.material_override.flags_transparent:
		_collect_cloak(body)

	# Reflections are ray traced only where the level's environment has reflections on.
	_reflections = false
	var world = p.get_world()
	if world != null:
		var env = world.environment
		if env == null:
			env = world.fallback_environment
		_reflections = env != null and env.ss_reflections_enabled
	_active = false
	_foreign = false
	return true


func _same_rest(rest) -> bool:
	for b in BONES:
		if not _rest.has(b) or not _rest[b].is_equal_approx(rest[b]):
			return false
	return true


func _collect_view(n):
	if n.is_queued_for_deletion():
		return # the game frees the pair of arms it does not use
	if n is GeometryInstance:
		_view_nodes.append(n)
		_view_layers.append(n.layers)
	for c in n.get_children():
		_collect_view(c)


func _collect_skin(n):
	if n is MeshInstance and (n.layers & BODY_LAYERS) != 0 and n.material_override == null and n.mesh != null:
		for s in range(n.mesh.get_surface_count()):
			if n.get_surface_material(s) != null:
				continue
			var mat = n.mesh.surface_get_material(s)
			if not (mat is SpatialMaterial):
				continue
			if mat.flags_transparent and mat.albedo_color.a < 0.01 and mat.next_pass != null:
				_skin_nodes.append([n, s, mat.next_pass])
			elif not mat.flags_transparent and mat.params_blend_mode != SpatialMaterial.BLEND_MODE_MIX:
				var solid = mat.duplicate()
				solid.params_blend_mode = SpatialMaterial.BLEND_MODE_MIX
				_skin_nodes.append([n, s, solid])
	for c in n.get_children():
		_collect_skin(c)


func _collect_cloak(n):
	if n is MeshInstance and (n.layers & BODY_LAYERS) != 0 and n.visible:
		_cloak_nodes.append(n)
	for c in n.get_children():
		_collect_cloak(c)


# The level is gone, and the player with it: nothing is left to put back.
func _forget():
	_pid = 0
	_player = null
	_body = null
	_skel = null
	_stock = null
	_rig = null
	_rot = null
	_view = null
	_weapon = null
	_lower = null
	_upper = null
	_hand = null
	_gun = null
	_view_nodes = []
	_view_layers = []
	_skin_nodes = []
	_cloak_nodes = []
	if _active:
		_active = false
		ProjectSettings.set_setting(SETTING_EXTRA, _saved_extra)
		ProjectSettings.set_setting(SETTING_HIDDEN, _saved_hidden)


# Leaves the player as the game made it.
func _detach():
	if _pid == 0:
		return
	if _active and instance_from_id(_pid) != null:
		_give_back()
	_forget()


# ---------------------------------------------------------------------------------------------
# Taking the body over and giving it back

func _take():
	_active = true
	# Our own nodes: two animation players next to the game's, and the weapon in the right hand.
	_lower = _make_player("PortBodyLower", _lower_lib)
	_upper = _make_player("PortBodyUpper", _upper_lib)
	_hand = BoneAttachment.new()
	_hand.name = "PortBodyHand"
	_skel.add_child(_hand)
	_hand.bone_name = "right_hand"
	_gun = MeshInstance.new()
	_gun.name = "Weapon"
	_gun.layers = BODY_LAYERS
	_gun.cast_shadow = GeometryInstance.SHADOW_CASTING_SETTING_OFF
	_gun.visible = false
	_hand.add_child(_gun)
	# The bones as the game's animation player left them.
	_snapshot = []
	for i in range(_skel.get_bone_count()):
		_snapshot.append(_skel.get_bone_pose(i))
	_asked_full = ""
	# It keeps taking the game's play() calls, but no longer moves the bones.
	_stock_was_active = _stock.playback_active
	_stock.playback_active = false
	for i in range(_view_nodes.size()):
		var n = _view_nodes[i]
		if is_instance_valid(n) and (_view_layers[i] & 1) != 0:
			n.layers = (_view_layers[i] & ~1) | VIEW_LAYER
	for e in _skin_nodes:
		if is_instance_valid(e[0]):
			e[0].set_surface_material(e[1], e[2])
	for n in _cloak_nodes:
		if is_instance_valid(n):
			n.visible = false
	_saved_extra = int(ProjectSettings.get_setting(SETTING_EXTRA)) if ProjectSettings.has_setting(SETTING_EXTRA) else 0
	_saved_hidden = int(ProjectSettings.get_setting(SETTING_HIDDEN)) if ProjectSettings.has_setting(SETTING_HIDDEN) else 0
	ProjectSettings.set_setting(SETTING_EXTRA, BODY_LAYERS)
	ProjectSettings.set_setting(SETTING_HIDDEN, VIEW_LAYER | GAME_ARM_LAYER)

	_tick = -1
	_lower_name = ""
	_upper_name = ""
	_lower_dir = 1.0
	_rate = 1.0
	_synced = false
	_move = 0
	_running = false
	_air_time = 0.0
	_gun_id = -1
	_mag = -1
	_recoil = 0.0
	_crouch_to = 1.0 if _player.crouch_flag else 0.0
	_crouch = _crouch_to
	_crouch_step = 0.0
	_cb_w = []
	_cb_v = []
	_cb_fresh = false
	_raise_tab = _raise_gun
	_hold = false
	_hold_lag = 0.0
	_corr = 0.0
	_tipped = false
	_armed_to = 1.0 if (_weapon.current_weapon != null and _weapon.visible) else 0.0
	_armed = _armed_to
	_tilt_to = 0.0
	_tilt = 0.0
	_lean_to = _rot.translation.x
	_lean = _lean_to
	_lag = Vector3.ZERO
	_w_abdomen = 0.0
	_w_chest = 0.0
	_w_head = 0.0
	_w_arms = 0.0
	_force = true


func _make_player(node_name, lib):
	var ap = AnimationPlayer.new()
	ap.name = node_name
	for an in lib:
		ap.add_animation(an, lib[an])
	_body.add_child(ap)
	return ap


func _give_back():
	_active = false
	for n in [_lower, _upper, _hand]:
		if is_instance_valid(n):
			n.get_parent().remove_child(n)
			n.queue_free()
	_lower = null
	_upper = null
	_hand = null
	_gun = null
	var none = Transform()
	_skel.set_bone_custom_pose(_i_abdomen, none)
	_skel.set_bone_custom_pose(_i_chest, none)
	_skel.set_bone_custom_pose(_i_head, none)
	_skel.set_bone_custom_pose(_i_rcollar, none)
	_skel.set_bone_custom_pose(_i_lcollar, none)
	_body.transform = _body_base
	for i in range(_view_nodes.size()):
		var n = _view_nodes[i]
		if is_instance_valid(n) and n.layers == ((_view_layers[i] & ~1) | VIEW_LAYER):
			n.layers = _view_layers[i]
	for e in _skin_nodes:
		if is_instance_valid(e[0]) and e[0].get_surface_material(e[1]) == e[2]:
			e[0].set_surface_material(e[1], null)
	for n in _cloak_nodes:
		if is_instance_valid(n):
			n.visible = true
	ProjectSettings.set_setting(SETTING_EXTRA, _saved_extra)
	ProjectSettings.set_setting(SETTING_HIDDEN, _saved_hidden)

	# The bones, as the game's animation player would have them by now. It was sent the game's
	# play() calls all along, so it knows which animation is due. One of them leaves some bones
	# alone; those keep the pose of the last animation that had them all, or what they were
	# when the body was taken.
	for i in range(_snapshot.size()):
		_skel.set_bone_pose(i, _snapshot[i])
	_stock.playback_active = _stock_was_active
	var due = _stock.assigned_animation
	if due != "":
		if _asked_full != "" and due != _asked_full and not _full.get(due, false):
			_stock.play(_asked_full)
			_stock.advance(0.0)
			_stock.play(due)
		_stock.advance(0.0)


# ---------------------------------------------------------------------------------------------
# Thirty times a second: what is the player doing?

func _update_state(p, dt):
	# Keep track of what the game asks of the body (see _give_back()). Anything but its usual
	# three animations means that it has a use of its own for the body: hands off.
	var asked = _stock.assigned_animation
	if not (asked == "Idle" or asked == "Run" or asked == "Jump" or asked == ""):
		_foreign = true
		return
	if _full.get(asked, false):
		_asked_full = asked

	var w = _weapon
	var cw = w.current_weapon
	var armed = cw != null and w.visible
	var hold = ""
	if armed:
		hold = HOLDS[cw] if (cw >= 0 and cw < HOLDS.size()) else HOLD_RIFLE
	var crouch = p.crouch_flag

	# Speed along the player's own axes (z: ahead, x: to the left).
	var basis = p.global_transform.basis
	var vel = p.player_velocity
	var vx = basis.x.normalized().dot(vel)
	var vz = basis.z.normalized().dot(vel)
	var speed = sqrt(vx * vx + vz * vz)
	var move = 0
	if speed > (0.5 if _move != 0 else 1.0):
		# stay with the current kind of step unless the other direction clearly wins
		if abs(vx) > abs(vz) * (0.8 if _move >= 3 else 1.25):
			move = 3 if vx > 0.0 else 4
		else:
			move = 1 if vz > 0.0 else 2
	_move = move

	var on_floor = p.is_on_floor()
	if on_floor or p.water or p.ladder:
		_air_time = 0.0
	else:
		_air_time += dt
	var in_air = _air_time > AIR_DELAY

	var lower = ""
	var dir = 1.0
	var rate = 1.0
	if crouch:
		if move == 0:
			lower = "c_idle_gun" if armed else "c_idle"
		elif move == 3:
			lower = "c_left"
			rate = clamp(speed / RUN_SPEED, 0.8, 1.5)
		elif move == 4:
			lower = "c_right"
			rate = clamp(speed / RUN_SPEED, 0.8, 1.5)
		else:
			lower = "c_walk_gun" if armed else "c_walk"
			dir = 1.0 if move == 1 else -1.0
			rate = clamp(speed / WALK_SPEED, 0.6, 2.2)
	elif in_air:
		lower = "air"
	elif move == 0:
		lower = "idle_gun" if armed else "idle"
	elif move == 1:
		if speed > RUN_ABOVE:
			_running = true
		elif speed < WALK_BELOW:
			_running = false
		if _running:
			lower = "run"
			rate = clamp(speed / RUN_SPEED, 0.85, 1.6)
		else:
			lower = "walk_gun" if armed else "walk"
			rate = clamp(speed / WALK_SPEED, 0.7, 2.0)
	elif move == 2:
		lower = "walk_gun" if armed else "walk"
		dir = -1.0
		rate = clamp(speed / WALK_SPEED, 0.7, 2.4)
	elif move == 3:
		lower = "left"
		rate = clamp(speed / RUN_SPEED, 0.85, 1.6)
	else:
		lower = "right"
		rate = clamp(speed / RUN_SPEED, 0.85, 1.6)

	var upper = hold
	var synced = false
	if not armed:
		if lower == "walk" or lower == "c_walk":
			upper = "arms_walk"
			synced = true
		elif lower == "air":
			upper = "arms_air"
		elif lower == "idle" or lower == "c_idle" or lower == "c_idle_gun" or lower == "idle_gun":
			upper = "arms_idle"
		else:
			upper = "arms_run"
			synced = true

	var first = _lower_name == ""
	if lower != _lower_name or dir != _lower_dir:
		var blend = BLEND_MOVE
		if first:
			blend = 0.0
		elif (lower.begins_with("c_")) != (_lower_name.begins_with("c_")):
			blend = BLEND_CROUCH
		elif lower == "air" or _lower_name == "air":
			blend = BLEND_AIR
		elif _lengths[lower] == 0.0:
			blend = BLEND_STOP
		# carry the step over from one cycle to the next
		var phase = 0.0
		if not first and _lengths[_lower_name] > 0.0 and _lengths[lower] > 0.0:
			phase = _lower.current_animation_position / _lengths[_lower_name]
		_lower.play(lower, blend, dir)
		if phase > 0.0:
			_lower.seek(phase * _lengths[lower])
		if first:
			_lower.advance(0.0) # in place before the first picture
		_lower_name = lower
		_lower_dir = dir
		if synced and upper == _upper_name:
			_upper_name = "" # start the arms again, in step with the legs
	if _lengths[lower] == 0.0:
		rate = 1.0
	if abs(rate - _rate) > 0.04 or (rate == 1.0 and _rate != 1.0):
		_rate = rate
		_lower.playback_speed = rate
		_upper.playback_speed = rate if synced else 1.0
	if upper != _upper_name or synced != _synced:
		var blend2 = 0.0 if first else BLEND_ARMS
		_upper.playback_speed = _rate if synced else 1.0
		_upper.play(upper, blend2, dir if synced else 1.0)
		if synced and _lengths[upper] > 0.0 and _lengths[lower] > 0.0:
			_upper.seek(_lower.current_animation_position / _lengths[lower] * _lengths[upper])
		if first:
			_upper.advance(0.0)
		_upper_name = upper
		_synced = synced

	# The weapon in the hand.
	var gun_id = cw if armed else -1
	if gun_id != _gun_id:
		_gun_id = gun_id
		_mag = -1
		var shown = false
		if WEAPON_IN_HAND and gun_id >= 0 and gun_id < _guns.size() and _guns[gun_id] != null:
			var g = _guns[gun_id]
			_gun.mesh = g[0]
			_gun.material_override = g[1]
			_gun.transform = _gun_xf[hold]
			_gun.set_custom_aabb(_gun_bounds[hold])
			shown = true
		_gun.visible = shown
	# A shot: the magazine has one less.
	if armed:
		var mags = w.magazine_ammo
		if cw >= 0 and cw < mags.size():
			var mag = mags[cw]
			if _mag >= 0 and mag < _mag:
				_recoil = min(_recoil + 0.07, 0.2)
			_mag = mag
		# the weapon dips while it is being reloaded
		_tilt_to = clamp(w.rotation.x, 0.0, 1.0)
	else:
		_tilt_to = 0.0
	_armed_to = 1.0 if armed else 0.0
	var crouch_to = 1.0 if crouch else 0.0
	if crouch_to != _crouch_to:
		# On the ground the game has just moved the player's origin by the height of the crouch
		# (down onto the ground, or up again). From here until the legs have followed, the body
		# keeps the height it has in the picture and goes down or up with the legs (see
		# _process()): what it had before this, less what the legs have done so far.
		if on_floor:
			if not _hold:
				_hold_lag = _lag.y + _corr - (CROUCH_SINK * _crouch_to - _raised())
				_hold = true
		else:
			_hold = false
		_cb_w.append(1.0)
		_cb_v.append(_crouch_to)
		_cb_fresh = true
		if _cb_w.size() > 6:
			_cb_w.remove(0)
			_cb_v.remove(0)
		_crouch_to = crouch_to
		_raise_tab = _raise_gun if armed else _raise_plain
	elif _hold and not on_floor:
		_hold = false # in the air the body stays with the rig
	_lean_to = _rot.translation.x


# ---------------------------------------------------------------------------------------------
# Every frame something changed

# Looking up and down bends the spine and the neck, and takes the weapon along.
func _pose_spine():
	var th = _pitch # more than 0: looking down
	var abdomen = th * (PITCH_ABDOMEN_DOWN if th > 0.0 else PITCH_ABDOMEN_UP)
	var chest = th * (PITCH_CHEST_DOWN if th > 0.0 else PITCH_CHEST_UP)
	var head = th - abdomen - chest
	# The arms: aim where the player looks, stay level when the trunk leans forward in a
	# crouch, dip while the weapon is lowered, jump on a shot.
	var arms = (head + _tilt * 0.8) * _armed - (CROUCH_LEAN_ABDOMEN + CROUCH_LEAN_CHEST) * _crouch - _recoil
	if abdomen != _w_abdomen or _force:
		_w_abdomen = abdomen
		_skel.set_bone_custom_pose(_i_abdomen, Transform(Basis(_ax_abdomen, -abdomen), Vector3.ZERO))
	if chest != _w_chest or _force:
		_w_chest = chest
		_skel.set_bone_custom_pose(_i_chest, Transform(Basis(_ax_chest, -chest), Vector3.ZERO))
	if head != _w_head or _force:
		_w_head = head
		_skel.set_bone_custom_pose(_i_head, Transform(Basis(_ax_head, -head), Vector3.ZERO))
	if arms != _w_arms or _force:
		_w_arms = arms
		_skel.set_bone_custom_pose(_i_rcollar, Transform(Basis(_ax_rcollar, -arms), Vector3.ZERO))
		_skel.set_bone_custom_pose(_i_lcollar, Transform(Basis(_ax_lcollar, -arms), Vector3.ZERO))


# How far the legs' blend between standing and crouching has lifted the feet by now.
func _raised() -> float:
	var x = _crouch * 8.0
	var i = int(x)
	if i >= 8:
		return CROUCH_SINK
	return _raise_tab[i] + (_raise_tab[i + 1] - _raise_tab[i]) * (x - i)


# The body follows the camera rig; leaning tips it over sideways around the feet.
func _place_body():
	if _lean == 0.0:
		var at = _base_origin + _lag
		at.y += _corr
		if _tipped:
			_tipped = false
			_body.transform = Transform(_body_base.basis, at)
		else:
			_body.translation = at
		return
	_tipped = true
	var tip = Basis(Vector3(0, 0, 1), -0.4 * _lean)
	var feet = Vector3(0, CROUCH_SINK * _crouch, 0)
	_body.transform = Transform(tip * _body_base.basis, feet + tip.xform(_base_origin - feet) + Vector3(0.4 * _lean, _corr, 0) + _lag)


# ---------------------------------------------------------------------------------------------
# The animation library

func _build_library(rest):
	_lib_ready = false
	_rest = rest
	_lower_lib = {}
	_upper_lib = {}
	_lengths = {}
	var body = _read_model(SRC_BODY)
	if body == null:
		return
	var rifle = _read_model(SRC_RIFLE)
	var long = _read_model(SRC_LONG)
	var pistol = _read_model(SRC_PISTOL)
	var pistol2 = _read_model(SRC_PISTOL2)
	if rifle == null:
		rifle = body
	if long == null:
		long = rifle
	if pistol == null:
		pistol = rifle
	if pistol2 == null:
		pistol2 = pistol

	var b_idle = _convert(body, "Idle")
	var b_walk = _convert(body, "Walk")
	var b_run = _convert(body, "Run")
	var r_idle = _convert(rifle, "Idle")
	var r_run = _convert(rifle, "Run")
	var r_left = _convert(rifle, "Run_Left")
	var r_right = _convert(rifle, "Run_Right")
	var r_jump = _convert(rifle, "Jump")
	if b_idle == null or b_walk == null or b_run == null or r_idle == null or r_run == null or r_left == null or r_right == null or r_jump == null:
		return
	for tracks in [b_idle, b_walk, r_idle, r_left, r_right, r_jump]:
		for b in BONES:
			if not tracks.has(b):
				return
	# An animation that leaves bones out gets them from a pose.
	_fill(b_run, b_idle)
	_fill(r_run, r_idle)
	_fill(b_walk, b_idle)

	# Trunk and legs.
	_add(_lower_lib, "idle", b_idle, LOWER, 0.0)
	_add(_lower_lib, "idle_gun", r_idle, LOWER, 0.0)
	_add(_lower_lib, "air", r_jump, LOWER, 0.0)
	_add(_lower_lib, "walk", b_walk, LOWER, body["anims"]["Walk"].length)
	# the same steps under the trunk of someone holding a weapon (the arms are made for that trunk)
	var g_walk = _with_trunk(b_walk, r_idle)
	_add(_lower_lib, "walk_gun", g_walk, LOWER, body["anims"]["Walk"].length)
	_add(_lower_lib, "run", r_run, LOWER, rifle["anims"]["Run"].length)
	_add(_lower_lib, "left", r_left, LOWER, rifle["anims"]["Run_Left"].length)
	_add(_lower_lib, "right", r_right, LOWER, rifle["anims"]["Run_Right"].length)
	var c_idle = _crouched(b_idle, 0.0)
	var c_idle_gun = _crouched(r_idle, 0.0)
	_add(_lower_lib, "c_idle", c_idle, LOWER, 0.0)
	_add(_lower_lib, "c_idle_gun", c_idle_gun, LOWER, 0.0)
	_raise_plain = _raise_table(b_idle, c_idle)
	_raise_gun = _raise_table(r_idle, c_idle_gun)
	_add(_lower_lib, "c_walk", _crouched(b_walk, body["anims"]["Walk"].length, b_idle), LOWER, body["anims"]["Walk"].length)
	_add(_lower_lib, "c_walk_gun", _crouched(g_walk, body["anims"]["Walk"].length, r_idle), LOWER, body["anims"]["Walk"].length)
	_add(_lower_lib, "c_left", _crouched(r_left, rifle["anims"]["Run_Left"].length, r_idle), LOWER, rifle["anims"]["Run_Left"].length)
	_add(_lower_lib, "c_right", _crouched(r_right, rifle["anims"]["Run_Right"].length, r_idle), LOWER, rifle["anims"]["Run_Right"].length)

	# Arms.
	_add(_upper_lib, "arms_idle", b_idle, UPPER, 0.0)
	_add(_upper_lib, "arms_walk", b_walk, UPPER, body["anims"]["Walk"].length)
	_add(_upper_lib, "arms_run", b_run, UPPER, body["anims"]["Run"].length)
	_add(_upper_lib, "arms_air", _frozen(b_run, body["anims"]["Run"].length * 0.5, body["anims"]["Run"].length), UPPER, 0.0)
	var holds = {HOLD_RIFLE: r_idle, HOLD_LONG: _convert(long, "Idle"), HOLD_PISTOL: _convert(pistol, "Idle"), HOLD_PISTOL2: _convert(pistol2, "Idle")}
	for h in holds:
		var whole = holds[h] != null
		if whole:
			for b in UPPER:
				whole = whole and holds[h].has(b)
		if not whole:
			holds[h] = r_idle
		_add(_upper_lib, h, holds[h], UPPER, 0.0)

	# The axes to bend around for looking up and down: the body's left-right axis, seen from
	# each bone's rest frame, with the body standing ready.
	var g_abdomen = _rest["abdomen"] * r_idle["abdomen"][1][0]
	var g_chest = g_abdomen * (_rest["chest"] * r_idle["chest"][1][0])
	_axis = {}
	_axis["abdomen"] = _rest["abdomen"].basis.xform_inv(Vector3.RIGHT).normalized()
	_axis["chest"] = (g_abdomen.basis * _rest["chest"].basis).xform_inv(Vector3.RIGHT).normalized()
	_axis["head"] = (g_chest.basis * _rest["head"].basis).xform_inv(Vector3.RIGHT).normalized()
	_axis["right_collar"] = (g_chest.basis * _rest["right_collar"].basis).xform_inv(Vector3.RIGHT).normalized()
	_axis["left_collar"] = (g_chest.basis * _rest["left_collar"].basis).xform_inv(Vector3.RIGHT).normalized()

	# Where the weapon model sits in the right hand: upright and pointing ahead when the body
	# stands ready, a little in front of the wrist.
	# Its bounds: the engine first collects what is inside a camera's view and then drops what is
	# on a layer the camera leaves out, and dropping reorders the rest; where two pieces of a
	# level lie exactly on top of each other, that order decides which one is seen. The weapon
	# would be collected all the time (it is right in front of the player's camera) and could tip
	# such pixels. So its bounds are a speck behind the player's head, on the far side of the
	# neck from the weapon: the weapon points where the camera looks, which keeps that speck
	# behind the camera whatever the look direction. Reflections do not go by bounds.
	_gun_xf = {}
	_gun_bounds = {}
	var neck = (g_chest * (_rest["head"] * r_idle["head"][1][0])).origin
	for h in holds:
		var x = g_chest
		for b in ["right_collar", "right_upper_arm", "right_lower_arm", "right_hand"]:
			x = x * (_rest[b] * holds[h][b][1][0])
		var at = x.origin + GUN_OFFSET[h]
		_gun_xf[h] = x.affine_inverse() * Transform(Basis(), at)
		_gun_bounds[h] = AABB(neck + Vector3(0, 0.03, 0.2) - at - Vector3(0.005, 0.005, 0.005), Vector3(0.01, 0.01, 0.01))

	# The weapon models and their materials.
	_guns = []
	var scene = ResourceLoader.load(SRC_GUNS) if ResourceLoader.exists(SRC_GUNS) else null
	if scene is PackedScene:
		var st = scene.get_state()
		var found = {}
		for n in range(st.get_node_count()):
			var mesh = null
			var mat = null
			for i in range(st.get_node_property_count(n)):
				var pn = st.get_node_property_name(n, i)
				if pn == "mesh":
					mesh = st.get_node_property_value(n, i)
				elif pn == "material_override" or (pn == "material/0" and mat == null):
					var v = st.get_node_property_value(n, i)
					if v != null:
						mat = v
			if mesh is Mesh:
				found[String(st.get_node_name(n))] = [mesh, mat]
		for gn in GUN_NODES:
			_guns.append(found.get(gn))
	_lib_ready = true


# Reads a model's skeleton (rest poses by bone name) and animations out of its scene file
# without making an instance of it.
func _read_model(path):
	if not ResourceLoader.exists(path):
		return null
	var scene = ResourceLoader.load(path)
	if not (scene is PackedScene):
		return null
	var st = scene.get_state()
	var rest = {}
	var anims = {}
	for n in range(st.get_node_count()):
		var type = st.get_node_type(n)
		if type == "Skeleton":
			var names = {}
			var rests = {}
			for i in range(st.get_node_property_count(n)):
				var parts = String(st.get_node_property_name(n, i)).split("/")
				if parts.size() == 3 and parts[0] == "bones":
					if parts[2] == "name":
						names[parts[1]] = st.get_node_property_value(n, i)
					elif parts[2] == "rest":
						rests[parts[1]] = st.get_node_property_value(n, i)
			for k in names:
				rest[String(names[k])] = rests.get(k, Transform())
		elif type == "AnimationPlayer":
			for i in range(st.get_node_property_count(n)):
				var pn = String(st.get_node_property_name(n, i))
				if pn.begins_with("anims/"):
					var a = st.get_node_property_value(n, i)
					if a is Animation:
						anims[pn.substr(6)] = a
	for b in BONES:
		if not rest.has(b):
			return null
	return {"rest": rest, "anims": anims}


# An animation of a model, as tracks for the body: bone name -> [times, poses]. A pose is
# what the engine multiplies a bone's rest pose with. The models share bones and bind pose
# but not rest poses, so a key (rest_model * pose) is kept as it is by storing
# rest_body^-1 * rest_model * pose.
func _convert(model, anim_name):
	var a = model["anims"].get(anim_name)
	if a == null:
		return null
	var out = {}
	for t in range(a.get_track_count()):
		if a.track_get_type(t) != Animation.TYPE_TRANSFORM:
			continue
		var path = a.track_get_path(t)
		if path.get_subname_count() != 1:
			continue
		var bone = String(path.get_subname(0))
		if not _rest.has(bone) or a.track_get_key_count(t) == 0:
			continue
		var m = _rest[bone].affine_inverse() * model["rest"][bone]
		var times = []
		var poses = []
		for k in range(a.track_get_key_count(t)):
			var v = a.track_get_key_value(t, k)
			times.append(a.track_get_key_time(t, k))
			poses.append(m * Transform(Basis(v["rotation"]), v["location"]))
		out[bone] = [times, poses]
	return out


# Tracks with the trunk (abdomen, chest, head) of a pose instead of their own.
func _with_trunk(tracks, pose):
	var out = {}
	for b in tracks:
		out[b] = tracks[b]
	for b in ["abdomen", "chest", "head"]:
		out[b] = [[0.0], [pose[b][1][0]]]
	return out


func _fill(tracks, pose):
	for b in BONES:
		if not tracks.has(b):
			tracks[b] = [[0.0], [pose[b][1][0] if pose.has(b) else Transform()]]


# The pose of every bone at one moment of an animation, as tracks.
func _frozen(tracks, time, length):
	var out = {}
	for b in tracks:
		out[b] = [[0.0], [_sample(tracks[b], time, length)]]
	return out


func _sample(track, time, length):
	var times = track[0]
	var poses = track[1]
	var n = times.size()
	if n == 1:
		return poses[0]
	var i = 0
	while i < n and times[i] <= time:
		i += 1
	if i > 0 and i < n:
		var span = times[i] - times[i - 1]
		return poses[i - 1].interpolate_with(poses[i], (time - times[i - 1]) / span if span > 0.0 else 0.0)
	if length <= 0.0:
		return poses[0] if i == 0 else poses[n - 1]
	# between the last key and the first one of the next round
	var gap = times[0] + length - times[n - 1]
	var into = time - times[n - 1] if i >= n else time + length - times[n - 1]
	return poses[n - 1].interpolate_with(poses[0], into / gap if gap > 0.0 else 0.0)


# Makes an Animation out of tracks for some of the bones. length 0: a pose that is held.
func _add(lib, anim_name, tracks, bones, length):
	var a = Animation.new()
	a.length = length if length > 0.0 else STATIC_LENGTH
	a.loop = length > 0.0
	for b in bones:
		var tr = tracks[b]
		var idx = a.add_track(Animation.TYPE_TRANSFORM)
		a.track_set_path(idx, NodePath(_skel_path + ":" + b))
		var count = tr[0].size() if length > 0.0 else 1
		for k in range(count):
			var x = tr[1][k]
			a.transform_track_insert_key(idx, tr[0][k] if length > 0.0 else 0.0, x.origin, x.basis.get_rotation_quat(), Vector3.ONE)
	lib[anim_name] = a
	_lengths[anim_name] = length


# How far the lower of the two ankles has come up when the legs are 0/8, 1/8 .. 8/8 of the way
# from a standing pose to its crouched one, blended the way an animation player blends (each
# bone's pose on its own). The last entry is the height of the crouch.
func _raise_table(stand, crouched) -> PoolRealArray:
	var heights = []
	for k in range(9):
		var low = 1000.0
		for side in ["right", "left"]:
			var x = Transform()
			for part in ["_hip", "_thigh", "_calf", "_foot"]:
				var b = side + part
				x = x * (_rest[b] * stand[b][1][0].interpolate_with(crouched[b][1][0], k / 8.0))
			low = min(low, x.origin.y)
		heights.append(low)
	var tab = PoolRealArray()
	var span = heights[8] - heights[0]
	for k in range(9):
		tab.append(CROUCH_SINK * (heights[k] - heights[0]) / span if span > 0.001 else CROUCH_SINK * k / 8.0)
	return tab


# The crouched version of trunk and leg tracks. The player's origin is CROUCH_SINK lower when
# crouched, so in the body's own space the ground comes up by that much: the feet are lifted
# onto it, the knees fold, the trunk leans forward and the head comes down with the camera.
# stand: for a step cycle, the standing pose whose feet say where the floor is. A cycle carries
# its feet with the toes pointing down for part of each stride; with the ankles kept as low as
# a crouch has them, those toes would go into the floor, so there the ankle stays as high as
# the foot needs.
func _crouched(tracks, length, stand = null):
	var times = [0.0]
	if length > 0.0:
		times = []
		var n = int(round(length * 32.0))
		for i in range(n):
			times.append(length * i / n)
	# the height of a foot (ankle) standing on the ground in this animation
	var ground = 1000.0
	var frames = []
	for t in times:
		var loc = {}
		for b in LOWER:
			loc[b] = _rest[b] * _sample(tracks[b], t, length)
		frames.append(loc)
		for side in ["right", "left"]:
			var foot = loc[side + "_hip"] * loc[side + "_thigh"] * loc[side + "_calf"] * loc[side + "_foot"]
			ground = min(ground, foot.origin.y)
	var floor_y = 0.0
	if stand != null:
		floor_y = 1000.0
		for side in ["right", "left"]:
			var foot = Transform()
			for part in ["_hip", "_thigh", "_calf", "_foot"]:
				foot = foot * (_rest[side + part] * stand[side + part][1][0])
			floor_y = min(floor_y, foot.origin.y + _sole(foot.basis))
	var out = {}
	for b in LOWER:
		out[b] = [times, []]
	for f in range(times.size()):
		var loc = frames[f]
		var g_abdomen = loc["abdomen"]
		var g_chest = g_abdomen * loc["chest"]
		var g_head = g_chest * loc["head"]
		# lean forward (a turn around the body's x axis by a negative angle), look ahead
		var lean1 = Basis(Vector3.RIGHT, -CROUCH_LEAN_ABDOMEN)
		var lean2 = Basis(Vector3.RIGHT, -CROUCH_LEAN_ABDOMEN - CROUCH_LEAN_CHEST)
		var n_abdomen = lean1 * g_abdomen.basis
		var n_chest = lean2 * g_chest.basis
		var n_head = Basis(Vector3.RIGHT, CROUCH_HEAD_BACK) * lean2 * g_head.basis
		# move the whole body so that the neck ends up straight below where it was
		var neck = g_abdomen.origin + n_abdomen.xform(loc["chest"].origin) + n_chest.xform(loc["head"].origin)
		var shift = g_head.origin + Vector3(0, -CROUCH_HEAD_DROP, 0) - neck
		out["abdomen"][1].append(_rest["abdomen"].affine_inverse() * Transform(n_abdomen, g_abdomen.origin + shift))
		out["chest"][1].append(_rest["chest"].affine_inverse() * Transform(n_abdomen.inverse() * n_chest, loc["chest"].origin))
		out["head"][1].append(_rest["head"].affine_inverse() * Transform(n_chest.inverse() * n_head, loc["head"].origin))
		for side in ["right", "left"]:
			var g_hip = loc[side + "_hip"]
			var g_thigh = g_hip * loc[side + "_thigh"]
			var g_calf = g_thigh * loc[side + "_calf"]
			var g_foot = g_calf * loc[side + "_foot"]
			var n_hip = Transform(g_hip.basis, g_hip.origin + shift)
			var joint = n_hip.xform(loc[side + "_thigh"].origin)
			var ankle = g_foot.origin
			ankle.y = ground + CROUCH_SINK + (ankle.y - ground) * CROUCH_STEP_LIFT
			if stand != null:
				ankle.y = max(ankle.y, floor_y + CROUCH_SINK - _sole(g_foot.basis))
			ankle.z *= CROUCH_STRIDE
			var l1 = loc[side + "_calf"].origin.length()
			var l2 = loc[side + "_foot"].origin.length()
			var to = ankle - joint
			var d = clamp(to.length(), abs(l1 - l2) + 0.02, (l1 + l2) * 0.995)
			var along = to.normalized()
			ankle = joint + along * d
			var bend = acos(clamp((l1 * l1 + d * d - l2 * l2) / (2.0 * l1 * d), -1.0, 1.0))
			# the knee goes to the front and a little outwards
			var pole = Vector3(0.3 if side == "right" else -0.3, 0, -1)
			var across = (pole - along * pole.dot(along)).normalized()
			var knee = joint + (along * cos(bend) + across * sin(bend)) * l1
			var n_thigh = _arc(g_thigh.basis.y.normalized(), (knee - joint).normalized()) * g_thigh.basis
			var n_calf = _arc(g_calf.basis.y.normalized(), (ankle - knee).normalized()) * g_calf.basis
			out[side + "_hip"][1].append(_rest[side + "_hip"].affine_inverse() * n_hip)
			out[side + "_thigh"][1].append(_rest[side + "_thigh"].affine_inverse() * Transform(n_hip.basis.inverse() * n_thigh, loc[side + "_thigh"].origin))
			out[side + "_calf"][1].append(_rest[side + "_calf"].affine_inverse() * Transform(n_thigh.inverse() * n_calf, loc[side + "_calf"].origin))
			out[side + "_foot"][1].append(_rest[side + "_foot"].affine_inverse() * Transform(n_calf.inverse() * g_foot.basis, loc[side + "_foot"].origin))
	return out


# How far below its ankle a foot with this attitude reaches (a height, so negative).
func _sole(basis) -> float:
	var low = 0.0
	for corner in FOOT_SOLE:
		low = min(low, basis.xform(corner).y)
	return low


# The shortest turn that takes one direction to another.
func _arc(from, to):
	var axis = from.cross(to)
	if axis.length() < 0.00001:
		return Basis()
	return Basis(axis.normalized(), from.angle_to(to))
