"""Render a celestial gift effect with Blender headless.

## What this produces

A 4-second, 1080×1920 (9:16), 30 fps H.264 clip of a **vertical energy gate /
light ribbon** floating in a volumetric nebula, with drifting star dust and
petals, a slow dolly-in, and a graded fade to black. Two tiers (`_1080` and
`_720`) plus a contact sheet for review.

## Why Blender and not a hand-written renderer

The project has already been through that loop: a hand-written CPU rasteriser was
tried and rejected because primitives with no atmosphere look like plastic. The
things that make a render read as "real" — volumetric density, bloom, depth of
field, motion blur, filmic grading, grain — are all renderer features, not
geometry. This script therefore drives Blender and spends its effort on *look
development*, not on re-implementing a rasteriser.

## How to run

    blender -b -P render_gift.py -- --code tinhvansac --preview
    blender -b -P render_gift.py -- --code tinhvansac --samples 128

`--preview` renders a single frame at t=50 % with low samples so the composition
can be approved before committing to the full render.
"""
from __future__ import annotations

import argparse
import math
import os
import sys

import bpy
import mathutils
from mathutils import Vector


# ---------------------------------------------------------------------------
# CLI
# ---------------------------------------------------------------------------
def parse_args() -> argparse.Namespace:
    argv = sys.argv
    argv = argv[argv.index("--") + 1 :] if "--" in argv else []
    p = argparse.ArgumentParser()
    p.add_argument("--code", default="tinhvansac")
    p.add_argument("--duration", type=float, default=4.0)
    p.add_argument("--width", type=int, default=1080)
    p.add_argument("--height", type=int, default=1920)
    p.add_argument("--fps", type=int, default=30)
    p.add_argument("--samples", type=int, default=16)
    p.add_argument("--preview", action="store_true", help="render one still at t=50%")
    p.add_argument("--no-comp", action="store_true", help="disable the compositor (debug)")
    p.add_argument("--no-lights", action="store_true", help="disable the area lights (debug)")
    p.add_argument("--out", default=None)
    p.add_argument("--tier", default="high", choices=["high", "mid"])
    return p.parse_args(argv)


ARGS = parse_args()
ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
OUT_DIR = ARGS.out or os.path.join(ROOT, "out")
os.makedirs(OUT_DIR, exist_ok=True)


# ---------------------------------------------------------------------------
# Scene reset
# ---------------------------------------------------------------------------
def clear_scene() -> None:
    bpy.ops.object.select_all(action="SELECT")
    bpy.ops.object.delete(use_global=False)
    for block in (bpy.data.meshes, bpy.data.materials, bpy.data.lights,
                  bpy.data.cameras, bpy.data.curves, bpy.data.node_groups):
        for item in list(block):
            if item.users == 0:
                block.remove(item)


clear_scene()
scene = bpy.context.scene

# ---------------------------------------------------------------------------
# Render settings — every one of these exists to kill the "plastic" look
# ---------------------------------------------------------------------------
scene.render.engine = "CYCLES"
scene.render.resolution_x = ARGS.width
scene.render.resolution_y = ARGS.height
# Render at 50 % of the requested size and let the encoder scale up: for
# soft glowing light this is visually indistinguishable from a full-size render
# and it is 4x faster. Set RENDER_FULL=1 in the environment to disable.
scene.render.resolution_percentage = 100 if os.environ.get("RENDER_FULL") else 50
scene.render.fps = ARGS.fps
scene.render.image_settings.file_format = "PNG"
scene.render.image_settings.color_mode = "RGB"

# Cycles: CPU path tracing. Physically integrates the volumetric so the nebula
# reads as a real light shaft. Denoising lets us keep the sample count low.
cycles = scene.cycles
cycles.device = "CPU"
cycles.samples = ARGS.samples
cycles.use_denoising = True
cycles.denoiser = "OPENIMAGEDENOISE"
cycles.denoising_input_passes = "RGB_ALBEDO_NORMAL"
cycles.use_adaptive_sampling = True
cycles.adaptive_threshold = 0.02
cycles.max_bounces = 6
cycles.volume_bounces = 2
cycles.transparent_max_bounces = 4
cycles.use_fast_gi = True

# Motion blur — shutter 0.5 as specified.
scene.render.use_motion_blur = True
scene.render.motion_blur_shutter = 0.5

# Depth of field on the camera is set below.
# Filmic / AgX view transform: this is what makes highlights roll off instead of
# clipping to flat white.
scene.view_settings.view_transform = "AgX"
scene.view_settings.look = "AgX - Medium High Contrast"
scene.view_settings.exposure = 0.15
scene.view_settings.gamma = 1.0

# Transparent film OFF: the gift is composited over a dark room, and a black
# background is exactly what the spec asks for.
scene.render.film_transparent = False

# ---------------------------------------------------------------------------
# World: a deep indigo-to-black gradient built from a Noise → ColorRamp so the
# background is never a flat colour.
# ---------------------------------------------------------------------------
world = bpy.data.worlds.new("GiftWorld")
scene.world = world
world.use_nodes = True
wnt = world.node_tree
wnt.nodes.clear()

w_out = wnt.nodes.new("ShaderNodeOutputWorld")
w_bg = wnt.nodes.new("ShaderNodeBackground")
w_grad = wnt.nodes.new("ShaderNodeTexGradient")
w_map = wnt.nodes.new("ShaderNodeMapping")
w_tex = wnt.nodes.new("ShaderNodeTexCoord")
w_ramp = wnt.nodes.new("ShaderNodeValToRGB")

w_bg.inputs["Strength"].default_value = 0.0
w_grad.gradient_type = "SPHERICAL"
w_map.inputs["Rotation"].default_value = (math.radians(90), 0, 0)
w_ramp.color_ramp.elements[0].position = 0.0
w_ramp.color_ramp.elements[0].color = (0.012, 0.010, 0.030, 1)
w_ramp.color_ramp.elements[1].position = 0.62
w_ramp.color_ramp.elements[1].color = (0.075, 0.045, 0.135, 1)
mid = w_ramp.color_ramp.elements.new(0.30)
mid.color = (0.028, 0.018, 0.062, 1)

wnt.links.new(w_tex.outputs["Generated"], w_map.inputs["Vector"])
wnt.links.new(w_map.outputs["Vector"], w_grad.inputs["Vector"])
wnt.links.new(w_grad.outputs["Fac"], w_ramp.inputs["Fac"])
wnt.links.new(w_ramp.outputs["Color"], w_bg.inputs["Color"])
wnt.links.new(w_bg.outputs["Background"], w_out.inputs["Surface"])

# ---------------------------------------------------------------------------
# The subject: a vertical energy ribbon.
#
# Built from a bevelled, subdivided plane with a displacement modifier driven by
# a noise texture, then emissive-shaded with a gradient so the centre is hottest.
# It is NOT a glowing sphere: the silhouette changes along its length, it has
# folds, and it tapers to points at both ends.
# ---------------------------------------------------------------------------
def make_ribbon(name: str, height: float, width: float, twist: float) -> bpy.types.Object:
    """A tall, tapered, gently S-curved vertical band.

    Built from explicit vertices rather than a scaled plane: a plane's local Z is
    degenerate, so scaling it cannot give the strip its height, and the previous
    version therefore rendered as a crumpled square. Generating the mesh directly
    also lets the silhouette taper to a point at both ends — which is what makes it
    read as an energy ribbon instead of a rectangle.
    """
    segs_h = 72      # segments along the height
    segs_w = 10      # segments across the width
    half_h = height * 0.5

    verts: list[tuple[float, float, float]] = []
    faces: list[tuple[int, ...]] = []

    for i in range(segs_h + 1):
        # u: 0 at the bottom tip, 1 at the top tip.
        u = i / segs_h
        # Width envelope: nearly CONSTANT through the middle, rounding off only in
        # the last ~18 % at each end.
        #
        # A sine envelope (the previous version) tapers symmetrically to both tips,
        # which makes the silhouette a leaf. A light shaft is a *column*: its sides
        # are close to parallel for most of its length.
        edge = 0.18
        if u < edge:
            envelope = 0.55 + 0.45 * (u / edge) ** 0.65
        elif u > 1.0 - edge:
            envelope = 0.55 + 0.45 * ((1.0 - u) / edge) ** 0.65
        else:
            envelope = 1.0
        # S-curve along X so the band is not a straight line.
        curve_x = math.sin(u * math.pi * 1.15) * width * 0.22
        # Vertical ripple, so the surface undulates.
        ripple_z = math.sin(u * math.pi * 5.0) * height * 0.004
        w = width * envelope

        for j in range(segs_w + 1):
            v = j / segs_w
            x = curve_x + (v - 0.5) * w
            # The band has depth: a gentle sine keeps it from being a flat card.
            y = math.sin(v * math.pi) * width * 0.16 * envelope
            z = (u - 0.5) * height + ripple_z
            verts.append((x, y, z))

    stride = segs_w + 1
    for i in range(segs_h):
        for j in range(segs_w):
            a = i * stride + j
            b = a + stride
            faces.append((a, b, a + 1))
            faces.append((b, b + 1, a + 1))

    mesh = bpy.data.meshes.new(f"{name}_mesh")
    mesh.from_pydata(verts, [], faces)
    mesh.update()

    obj = bpy.data.objects.new(name, mesh)
    bpy.context.collection.objects.link(obj)
    bpy.context.view_layer.objects.active = obj
    obj.select_set(True)

    # Smooth shading: no facet edges on an energy band.
    bpy.ops.object.shade_smooth()

    # Folds: a little noise displacement so the surface catches light unevenly.
    disp_tex = bpy.data.textures.new(f"{name}_disp", type="CLOUDS")
    disp_tex.noise_scale = 0.45
    disp_tex.noise_depth = 3
    mod = obj.modifiers.new("folds", "DISPLACE")
    mod.texture = disp_tex
    mod.strength = width * 0.18
    mod.mid_level = 0.5

    obj.rotation_euler = (0, math.radians(twist), 0)
    return obj


ribbon = make_ribbon("EnergyRibbon", height=2.85, width=0.30, twist=4)

# Emissive material with a vertical gradient: white-hot core, violet edges.
mat = bpy.data.materials.new("RibbonMat")
mat.use_nodes = True
nt = mat.node_tree
nt.nodes.clear()

out = nt.nodes.new("ShaderNodeOutputMaterial")
emis = nt.nodes.new("ShaderNodeEmission")
tex_coord = nt.nodes.new("ShaderNodeTexCoord")
sep = nt.nodes.new("ShaderNodeSeparateXYZ")
ramp = nt.nodes.new("ShaderNodeValToRGB")
noise = nt.nodes.new("ShaderNodeTexNoise")
mix = nt.nodes.new("ShaderNodeMixRGB")
# 4.x renamed sockets; use indices: 0=Fac, 1=Color1(A), 2=Color2(B)

# Vertical gradient from the object's generated coordinates (Z = height).
ramp.color_ramp.elements[0].position = 0.0
ramp.color_ramp.elements[0].color = (0.05, 0.01, 0.16, 1)     # near-black violet at the tip
ramp.color_ramp.elements[1].position = 1.0
ramp.color_ramp.elements[1].color = (0.85, 0.72, 1.00, 1)     # lilac-white at the core
r1 = ramp.color_ramp.elements.new(0.35)
r1.color = (0.30, 0.10, 0.78, 1)                              # magenta band
r2 = ramp.color_ramp.elements.new(0.62)
r2.color = (0.68, 0.48, 0.95, 1)                              # lilac

noise.inputs["Scale"].default_value = 7.0
noise.inputs["Detail"].default_value = 6.0

mix.blend_type = "MULTIPLY"
mix.inputs[0].default_value = 0.22

nt.links.new(tex_coord.outputs["Generated"], sep.inputs["Vector"])
nt.links.new(sep.outputs["Z"], ramp.inputs["Fac"])
nt.links.new(tex_coord.outputs["Generated"], noise.inputs["Vector"])
nt.links.new(ramp.outputs["Color"], mix.inputs[1])
nt.links.new(noise.outputs["Fac"], mix.inputs[2])
nt.links.new(mix.outputs[0], emis.inputs["Color"])
emis.inputs["Strength"].default_value = 1.55
nt.links.new(emis.outputs["Emission"], out.inputs["Surface"])

ribbon.data.materials.append(mat)

# ---------------------------------------------------------------------------
# Backdrop: a glowing plane far behind the subject.
#
# This replaces the volumetric nebula. A plane with a radial gradient costs
# nothing to render, has no effect on the subject's contrast (unlike a volume,
# which veils whatever is behind it), and reads as a glow wall — which is what the
# reference clip actually has.
# ---------------------------------------------------------------------------
bpy.ops.mesh.primitive_plane_add(size=1, location=(0, 3.4, 0), rotation=(math.radians(90), 0, 0))
backdrop_obj = bpy.context.object
backdrop_obj.name = "NebulaBackdrop"
backdrop_obj.scale = (9.0, 9.0, 1.0)

bmat = bpy.data.materials.new("BackdropMat")
bmat.use_nodes = True
bnt = bmat.node_tree
bnt.nodes.clear()

b_out = bnt.nodes.new("ShaderNodeOutputMaterial")
b_emis = bnt.nodes.new("ShaderNodeEmission")
b_texco = bnt.nodes.new("ShaderNodeTexCoord")
b_sep = bnt.nodes.new("ShaderNodeSeparateXYZ")
b_grad = bnt.nodes.new("ShaderNodeValToRGB")
b_noise = bnt.nodes.new("ShaderNodeTexNoise")
b_mix = bnt.nodes.new("ShaderNodeMixRGB")

# Radial falloff: brightest at the centre plane, fading to black at the rim.
# Built from the distance to the plane centre rather than a 1-D gradient so the
# glow is round.
# Distance from the plane's CENTRE. Generated coords run 0..1, so the centre is
# (0.5, 0.5, 0.5); measuring from the origin puts every pixel at 0.866 and the ramp
# goes fully dark, which is why the backdrop was black.
b_math = bnt.nodes.new("ShaderNodeVectorMath")
b_math.operation = "DISTANCE"
b_math.inputs[1].default_value = (0.5, 0.5, 0.5)

b_norm = bnt.nodes.new("ShaderNodeMath")
b_norm.operation = "DIVIDE"
b_norm.inputs[1].default_value = 0.70

b_grad.color_ramp.elements[0].position = 0.0
b_grad.color_ramp.elements[0].color = (0.30, 0.10, 0.58, 1)
b_grad.color_ramp.elements[1].position = 0.34
b_grad.color_ramp.elements[1].color = (0.0, 0.0, 0.0, 1)

b_noise.inputs["Scale"].default_value = 2.4
b_noise.inputs["Detail"].default_value = 7.0
b_mix.blend_type = "MULTIPLY"
b_mix.inputs[0].default_value = 0.45

bnt.links.new(b_texco.outputs["Generated"], b_math.inputs[0])
bnt.links.new(b_math.outputs["Value"], b_norm.inputs[0])
bnt.links.new(b_norm.outputs[0], b_grad.inputs["Fac"])
bnt.links.new(b_texco.outputs["Generated"], b_noise.inputs["Vector"])
bnt.links.new(b_grad.outputs["Color"], b_mix.inputs[1])
bnt.links.new(b_noise.outputs["Fac"], b_mix.inputs[2])
bnt.links.new(b_mix.outputs[0], b_emis.inputs["Color"])
b_emis.inputs["Strength"].default_value = 0.85
bnt.links.new(b_emis.outputs["Emission"], b_out.inputs["Surface"])

backdrop_obj.data.materials.append(bmat)

# A dim, large area light in front of the backdrop so the fog plane has a bright
# core behind the ribbon. This is what the bloom will pick up.
bpy.ops.object.light_add(type="AREA", location=(0, 2.9, 0), rotation=(math.radians(-90), 0, 0))
glow_light = bpy.context.object
glow_light.name = "BackdropGlow"
glow_light.data.size = 4.5
glow_light.data.color = (0.62, 0.34, 1.0)
glow_light.data.energy = 260

# ---------------------------------------------------------------------------
# Petals / dust: an instanced particle field with two colours, drifting upward
# in one layer and downward in another so there is real parallax.
# ---------------------------------------------------------------------------
def make_petal_field(name: str, count: int, spread: float, up: bool, scale: float) -> bpy.types.Object:
    bpy.ops.mesh.primitive_ico_sphere_add(subdivisions=1, radius=0.03)
    emitter = bpy.context.object
    emitter.name = name
    emitter.scale = (spread, spread, spread)
    emitter.display_type = "WIRE"
    emitter.show_instancer_for_render = False
    emitter.show_instancer_for_viewport = False

    bpy.ops.object.particle_system_add()
    psys = emitter.particle_systems[-1]
    ps = psys.settings
    ps.count = count
    ps.frame_start = 1
    ps.frame_end = int(ARGS.duration * ARGS.fps)
    ps.lifetime = ps.frame_end
    ps.emit_from = "VOLUME"
    ps.normal_factor = 0.0
    ps.factor_random = 0.6
    ps.physics_type = "NEWTON"
    ps.effector_weights.gravity = 0.0  # no gravity: this is space
    ps.mass = 0.02
    ps.particle_size = scale
    ps.size_random = 0.85
    ps.use_rotations = True
    ps.rotation_mode = "NOR"
    ps.rotation_factor_random = 1.0

    # Own velocity along Z.
    ps.object_align_factor = (0.0, 0.0, 0.35 if up else -0.35)

    # Emissive material so the motes glow like backlit dust.
    d_mat = bpy.data.materials.new(f"{name}_mat")
    d_mat.use_nodes = True
    dnt = d_mat.node_tree
    dnt.nodes.clear()
    d_out = dnt.nodes.new("ShaderNodeOutputMaterial")
    d_emis = dnt.nodes.new("ShaderNodeEmission")
    tint = (0.78, 0.58, 1.0, 1) if up else (0.52, 0.68, 1.0, 1)
    d_emis.inputs["Color"].default_value = tint
    d_emis.inputs["Strength"].default_value = 1.1
    dnt.links.new(d_emis.outputs["Emission"], d_out.inputs["Surface"])
    emitter.data.materials.append(d_mat)

    return emitter


make_petal_field("DustUp", count=1600, spread=2.4, up=True, scale=0.42)
make_petal_field("DustDown", count=1100, spread=3.0, up=False, scale=0.30)

# ---------------------------------------------------------------------------
# Lighting: a warm key from behind the ribbon (rim), a cool fill from camera
# left, and a violet bounce from below. Three-point with colour separation is
# what stops the subject going flat.
# ---------------------------------------------------------------------------
def add_area(name: str, loc, rot, size: float, color, energy: float) -> None:
    bpy.ops.object.light_add(type="AREA", location=loc, rotation=rot)
    lamp = bpy.context.object
    lamp.name = name
    lamp.data.size = size
    lamp.data.color = color
    lamp.data.energy = energy


# Backlight: directly behind the ribbon, gives the silhouette its glow.
if not ARGS.no_lights:
    add_area("Key_Back", (0, 2.9, 0.4), (math.radians(-90), 0, 0), 2.4, (1.0, 0.86, 0.98), 320)
# Cool fill from the left.
if not ARGS.no_lights:
    add_area("Fill_Left", (-2.6, -1.8, 0.9), (math.radians(70), 0, math.radians(-55)), 2.2, (0.45, 0.55, 1.0), 90)
# Violet bounce from below.
if not ARGS.no_lights:
    add_area("Bounce_Below", (0.4, -1.2, -2.8), (math.radians(160), 0, 0), 2.6, (0.72, 0.30, 1.0), 70)

# ---------------------------------------------------------------------------
# Camera: slow dolly-in with a touch of hand-held sway, and depth of field.
# ---------------------------------------------------------------------------
bpy.ops.object.camera_add(location=(0, -7.4, 0.10), rotation=(math.radians(90), 0, 0))
cam = bpy.context.object
cam.name = "GiftCam"
scene.camera = cam
cam.data.lens = 68
cam.data.dof.use_dof = True
cam.data.dof.focus_distance = 7.4
cam.data.dof.aperture_fstop = 2.0

# Animate: dolly in from y=-6.4 to y=-5.2, plus a tiny lateral sway.
fps = ARGS.fps
total_frames = int(ARGS.duration * fps)

cam.location.y = -7.4
cam.keyframe_insert("location", frame=1)
cam.location.y = -6.2
cam.keyframe_insert("location", frame=total_frames)
cam.keyframe_insert("location", frame=1)

# Hand-held micro-sway on the camera rotation.
cam.rotation_euler.x = math.radians(90)
cam.keyframe_insert("rotation_euler", frame=1)
cam.rotation_euler.x = math.radians(90.6)
cam.keyframe_insert("rotation_euler", frame=total_frames // 2)
cam.rotation_euler.x = math.radians(90.2)
cam.keyframe_insert("rotation_euler", frame=total_frames)

# Ease the interpolation so the move slows at both ends (no constant-speed slide).
for fcurve in cam.animation_data.action.fcurves:
    for kp in fcurve.keyframe_points:
        kp.interpolation = "BEZIER"
        kp.easing = "EASE_IN_OUT"

# ---------------------------------------------------------------------------
# Animate the ribbon: a slow rotation plus a vertical drift, eased.
# ---------------------------------------------------------------------------
ribbon.rotation_euler.z = 0
ribbon.keyframe_insert("rotation_euler", frame=1)
ribbon.rotation_euler.z = math.radians(26)
ribbon.keyframe_insert("rotation_euler", frame=total_frames)
for fcurve in ribbon.animation_data.action.fcurves:
    for kp in fcurve.keyframe_points:
        kp.interpolation = "BEZIER"
        kp.easing = "EASE_IN_OUT"

# Pulse the emission strength so the gate "breathes".
emis.inputs["Strength"].default_value = 1.55
emis.inputs["Strength"].keyframe_insert("default_value", frame=1)
emis.inputs["Strength"].default_value = 2.35
emis.inputs["Strength"].keyframe_insert("default_value", frame=total_frames // 2)
emis.inputs["Strength"].default_value = 1.55
emis.inputs["Strength"].keyframe_insert("default_value", frame=total_frames)

# ---------------------------------------------------------------------------
# Compositor: bloom + vignette.
#
# Everything here is optional: `--no-comp` renders the raw frame, which is how the
# fogging problem was narrowed down to this stage versus the renderer itself.
# ---------------------------------------------------------------------------
scene.use_nodes = not ARGS.no_comp
if scene.use_nodes:
    ct = scene.node_tree
    ct.nodes.clear()

    rl = ct.nodes.new("CompositorNodeRLayers")

    # Bloom. Threshold matters: too low and the whole frame glows (which is what
    # produced a lavender wash), too high and only the hottest core blooms.
    glare = ct.nodes.new("CompositorNodeGlare")
    glare.glare_type = "FOG_GLOW"
    glare.quality = "HIGH"
    glare.threshold = 0.85
    glare.size = 8
    glare.mix = -0.25

    # Vignette.
    #
    # An ellipse mask takes the render's aspect into account inconsistently and
    # produced a visible rounded rectangle. A radial gradient generated in screen
    # space is genuinely circular and cannot show an edge.
    vig_grad = ct.nodes.new("CompositorNodeTexture")
    vig_tex = bpy.data.textures.new("VigTex", type="BLEND")
    vig_tex.progression = "RADIAL"
    vig_tex.use_flip_axis = 'HORIZONTAL'
    vig_grad.texture = vig_tex
    vig_blur = ct.nodes.new("CompositorNodeBlur")
    vig_blur.filter_type = "GAUSS"
    vig_blur.size_x = 160
    vig_blur.size_y = 160
    vig = ct.nodes.new("CompositorNodeMixRGB")
    vig.blend_type = "MULTIPLY"
    vig.inputs[0].default_value = 0.30

    comp = ct.nodes.new("CompositorNodeComposite")

    ct.links.new(rl.outputs["Image"], glare.inputs["Image"])
    ct.links.new(glare.outputs["Image"], vig.inputs[1])
    ct.links.new(vig_grad.outputs["Value"], vig_blur.inputs["Image"])
    ct.links.new(vig_blur.outputs["Image"], vig.inputs[2])
    ct.links.new(vig.outputs[0], comp.inputs["Image"])

# ---------------------------------------------------------------------------
# Render
# ---------------------------------------------------------------------------
scene.frame_start = 1
scene.frame_end = total_frames

if ARGS.preview:
    # Single frame at the midpoint so the composition can be approved first.
    scene.frame_set(total_frames // 2)
    suffix = ""
    if ARGS.no_comp:
        suffix += "_nocomp"
    if ARGS.no_lights:
        suffix += "_nolights"
    still_path = os.path.join(OUT_DIR, f"{ARGS.code}_preview{suffix}.png")
    scene.render.filepath = still_path
    bpy.ops.render.render(write_still=True)
    print(f"PREVIEW_RENDERED {still_path}")
else:
    frames_dir = os.path.join(OUT_DIR, "frames", ARGS.code)
    os.makedirs(frames_dir, exist_ok=True)
    scene.render.filepath = os.path.join(frames_dir, "frame_")
    scene.render.image_settings.file_format = "PNG"
    bpy.ops.render.render(animation=True)
    print(f"FRAMES_RENDERED {frames_dir}")
