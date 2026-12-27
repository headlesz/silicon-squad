#!/usr/bin/env python3
"""Builds the patched game scripts (frame-rate independence fixes).

usage: make_script_patches.py <decompiled source root> <output root>

Every edit names the line it applies to in the decompiled source and a piece of text that
line must contain, so a source that differs from the one the patch was written for is
rejected instead of silently patched in the wrong place.

Reference frame rate is 60: at 60 fps the patched code does what the original does, and
above 60 fps it keeps doing that instead of speeding up with the frame rate.
"""
import os
import sys

T1, T2, T3, T4, T5, T6 = "\t", "\t\t", "\t\t\t", "\t\t\t\t", "\t\t\t\t\t", "\t\t\t\t\t\t"

# (kind, first line, last line, text the first line must contain, replacement lines)
#   kind "rep": replace lines first..last        kind "ins": insert after line `first`
PATCHES = {}


def rep(path, first, expect, new, last=None):
    PATCHES.setdefault(path, []).append(("rep", first, last or first, expect, new))


def ins(path, after, expect, new):
    PATCHES.setdefault(path, []).append(("ins", after, after, expect, new))


# A step gate for per-frame logic: lets the function body run once per 1/60 s when frames are
# shorter than that, and on every frame otherwise (exactly as before).
def gate60(indent, acc):
    return [
        indent + "if delta < 0.016:",
        indent + T1 + acc + " += delta",
        indent + T1 + "if " + acc + " < 1.0 / 60.0:",
        indent + T2 + "return",
        indent + T1 + acc + " -= 1.0 / 60.0",
    ]


# ---------------------------------------------------------------------------------------------
# Chains that grow or dissolve one link per rendered frame: each link now waits until 1/60 s of
# frame time has passed, and hands what it waited too long on to the next link (a timer per link
# would round every link up to whole frames).
f = "Cancerball.gd"
ins(f, 14, "var new_orb", ["var hop_credit = 0.5", "var dmg_credit = 0.5"])
rep(f, 34, 'yield(get_tree(), "idle_frame")', [
    T1 + "var credit = hop_credit - 1.0",
    T1 + "while true:",
    T2 + 'yield(get_tree(), "idle_frame")',
    T2 + "credit += get_process_delta_time() * 60.0",
    T2 + "if credit >= 0.0:",
    T3 + "break",
    T1 + "new_orb.hop_credit = min(credit, 1.0)",
])
rep(f, 61, 'yield(get_tree(), "idle_frame")', [
    T1 + "var credit = dmg_credit - 1.0",
    T1 + "dmg_credit = 0.5",
    T1 + "while true:",
    T2 + 'yield(get_tree(), "idle_frame")',
    T2 + "credit += get_process_delta_time() * 60.0",
    T2 + "if credit >= 0.0:",
    T3 + "break",
    T1 + "credit = min(credit, 1.0)",
])
ins(f, 67, "target.damaged_count = count", [T2 + "target.dmg_credit = credit"])
ins(f, 74, "get_parent().damaged_count = damaged_count", [T3 + "get_parent().dmg_credit = credit"])

f = "Cutscenes/Consumer_Logo.gd"
ins(f, 22, "func _process(delta):", [T1 + "var k = min(delta, 0.05) * 60.0"])
rep(f, 26, "consumer.rotation.y = lerp(consumer.rotation.y, deg2rad(360), 0.04)",
    [T1 + "consumer.rotation.y = lerp(consumer.rotation.y, deg2rad(360), 1.0 - pow(0.96, k))"])
rep(f, 27, "consumer.scale.x = lerp(consumer.scale.x, 1, 0.03)",
    [T1 + "consumer.scale.x = lerp(consumer.scale.x, 1, 1.0 - pow(0.97, k))"])
rep(f, 29, "softprod.scale.x = lerp(softprod.scale.x, 1, 0.4)",
    [T2 + "softprod.scale.x = lerp(softprod.scale.x, 1, 1.0 - pow(0.6, k))"])
rep(f, 30, "$OmniLight.translation.x += 1", [T2 + "$OmniLight.translation.x += k"])
rep(f, 32, 'Color(1, 1, 1, 1), 0.01)',
    [T2 + 'get_parent().get_node("MarginContainer/CenterContainer/Authority").modulate = lerp(get_parent().get_node("MarginContainer/CenterContainer/Authority").modulate, Color(1, 1, 1, 1), 1.0 - pow(0.99, k))'])

f = "Cutscenes/lensflare.gd"
rep(f, 33, "t += 1", [T1 + "t += delta * 60.0"])
rep(f, 34, "$Sun.transform.origin.x += sin(t * 0.01) * 0.01", [T1 + "$Sun.transform.origin.x += sin(t * 0.01) * 0.01 * delta * 60.0"])
rep(f, 35, "$Sun.transform.origin.y += sin(t * 0.01) * 0.01", [T1 + "$Sun.transform.origin.y += sin(t * 0.01) * 0.01 * delta * 60.0"])

f = "Cutscenes/zoomcamera.gd"
rep(f, 24, "fov = lerp(fov, to_fov, zoom_speed)", [T2 + "fov = lerp(fov, to_fov, 1.0 - pow(1.0 - zoom_speed, delta * 60.0))"])

f = "Entities/Decals/Blooddecal.gd"
rep(f, 29, "scale.x = lerp(scale.x, 1, 0.2)", [
    T2 + "var w = 1.0 - pow(0.8, get_process_delta_time() * 60.0)",
    T2 + "scale.x = lerp(scale.x, 1, w)",
    T2 + "scale.z = lerp(scale.z, 1, w)",
], last=30)

f = "Entities/Fish/Organ_Mesh.gd"
rep(f, 20, "rotation.y += delta * 0.7", [T1 + "rotation.y = wrapf(rotation.y + delta * 0.7, -PI, PI)"])
rep(f, 21, "rotation.z += delta * 0.6", [T1 + "rotation.z = wrapf(rotation.z + delta * 0.6, -PI, PI)"])

for f, first in (("Entities/Hope_Eradicator.gd", 27), ("Scripts/Soul_Restorer.gd", 26)):
    rep(f, first, "t += 1", [T1 + "t += delta * 60.0"])
    rep(f, first + 1, "rotation.y += 0.01", [T1 + "rotation.y += 0.6 * delta"])
    # The sum of the original per-frame steps over the frames a 60 fps game would have had.
    rep(f, first + 2, "global_transform.origin.y += sin(t * f) * a",
        [T1 + "global_transform.origin.y += (a / (2.0 * sin(f * 0.5))) * (cos((t - delta * 60.0 + 0.5) * f) - cos((t + 0.5) * f))"])

f = "Menu/Settings_Grid.gd"
rep(f, 15, "rect_size.y += 50", [T2 + "rect_size.y += 3000.0 * min(get_process_delta_time(), 0.05)"])

f = "Menu/WeaponViewport.gd"
rep(f, 20, "$Weapon.rotation.y += 1 * delta", [T2 + "$Weapon.rotation.y = wrapf($Weapon.rotation.y + 1 * delta, -PI, PI)"])

f = "Menu_Test.gd"
rep(f, 614, "for i in range(20):", [T2 + 'yield(get_tree().create_timer(19.5 / 60.0), "timeout")'], last=615)
ins(f, 847, "var counter = 0", [T1 + "var step_debt = -0.5 / 60.0"])
rep(f, 867, 'yield(get_tree(), "idle_frame")', [
    T3 + "step_debt += 1.0 / 60.0",
    T3 + "while step_debt > 0.0:",
    T4 + 'yield(get_tree(), "idle_frame")',
    T4 + "step_debt -= get_process_delta_time()",
])
ins(f, 914, "var wep_dir = 1", [T1 + "var step_debt = -0.5 / 60.0"])
rep(f, 971, 'yield(get_tree(), "idle_frame")', [
    T3 + "step_debt += 1.0 / 60.0",
    T3 + "while step_debt > 0.0:",
    T4 + 'yield(get_tree(), "idle_frame")',
    T4 + "step_debt -= get_process_delta_time()",
])

f = "Player_Manager.gd"
rep(f, 38, "clamp(delta * 30, 0, 1))",
    [T2 + "cam_pos.global_transform.origin = lerp(cam_pos.global_transform.origin, player.global_transform.origin + offset, clamp(delta * 30 if delta >= 0.016 else 1.0 - pow(0.5, delta * 60.0), 0, 1))"])

for f, member_after, member_expect, l_retract, l_follow, l_extend, l_damage in (
        ("Scripts/Abraxas_Laser.gd", 11, "var follow_speed = 0.02", 36, 39, 52, 55),
        ("snakehead.gd", 14, "var follow_speed = 0.02", 45, 48, 58, 61)):
    ins(f, member_after, member_expect, ["var dmg_acc = 0.5"])
    rep(f, l_retract, "laser.scale.z = lerp(laser.scale.z, 1, 0.2)", [T2 + "laser.scale.z = lerp(laser.scale.z, 1, 1.0 - pow(0.8, delta * 60.0))"])
    rep(f, l_follow, "look_towards = lerp(look_towards, Global.player.global_transform.origin, follow_speed)",
        [T1 + "look_towards = lerp(look_towards, Global.player.global_transform.origin, 1.0 - pow(1.0 - follow_speed, delta * 60.0))"])
    rep(f, l_extend, "laser.scale.z = lerp(laser.scale.z, global_transform.origin.distance_to(result.position) * 0.5, 0.2)",
        [T2 + "laser.scale.z = lerp(laser.scale.z, global_transform.origin.distance_to(result.position) * 0.5, 1.0 - pow(0.8, delta * 60.0))"])
    rep(f, l_damage, "Global.player.damage(20, result.normal, result.position, global_transform.origin)", [
        # Never more than the original's one call a frame: one for every 1/60 s of contact
        # above 60 fps, one a frame at 60 fps and below.
        T3 + "dmg_acc = min(dmg_acc + delta * 60.0, 2.0)",
        T3 + "if dmg_acc >= 1.0:",
        T4 + "dmg_acc -= 1.0",
        T4 + "Global.player.damage(20, result.normal, result.position, global_transform.origin)",
    ])

f = "Scripts/Abraxas_Rocket.gd"
rep(f, 36, 'yield(get_tree(), "idle_frame")', [
    T4 + "for j in range(int(round(Engine.iterations_per_second * 8 / 60.0))):",
    T5 + 'yield(get_tree(), "physics_frame")',
], last=43)

f = "Scripts/Cutscene.gd"
rep(f, 46, "t += 1", [T2 + "t += delta * 60.0"])

f = "Scripts/Elevator.gd"
ins(f, 40, "translate(Vector3(0, speed * delta, 0))", [
    T2 + "if delta < 0.016:",
    T3 + "force_update_transform()",
    T3 + "PhysicsServer.body_set_state(get_rid(), PhysicsServer.BODY_STATE_LINEAR_VELOCITY, global_transform.basis.xform(Vector3(0, speed * Engine.iterations_per_second / 60.0, 0)))",
])

f = "Scripts/Player.gd"
rep(f, 276, "func thrust():", [
    "func thrust(fx = true):",
    T1 + "player_velocity -= (global_transform.origin - front_pos_helper.global_transform.origin).normalized() * Vector3(1, 0, 1) * get_process_delta_time() * 60",
    T1 + "if not fx:",
    T2 + "return",
    T1 + "print((global_transform.origin - front_pos_helper.global_transform.origin).normalized() * Vector3(1, 0, 1))",
    T1 + 'print("FUCK", (global_transform.origin - front_pos_helper.global_transform.origin).normalized() * Vector3(1, 0, 1) * get_process_delta_time() * 60)',
], last=279)
rep(f, 290, "func grapple(pos3d: Position3D):", ["func grapple(pos3d: Position3D, step = true):"])
rep(f, 294, "if grapple_orbs.size() < int(distance) * orb_res:", [
    T1 + "if step:",
    T2 + "if grapple_orbs.size() < int(distance) * orb_res:",
    T3 + "for i in range(orb_res):",
    T4 + "var new_grapple_orb = grapple_orb.instance()",
    T4 + "add_child(new_grapple_orb)",
    T4 + "grapple_orbs.append(new_grapple_orb)",
    T2 + "elif grapple_orbs.size() > int(distance) * orb_res:",
    T3 + "for i in range(orb_res):",
    T4 + "grapple_orbs[grapple_orbs.size() - 1].queue_free()",
    T4 + "grapple_orbs.pop_back()",
], last=302)

f = "Scripts/Pushblock.gd"
rep(f, 10, "", ["var step60_acc = 0.0"])
ins(f, 16, "func _process(delta):", gate60(T1, "step60_acc"))

f = "Scripts/Special_Pushblock.gd"
rep(f, 10, "", ["var step60_acc = 0.0"])
ins(f, 15, "func _process(delta):", gate60(T1, "step60_acc"))

f = "Scripts/Slotmachine.gd"
ins(f, 37, "func spawn_coins(amount):", [T1 + "var credit = 0.5"])
rep(f, 43, 'yield(get_tree(), "idle_frame")', [
    T2 + "credit -= 2.0",
    T2 + "while credit < 0.0:",
    T3 + 'yield(get_tree(), "idle_frame")',
    T3 + "credit += min(get_process_delta_time() * 60.0, 1.0)",
], last=44)

f = "Scripts/UI.gd"
ins(f, 32, "var process_time = 0", ["var process_acc = 1.0"])
ins(f, 161, "$Notification_Box.move_child(new_notification, 0)", [T1 + "var budget = 0.5"])
rep(f, 164, 'yield(get_tree(), "idle_frame")', [
    T2 + "budget -= 1.0",
    T2 + "while budget < 0.0:",
    T3 + 'yield(get_tree(), "idle_frame")',
    T3 + "budget += min(get_process_delta_time() * 60.0, 4.0)",
])
ins(f, 182, "func notify_timeout(new_notification):", [T1 + "var budget = 0.5"])
rep(f, 185, 'yield(get_tree(), "idle_frame")', [
    T2 + "budget -= 1.0",
    T2 + "while budget < 0.0:",
    T3 + 'yield(get_tree(), "idle_frame")',
    T3 + "budget += min(get_process_delta_time() * 60.0, 4.0)",
])
ins(f, 269, "func _process(delta):", [
    T1 + "process_acc = min(process_acc + delta * 60.0, 2.0)",
    T1 + "if process_acc < 1.0:",
    T2 + "return",
    T1 + "process_acc -= 1.0",
])

f = "Scripts/abraxas.gd"
rep(f, 27, "torus.rotate_object_local(Vector3.BACK, deg2rad(1))", [
    # The same turn about the node's own z axis, set as an angle: multiplying the basis a
    # little every frame would let rounding creep into its scale at high frame rates.
    T1 + "torus.rotation.z = wrapf(torus.rotation.z + deg2rad(60.0 * delta), -PI, PI)",
])

f = "Scripts/speech_label.gd"


def speech_wait(indent, frames):
    return [
        indent + "wait += %s / 60.0" % frames,
        indent + "while wait > 0.001:",
        indent + T1 + 'yield(get_tree(), "idle_frame")',
        indent + T1 + "wait -= min(get_process_delta_time(), 0.1)",
    ]


ins(f, 69, "func speech():", [T1 + "var wait = 0.0"])
rep(f, 73, "for i in range(5):", speech_wait(T1, "5.0"), last=74)
rep(f, 94, "for i in range(3):", speech_wait(T3, "3.0"), last=95)
rep(f, 97, "for i in range(3):", speech_wait(T2, "3.0"), last=98)

f = "grid_enemy.gd"
rep(f, 12, "var step_count = 59", ["var step_count = -1.0"])
rep(f, 38, "step_count += 1", [
    T1 + "if step_count < 0.0:",
    T2 + "step_count = 60.5",
    T1 + "else:",
    T2 + "step_count += delta * 60.0",
])
rep(f, 39, "if step_count == 60:", [T1 + "if step_count >= 60:"])
rep(f, 62, "if step_count == 60:", [T1 + "if step_count >= 60:"])
rep(f, 66, "step_count = 0", [T2 + "step_count = fmod(step_count, 60.0)"])
rep(f, 73, "global_transform.origin = lerp(global_transform.origin, next_pos, 0.3)",
    [T2 + "global_transform.origin = lerp(global_transform.origin, next_pos, 1.0 - pow(0.7, delta * 60.0))",
     # What stands on it is carried by the speed the physics server derives from the last move:
     # report the speed a 60 fps frame would have given.
     T2 + "if delta < 0.016:",
     T3 + "var disp60 = (next_pos - global_transform.origin) * (0.3 / 0.7)",
     T3 + "var moved = global_transform.origin - last_pos",
     T3 + "if moved.length_squared() < disp60.length_squared():",
     T4 + "disp60 = moved",
     T3 + "force_update_transform()",
     T3 + "PhysicsServer.body_set_state(get_rid(), PhysicsServer.BODY_STATE_LINEAR_VELOCITY, disp60 * Engine.iterations_per_second)"])

# ---------------------------------------------------------------------------------------------
# The weapon script. `step60` is true once per 1/60 s (on every frame at 60 fps or below); the
# things the original did once per frame are tied to it. The fire cooldown timer of the
# player's weapon is advanced by hand on the same 1/60 s grid, because a timer that keeps real
# time is polled a different number of frames late at every frame rate.
f = "Scripts/weapon.gd"
ins(f, 189, "var melee = false", ["var fire_poll = 0.0", "var flash_keep = 0.0", "var fire_tick = -1", "var fire_rem = 0.0",
    "var fire_set = -1.0", "var fire_lag = 0.0", "var fire_long = 0"])
ins(f, 197, "set_physics_process(false)", [T2 + "timer.process_mode = Timer.TIMER_PROCESS_PHYSICS"])
ins(f, 203, "if player:", [T2 + "timer.paused = true"])
ins(f, 304, "regentimer1.one_shot = true", [T3 + "regentimer1.process_mode = Timer.TIMER_PROCESS_PHYSICS"])
ins(f, 308, "regentimer2.one_shot = true", [T3 + "regentimer2.process_mode = Timer.TIMER_PROCESS_PHYSICS"])
# The player's weapon. Its cooldown Timer is paused and advanced by hand: by the frame's own delta on
# frames of 16 ms or longer (the arithmetic of the engine's Timer, so those frames behave as shipped),
# and in steps of 1/60 s on shorter frames. step60 is true on the frames that take a step; everything
# the script did once per frame hangs on it.
#  - The steps are kept in phase with the physics ticks (two per tick at 30 ticks per second), as
#    rendered frames are at 60 fps, so code that polls the weapon from a tick sees the 60 fps rate.
#  - A press (and, for melee, a release) between two steps takes its step at once, at most two ahead.
#  - fire_lag is how far the stepped cooldown runs behind the frame clock, which the animations follow.
ins(f, 414, "func _process(delta) -> void:", [
    T1 + "var fire_dec = 0.0",
    T1 + "if player:",
    T2 + "fire_dec = delta",
    T2 + "if delta < 0.016:",
    T3 + "fire_poll += delta",
    T3 + "if Engine.get_physics_frames() != fire_tick:",
    T4 + "var fire_ph = fmod(Engine.get_physics_interpolation_fraction() / Engine.iterations_per_second, 1.0 / 60.0)",
    T4 + "fire_poll = fire_ph + round((fire_poll - fire_ph) * 60.0) / 60.0",
    T3 + "fire_dec = max(int(fire_poll * 60.0), 0) / 60.0",
    T3 + 'if fire_dec <= 0.0 and fire_poll > -2.0 / 60.0 and (Input.is_action_just_pressed("mouse_1") or (melee and Input.is_action_just_released("mouse_1"))):',
    T4 + "fire_dec = 1.0 / 60.0",
    T3 + "fire_poll -= fire_dec",
    T2 + "fire_tick = Engine.get_physics_frames()",
    T2 + "if not timer.is_stopped():",
    T3 + "fire_lag += delta - fire_dec",
    T3 + "if fire_dec > 0.0:",
    T4 + "if timer.time_left != fire_set:",
    T5 + "fire_rem = timer.time_left",
    T4 + "fire_rem -= fire_dec",
    T4 + "if fire_rem > (0.0005 if delta < 0.016 else 0.0):",
    T5 + "timer.start(fire_rem)",
    T5 + "fire_set = timer.time_left",
    T4 + "else:",
    T5 + "timer.stop()",
    T2 + "if timer.is_stopped():",
    T3 + "fire_set = -1.0",
    T3 + "fire_lag = 0.0",
    T1 + "var step60 = fire_dec > 0.0",
])
rep(f, 423, "t += 1", [T1 + "t += 1.0 if delta >= 0.016 else delta * 60.0"])
# Other weapons: their cooldown Timer counts physics ticks while frames are shorter than 16 ms, and
# rendered frames, as shipped, once frames have been that long for a while.
ins(f, 424, "if not player:", [
    T2 + "if delta < 0.016:",
    T3 + "fire_long = 0",
    T3 + "timer.process_mode = Timer.TIMER_PROCESS_PHYSICS",
    T2 + "elif fire_long < 30:",
    T3 + "fire_long += 1",
    T3 + "if fire_long == 30:",
    T4 + "timer.process_mode = Timer.TIMER_PROCESS_IDLE",
])
rep(f, 480, "glob.player.grapple(grapple_point)", [T4 + "glob.player.grapple(grapple_point, step60)"])
rep(f, 481, "if grapple_target != null:", [T3 + "if grapple_target != null and step60:"])
rep(f, 484, "radiation_cylinder.rotation.z -= cylinder_velocity", [T2 + "radiation_cylinder.rotation.z -= cylinder_velocity * delta * 60.0"])
rep(f, 490, "cylinder_velocity = lerp(cylinder_velocity, 0, 0.01)", [
    T2 + "if step60:",
    T3 + "cylinder_velocity = lerp(cylinder_velocity, 0, 0.01)",
    "",
    T3 + "radiation_mesh.scale.z = lerp(radiation_mesh.scale.z, 0, 0.5)",
    T3 + "radiation_mesh.scale.x = lerp(radiation_mesh.scale.x, 0, 0.5)",
], last=493)
rep(f, 615, "player_muzzle_flash.hide()", [
    T2 + "flash_keep -= delta",
    T2 + "if step60 or flash_keep <= 0.0:",
    T3 + "player_muzzle_flash.hide()",
    T3 + "flash_keep = 0.0",
])
rep(f, 694, "if not is_zero_approx(player_weapon.rotation.z):", [T2 + "if step60 and not is_zero_approx(player_weapon.rotation.z):"])
rep(f, 696, "if not is_zero_approx(player_weapon.rotation.x):", [T2 + "if step60 and not is_zero_approx(player_weapon.rotation.x):"])
rep(f, 788, "if muzzle_light.light_energy < 0.1:", [
    T2 + "if step60:",
    T3 + "if muzzle_light.light_energy < 0.1:",
    T4 + "muzzle_light.hide()",
    T3 + "else:",
    T4 + "muzzle_light.show()",
    T4 + "muzzle_light.light_energy = lerp(muzzle_light.light_energy, 0, 0.7)",
], last=792)
rep(f, 799, "clamp(delta * 30, 0, 1))",
    [T2 + "player_weapon.transform.origin.z = lerp(player_weapon.transform.origin.z, weapon_mesh_z, clamp(delta * 30 if delta >= 0.016 else 1.0 - pow(0.5, delta * 60.0), 0, 1))"])
rep(f, 803, "reload_sound.play()", [
    T3 + "if step60:",
    T4 + "reload_sound.play()",
    T4 + "reload_sound.seek(rotation_degrees.x / 45 * reload_sound.stream.get_length())",
], last=804)
rep(f, 824, "$JetPack.seek(abs(sin(t)) * 0.5)", [
    T3 + "if step60:",
    T4 + "$JetPack.seek(abs(sin(t)) * 0.5)",
    T4 + "$JetPack.play()",
], last=825)
rep(f, 829, "glob.player.thrust()", [T3 + "glob.player.thrust(step60)"])
rep(f, 959, "if orb_anim.is_playing() and orb_anim.current_animation_position > 0.4 and orb_anim.current_animation_position < 0.5:",
    [T3 + "if step60 and orb_anim.is_playing() and orb_anim.current_animation_position > 0.4 and orb_anim.current_animation_position < 0.5:"])
rep(f, 968, "if $orbarms / AnimationPlayer2.is_playing() and $orbarms / AnimationPlayer2.current_animation_position > 0.4 and $orbarms / AnimationPlayer2.current_animation_position < 0.5:",
    [T3 + "if step60 and $orbarms / AnimationPlayer2.is_playing() and $orbarms / AnimationPlayer2.current_animation_position > 0.4 and $orbarms / AnimationPlayer2.current_animation_position < 0.5:"])
rep(f, 996, "shoot()", [
    T4 + "if step60:",
    T5 + "shoot()",
    T5 + "flash_keep = 1.0 / 60.0 if player_muzzle_flash.visible else 0.0",
])
rep(f, 1066, "fish_strength += 1", [T4 + "fish_strength += 1 if delta >= 0.016 else delta * 60.0"])
# The cooldown runs on 1/60 s steps and the animations on real time, so above 60 fps (and after a
# long frame) the cooldown can outlast the reload animation by a step or two: that must not start
# the reload a second time.
rep(f, 1081, "if not timer.is_stopped() and not anim.is_playing() and current_weapon == W_SHOTGUN:",
    [T2 + "if timer.time_left > fire_lag and not anim.is_playing() and current_weapon == W_SHOTGUN:"])
# A 0.04 s timer on rendered frames is three frames (0.05 s) at 60 fps.
rep(f, 1495, "burst_timer.wait_time = 0.04", [T2 + "burst_timer.wait_time = 0.048 if player and get_process_delta_time() < 0.016 else 0.04"])


def apply(src_root, dst_root):
    written = []
    for path in sorted(PATCHES):
        lines = open(os.path.join(src_root, path), encoding="utf-8").read().split("\n")
        ops = sorted(PATCHES[path], key=lambda o: (o[1], 0 if o[0] == "rep" else 1), reverse=True)
        used = set()
        for kind, first, last, expect, new in ops:
            orig = lines[first - 1]
            if expect == "":
                if orig.strip() != "":
                    raise SystemExit("%s:%d expected an empty line, found %r" % (path, first, orig))
            elif expect not in orig:
                raise SystemExit("%s:%d does not contain %r (found %r)" % (path, first, expect, orig))
            if kind == "rep":
                for n in range(first, last + 1):
                    if n in used:
                        raise SystemExit("%s:%d is edited twice" % (path, n))
                    used.add(n)
                lines[first - 1:last] = new
            else:
                lines[first:first] = new
        out = os.path.join(dst_root, path)
        os.makedirs(os.path.dirname(out), exist_ok=True)
        with open(out, "w", encoding="utf-8") as fh:
            fh.write("\n".join(lines))
        written.append(path)
    return written


if __name__ == "__main__":
    done = apply(sys.argv[1], sys.argv[2])
    print("patched %d scripts" % len(done))
    for p in done:
        print("  " + p)
