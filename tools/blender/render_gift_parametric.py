"""Parametric gift renderer: one scene template, N distinct gift designs.

## Why one parametric script instead of N hand-written scripts

The first gift (`tinhvansac`) proved the pipeline works, but its script hard-codes
one look. A catalogue needs variety, and copy-pasting the scene per gift would mean
fixing every bug N times. Instead the *composition* is shared and each gift supplies
a **design**: a palette, a subject shape, a light rig, and a motion profile.

That is also how a real gift shop works — the same render template, different
assets — and it keeps every design inside parameters that have already been tuned
(the emission range AgX can grade, the thin-backdrop trick, the near-black world).

## Designs shipped

    aurora      vertical aurora curtains, teal→violet, slow sway
    solar       a burning solar ring with corona, orange→white, rotation
    crystal     a faceted crystal spire, ice-blue, internal pulse
    ember       a rising ember column, red→gold, upward drift
    halo        a luminous halo ring with orbiting motes, white-gold
    void        a dark event horizon with an accretion disc, violet→black

## Usage

    blender -b -P render_gift_parametric.py -- --design aurora --preview
    blender -b -P render_gift_parametric.py -- --design aurora --frames 96
    blender -b -P render_gift_parametric.py -- --design all        # batch

Each design writes `out/frames/<code>/frame_0001.png …` exactly like the original
script, so `tools/encode_gift_video.mjs` consumes it unchanged.
"""
from __future__ import annotations

import argparse
import math
import os
import sys

import bpy

# ---------------------------------------------------------------------------
# CLI
# ---------------------------------------------------------------------------
def parse_args() -> argparse.Namespace:
    argv = sys.argv
    argv = argv[argv.index("--") + 1 :] if "--" in argv else []
    p = argparse.ArgumentParser()
    p.add_argument("--design", default="aurora", help="design name, or 'all'")
    p.add_argument("--duration", type=float, default=4.0)
    p.add_argument("--width", type=int, default=1080)
    p.add_argument("--height", type=int, default=1920)
    p.add_argument("--fps", type=int, default=30)
    p.add_argument("--samples", type=int, default=16)
    p.add_argument("--preview", action="store_true")
    p.add_argument("--frames", type=int, default=0, help="override frame count")
    p.add_argument("--percent", type=int, default=50, help="resolution percentage")
    return p.parse_args(argv)


# ---------------------------------------------------------------------------
# Designs
#
# Every colour here was chosen to survive AgX: nothing above ~1.0 in the emission
# channel, because anything brighter clips to flat white and the whole point is the
# gradient. The strongest highlight in each design is the subject core.
# ---------------------------------------------------------------------------
DESIGNS: dict[str, dict] = {
    "aurora": {
        "name": "Cực quang",
        "desc": "Rèm cực quang xanh lục - tím, lung linh, trôi chậm",
        "kind": "curtain",
        "core": (0.30, 0.85, 0.55),
        "edge": (0.18, 0.10, 0.62),
        "glow": (0.20, 0.45, 0.75),
        "shape": {"count": 5, "spread": 0.95, "height": 2.9, "width": 0.55},
        "motion": {"sway": 0.42, "twist": 18.0, "dolly": 0.9},
    },
    "solar": {
        "name": "Nhật hoàn",
        "desc": "Vòng mặt trời cháy rực với vầng nhật hoa",
        "kind": "ring",
        "core": (1.00, 0.72, 0.28),
        "edge": (0.72, 0.18, 0.05),
        "glow": (0.85, 0.42, 0.12),
        "shape": {"radius": 0.40, "tube": 0.052, "count": 3},
        "motion": {"sway": 0.0, "twist": 46.0, "dolly": 0.7},
    },
    "crystal": {
        "name": "Tinh thạch",
        "desc": "Tháp pha lê nhiều mặt, ánh băng lam từ trong",
        "kind": "spire",
        "core": (0.62, 0.88, 1.00),
        "edge": (0.10, 0.26, 0.62),
        "glow": (0.16, 0.42, 0.78),
        "shape": {"facets": 7, "height": 2.6, "base": 0.52},
        "motion": {"sway": 0.0, "twist": 30.0, "dolly": 0.8},
    },
    "ember": {
        "name": "Hồng hoả",
        "desc": "Cột than hồng bay lên, đỏ rực sang vàng",
        "kind": "column",
        "core": (1.00, 0.55, 0.16),
        "edge": (0.62, 0.08, 0.03),
        "glow": (0.90, 0.30, 0.06),
        "shape": {"count": 220, "spread": 0.34, "height": 3.2},
        "motion": {"sway": 0.18, "twist": 12.0, "dolly": 1.0},
    },
    "halo": {
        "name": "Thánh quang",
        "desc": "Vòng hào quang trắng ngà với bụi sáng quay quanh",
        "kind": "halo",
        "core": (1.00, 0.94, 0.80),
        "edge": (0.58, 0.42, 0.12),
        "glow": (0.92, 0.78, 0.42),
        "shape": {"radius": 0.72, "tube": 0.045, "count": 40},
        "motion": {"sway": 0.0, "twist": 30.0, "dolly": 0.6},
    },
    "void": {
        "name": "Hư không",
        "desc": "Chân trời sự kiện với đĩa bồi tụ tím thẫm",
        "kind": "disc",
        "core": (0.72, 0.42, 1.00),
        "edge": (0.22, 0.05, 0.42),
        "glow": (0.42, 0.16, 0.78),
        "shape": {"radius": 0.95, "inner": 0.26, "count": 4},
        "motion": {"sway": 0.0, "twist": 60.0, "dolly": 0.7},
    },
}


# ---------------------------------------------------------------------------
# Scene helpers
# ---------------------------------------------------------------------------
def reset_scene() -> None:
    bpy.ops.object.select_all(action="SELECT")
    bpy.ops.object.delete(use_global=False)
    for block in (bpy.data.meshes, bpy.data.materials, bpy.data.lights,
                  bpy.data.cameras, bpy.data.textures, bpy.data.worlds,
                  bpy.data.node_groups):
        for item in list(block):
            if item.users == 0:
                block.remove(item)


def setup_render(args: argparse.Namespace) -> None:
    scene = bpy.context.scene
    scene.render.engine = "CYCLES"
    scene.render.resolution_x = args.width
    scene.render.resolution_y = args.height
    scene.render.resolution_percentage = args.percent
    scene.render.fps = args.fps
    scene.render.film_transparent = False
    scene.render.image_settings.file_format = "PNG"
    scene.render.image_settings.color_mode = "RGB"

    cy = scene.cycles
    cy.device = "CPU"
    cy.samples = args.samples
    cy.use_denoising = True
    cy.denoiser = "OPENIMAGEDENOISE"
    cy.use_adaptive_sampling = True
    cy.adaptive_threshold = 0.02
    cy.max_bounces = 5
    cy.transparent_max_bounces = 4
    cy.use_fast_gi = True

    # AgX with a slight contrast lift: the grade that makes highlights roll off
    # instead of clipping, which is most of the "film" look.
    scene.view_settings.view_transform = "AgX"
    scene.view_settings.look = "AgX - Medium High Contrast"
    scene.view_settings.exposure = 0.10


def setup_world() -> None:
    """A near-black world.

    Every colour in the frame comes from the subject and its backdrop; a lit world
    would grey out the blacks and make the gifts look like product shots on a
    lightbox instead of objects glowing in the dark.
    """
    w = bpy.data.worlds.new("GiftWorld")
    bpy.context.scene.world = w
    w.use_nodes = True
    nt = w.node_tree
    nt.nodes.clear()
    out = nt.nodes.new("ShaderNodeOutputWorld")
    bg = nt.nodes.new("ShaderNodeBackground")
    bg.inputs["Strength"].default_value = 0.0
    bg.inputs["Color"].default_value = (0.0, 0.0, 0.0, 1)
    nt.links.new(bg.outputs["Background"], out.inputs["Surface"])


def make_emissive_material(name: str, design: dict, gradient_axis: str = "Z") -> bpy.types.Material:
    """Emission material with a core→edge gradient.

    The gradient is what gives the object form: a flat emission reads as a sticker,
    a gradient reads as a lit solid.
    """
    mat = bpy.data.materials.new(name)
    mat.use_nodes = True
    nt = mat.node_tree
    nt.nodes.clear()

    out = nt.nodes.new("ShaderNodeOutputMaterial")
    emis = nt.nodes.new("ShaderNodeEmission")
    tex = nt.nodes.new("ShaderNodeTexCoord")
    sep = nt.nodes.new("ShaderNodeSeparateXYZ")
    ramp = nt.nodes.new("ShaderNodeValToRGB")
    noise = nt.nodes.new("ShaderNodeTexNoise")
    mix = nt.nodes.new("ShaderNodeMixRGB")
    mix.blend_type = "MULTIPLY"
    mix.inputs[0].default_value = 0.18

    # A lit component is what gives the subject FORM.
    #
    # A pure Emission shader has zero response to light, so every facet, edge
    # and curve collapses into a flat silhouette — which is exactly why the
    # first preview looked like coloured stickers. Mixing ~30 % Principled back
    # in lets the rim and fill lights sculpt the surface while the emission
    # still carries the glow.
    bsdf = nt.nodes.new("ShaderNodeBsdfPrincipled")
    bsdf.inputs["Roughness"].default_value = 0.18
    bsdf.inputs["Metallic"].default_value = 0.25
    # Principled v2 socket names differ across Blender versions.
    for socket, value in (("Coat Weight", 0.6), ("Coat Roughness", 0.1),
                          ("Specular IOR Level", 0.85), ("IOR", 1.45)):
        if socket in bsdf.inputs:
            bsdf.inputs[socket].default_value = value
    shader_mix = nt.nodes.new("ShaderNodeMixShader")
    shader_mix.inputs[0].default_value = 0.30  # 30 % lit, 70 % emissive

    ramp.color_ramp.elements[0].position = 0.0
    ramp.color_ramp.elements[0].color = (*design["edge"], 1)
    ramp.color_ramp.elements[1].position = 1.0
    ramp.color_ramp.elements[1].color = (*design["core"], 1)
    mid = ramp.color_ramp.elements.new(0.45)
    mid.color = (*[(a + b) * 0.5 for a, b in zip(design["core"], design["edge"])], 1)

    noise.inputs["Scale"].default_value = 6.0
    noise.inputs["Detail"].default_value = 6.0

    if gradient_axis == "RADIAL":
        # For a flat annulus the meaningful axis is distance from the centre:
        # hot at the inner edge, cold at the rim.
        dist = nt.nodes.new("ShaderNodeVectorMath")
        dist.operation = "LENGTH"
        nt.links.new(tex.outputs["Object"], dist.inputs[0])
        norm = nt.nodes.new("ShaderNodeMath")
        norm.operation = "DIVIDE"
        norm.inputs[1].default_value = max(0.01, design["shape"].get("radius", 1.0))
        nt.links.new(dist.outputs["Value"], norm.inputs[0])
        nt.links.new(norm.outputs[0], ramp.inputs["Fac"])
    else:
        nt.links.new(tex.outputs["Generated"], sep.inputs["Vector"])
        axis_out = sep.outputs["Z"] if gradient_axis == "Z" else sep.outputs["X"]
        nt.links.new(axis_out, ramp.inputs["Fac"])
    nt.links.new(tex.outputs["Generated"], noise.inputs["Vector"])
    nt.links.new(ramp.outputs["Color"], mix.inputs[1])
    nt.links.new(noise.outputs["Fac"], mix.inputs[2])
    nt.links.new(mix.outputs[0], emis.inputs["Color"])
    nt.links.new(mix.outputs[0], bsdf.inputs["Base Color"])
    emis.inputs["Strength"].default_value = 1.5
    nt.links.new(emis.outputs["Emission"], shader_mix.inputs[1])
    nt.links.new(bsdf.outputs["BSDF"], shader_mix.inputs[2])
    nt.links.new(shader_mix.outputs[0], out.inputs["Surface"])

    mat["_emission_node"] = emis.name
    return mat


def add_backdrop(design: dict) -> bpy.types.Object:
    """The glow wall behind the subject.

    A volume was tried first and rejected: any medium dense enough to read as a
    nebula also veils the whole frame. A plane with a radial gradient costs nothing,
    never touches the subject's contrast, and is what the reference clip actually
    has.
    """
    bpy.ops.mesh.primitive_plane_add(size=1, location=(0, 3.2, 0), rotation=(math.radians(90), 0, 0))
    obj = bpy.context.object
    obj.name = "Backdrop"
    obj.scale = (9.0, 9.0, 1.0)

    mat = bpy.data.materials.new("BackdropMat")
    mat.use_nodes = True
    nt = mat.node_tree
    nt.nodes.clear()

    out = nt.nodes.new("ShaderNodeOutputMaterial")
    emis = nt.nodes.new("ShaderNodeEmission")
    tex = nt.nodes.new("ShaderNodeTexCoord")
    dist = nt.nodes.new("ShaderNodeVectorMath")
    dist.operation = "DISTANCE"
    # Generated coords run 0..1, so the plane's centre is (0.5, 0.5, 0.5) — NOT the
    # origin. Measuring from the origin puts every pixel at 0.866 and the ramp goes
    # fully dark (this exact mistake produced a black backdrop once).
    dist.inputs[1].default_value = (0.5, 0.5, 0.5)
    norm = nt.nodes.new("ShaderNodeMath")
    norm.operation = "DIVIDE"
    norm.inputs[1].default_value = 0.70
    ramp = nt.nodes.new("ShaderNodeValToRGB")
    ramp.color_ramp.elements[0].position = 0.0
    ramp.color_ramp.elements[0].color = (*design["glow"], 1)
    ramp.color_ramp.elements[1].position = 0.36
    ramp.color_ramp.elements[1].color = (0.0, 0.0, 0.0, 1)

    nt.links.new(tex.outputs["Generated"], dist.inputs[0])
    nt.links.new(dist.outputs["Value"], norm.inputs[0])
    nt.links.new(norm.outputs[0], ramp.inputs["Fac"])
    nt.links.new(ramp.outputs["Color"], emis.inputs["Color"])
    emis.inputs["Strength"].default_value = 1.1
    nt.links.new(emis.outputs["Emission"], out.inputs["Surface"])

    obj.data.materials.append(mat)
    return obj


def add_dust(design: dict, count: int = 900, spread: float = 2.4, scale: float = 0.38) -> None:
    """Floating motes.

    Two layers moving in opposite directions give real parallax — the single
    strongest depth cue available without a volume.
    """
    for direction, n, tint in (
        ("up", count, design["core"]),
        ("down", int(count * 0.6), design["glow"]),
    ):
        bpy.ops.mesh.primitive_ico_sphere_add(subdivisions=1, radius=0.02)
        emitter = bpy.context.object
        emitter.name = f"Dust_{direction}"
        emitter.scale = (spread, spread, spread)
        emitter.show_instancer_for_render = False
        emitter.show_instancer_for_viewport = False

        bpy.ops.object.particle_system_add()
        ps = emitter.particle_systems[-1].settings
        ps.count = n
        ps.frame_start = 1
        ps.frame_end = 100_000
        ps.lifetime = 100_000
        ps.emit_from = "VOLUME"
        ps.normal_factor = 0.0
        ps.factor_random = 0.7
        ps.physics_type = "NEWTON"
        ps.effector_weights.gravity = 0.0
        ps.particle_size = scale
        ps.size_random = 0.9
        ps.object_align_factor = (0.0, 0.0, 0.22 if direction == "up" else -0.22)

        mat = bpy.data.materials.new(f"DustMat_{direction}")
        mat.use_nodes = True
        nt = mat.node_tree
        nt.nodes.clear()
        d_out = nt.nodes.new("ShaderNodeOutputMaterial")
        d_em = nt.nodes.new("ShaderNodeEmission")
        d_em.inputs["Color"].default_value = (*tint, 1)
        d_em.inputs["Strength"].default_value = 0.85
        nt.links.new(d_em.outputs["Emission"], d_out.inputs["Surface"])
        emitter.data.materials.append(mat)


def add_lights(design: dict) -> None:
    """Three lights: back rim, cool fill, warm bounce.

    Symmetric front lighting is what makes a render look like a product photo; the
    rim from behind is what separates the subject from the backdrop.
    """
    core = design["core"]

    bpy.ops.object.light_add(type="AREA", location=(0, 2.4, 0.3), rotation=(math.radians(-90), 0, 0))
    rim = bpy.context.object
    rim.data.size = 2.6
    rim.data.color = (min(1.0, core[0] * 1.1), min(1.0, core[1] * 1.1), min(1.0, core[2] * 1.1))
    rim.data.energy = 190

    bpy.ops.object.light_add(type="AREA", location=(-2.6, -1.6, 0.7),
                             rotation=(math.radians(72), 0, math.radians(-52)))
    fill = bpy.context.object
    fill.data.size = 2.2
    fill.data.color = (0.42, 0.52, 1.0)
    fill.data.energy = 55

    bpy.ops.object.light_add(type="POINT", location=(0.5, -1.0, -2.4))
    bounce = bpy.context.object
    bounce.data.energy = 22
    bounce.data.color = (0.7, 0.35, 1.0)
    bounce.data.shadow_soft_size = 1.2


def setup_camera(dolly: float) -> bpy.types.Object:
    bpy.ops.object.camera_add(location=(0, -7.4, 0.0), rotation=(math.radians(90), 0, 0))
    cam = bpy.context.object
    cam.data.lens = 70
    cam.data.dof.use_dof = True
    cam.data.dof.focus_distance = 7.4
    cam.data.dof.aperture_fstop = 2.4
    cam["_dolly"] = dolly
    return cam


def animate_camera(cam: bpy.types.Object, frames: int, dolly: float) -> None:
    cam.location.y = -7.4
    cam.keyframe_insert("location", frame=1)
    cam.location.y = -7.4 + dolly
    cam.keyframe_insert("location", frame=frames)
    # A tiny hand-held sway: perfect linear motion is the strongest tell of a
    # machine render.
    cam.rotation_euler.x = math.radians(90)
    cam.keyframe_insert("rotation_euler", frame=1)
    cam.rotation_euler.x = math.radians(90.5)
    cam.keyframe_insert("rotation_euler", frame=frames // 2)
    cam.rotation_euler.x = math.radians(90.15)
    cam.keyframe_insert("rotation_euler", frame=frames)
    for fc in cam.animation_data.action.fcurves:
        for kp in fc.keyframe_points:
            kp.interpolation = "BEZIER"
            kp.easing = "EASE_IN_OUT"


def animate_rotation(obj: bpy.types.Object, frames: int, degrees: float, axis: str = "Z") -> None:
    setattr(obj.rotation_euler, {"Z": "z", "X": "x", "Y": "y"}[axis], 0.0)
    obj.keyframe_insert("rotation_euler", frame=1)
    setattr(obj.rotation_euler, {"Z": "z", "X": "x", "Y": "y"}[axis], math.radians(degrees))
    obj.keyframe_insert("rotation_euler", frame=frames)
    for fc in obj.animation_data.action.fcurves:
        for kp in fc.keyframe_points:
            kp.interpolation = "BEZIER"
            kp.easing = "EASE_IN_OUT"


# ---------------------------------------------------------------------------
# Subject builders — one per `kind`
# ---------------------------------------------------------------------------
def build_curtain(design: dict, mat: bpy.types.Material) -> list[bpy.types.Object]:
    """Vertical aurora curtains: tall ribbons of varying width and phase."""
    shape = design["shape"]
    objs = []
    count = shape["count"]
    for i in range(count):
        segs_h, segs_w = 48, 6
        h = shape["height"] * (0.82 + 0.18 * math.sin(i * 1.7))
        w = shape["width"] * (0.72 + 0.28 * math.cos(i * 2.1))
        x0 = (i - (count - 1) / 2.0) * shape["spread"] * 0.42

        verts, faces = [], []
        for a in range(segs_h + 1):
            u = a / segs_h
            env = math.sin(math.pi * u) ** 0.7
            ripple = math.sin(u * math.pi * (3.0 + i * 0.7) + i) * w * 0.30
            for b in range(segs_w + 1):
                v = b / segs_w
                x = x0 + ripple + (v - 0.5) * w * env + math.sin(u * 6.0 + i) * 0.10
                y = math.sin(v * math.pi) * 0.10 * env + i * 0.12
                z = (u - 0.5) * h
                verts.append((x, y, z))
        stride = segs_w + 1
        for a in range(segs_h):
            for b in range(segs_w):
                p = a * stride + b
                faces.append((p, p + stride, p + 1))
                faces.append((p + stride, p + stride + 1, p + 1))

        mesh = bpy.data.meshes.new(f"Curtain{i}")
        mesh.from_pydata(verts, [], faces)
        mesh.update()
        obj = bpy.data.objects.new(f"Curtain{i}", mesh)
        bpy.context.collection.objects.link(obj)
        obj.data.materials.append(mat)
        bpy.ops.object.select_all(action="DESELECT")
        obj.select_set(True)
        bpy.context.view_layer.objects.active = obj
        bpy.ops.object.shade_smooth()
        objs.append(obj)
    return objs


def build_ring(design: dict, mat: bpy.types.Material) -> list[bpy.types.Object]:
    """A solar ring: a torus plus a larger, dimmer corona ring behind it."""
    shape = design["shape"]
    objs = []
    for i in range(shape["count"]):
        # Additive, small spacing: a multiplicative factor on a 0.9-unit
        # radius pushed the outer ring outside the frame.
        r = shape["radius"] * (1.0 + i * 0.26)
        tube = shape["tube"] * (1.0 - i * 0.16)
        bpy.ops.mesh.primitive_torus_add(
            major_radius=r, minor_radius=tube,
            major_segments=96, minor_segments=16,
            location=(0, 0, 0),
            rotation=(math.radians(72 + i * 6), math.radians(i * 12), 0),
        )
        obj = bpy.context.object
        obj.name = f"Ring{i}"
        obj.data.materials.append(mat)
        bpy.ops.object.shade_smooth()
        objs.append(obj)
    return objs


def build_spire(design: dict, mat: bpy.types.Material) -> list[bpy.types.Object]:
    """A faceted crystal spire: an N-sided prism tapering to a point, plus a base."""
    shape = design["shape"]
    n = shape["facets"]
    h = shape["height"]
    base = shape["base"]

    verts = [(0.0, 0.0, h * 0.62)]  # apex
    ring_z = [-0.5 * h, -0.18 * h, 0.10 * h, 0.34 * h]
    ring_r = [base * 0.62, base, base * 0.86, base * 0.46]
    for z, r in zip(ring_z, ring_r):
        for k in range(n):
            ang = (k / n) * math.tau
            verts.append((math.cos(ang) * r, math.sin(ang) * r, z))
    verts.append((0.0, 0.0, -0.5 * h - base * 0.28))  # base point

    faces = []
    base_idx = 1
    for ring in range(len(ring_z) - 1):
        for k in range(n):
            a = base_idx + ring * n + k
            b = base_idx + ring * n + (k + 1) % n
            c = base_idx + (ring + 1) * n + (k + 1) % n
            d = base_idx + (ring + 1) * n + k
            faces.append((a, b, c, d))
    apex = 0
    for k in range(n):
        faces.append((apex, base_idx + (len(ring_z) - 1) * n + k,
                      base_idx + (len(ring_z) - 1) * n + (k + 1) % n))
    base_pt = len(verts) - 1
    for k in range(n):
        faces.append((base_pt, base_idx + (k + 1) % n, base_idx + k))

    mesh = bpy.data.meshes.new("Spire")
    mesh.from_pydata(verts, [], faces)
    mesh.update()
    obj = bpy.data.objects.new("Spire", mesh)
    bpy.context.collection.objects.link(obj)
    obj.data.materials.append(mat)
    # Flat shading on purpose: crystal facets must read as facets. With the
    # lit component in the material each facet now catches the rim light at a
    # different angle, which is what makes it read as a crystal, not a cone.
    for poly in mesh.polygons:
        poly.use_smooth = False

    # A bevel rounds the edges just enough for a highlight to run along them —
    # real stone is never perfectly sharp, and that highlight is the cue.
    bev = obj.modifiers.new("bevel", "BEVEL")
    bev.width = 0.012
    bev.segments = 2
    bev.limit_method = "ANGLE"

    return [obj]


def build_column(design: dict, mat: bpy.types.Material) -> list[bpy.types.Object]:
    """A rising column of embers: many small emissive shards in a loose spiral."""
    shape = design["shape"]
    objs = []
    count = shape["count"]
    verts, faces = [], []
    for i in range(count):
        u = (i / count) * 2.0 - 1.0
        ang = i * 0.55
        # A tight helix: the radius stays inside the column so the shards
        # read as a rising stream rather than scattered confetti.
        radius = shape["spread"] * (0.18 + 0.42 * abs(math.sin(i * 0.37)))
        x = math.cos(ang) * radius
        y = math.sin(ang) * radius * 0.35
        z = u * shape["height"] * 0.5

        s = 0.012 + 0.020 * abs(math.sin(i * 1.3))
        base_pt = len(verts)
        verts.extend([
            (x, y, z + s * 1.6),
            (x - s, y - s, z - s),
            (x + s, y - s, z - s),
            (x + s, y + s, z - s),
            (x - s, y + s, z - s),
        ])
        faces.extend([
            (base_pt, base_pt + 1, base_pt + 2),
            (base_pt, base_pt + 2, base_pt + 3),
            (base_pt, base_pt + 3, base_pt + 4),
            (base_pt, base_pt + 4, base_pt + 1),
        ])

    mesh = bpy.data.meshes.new("Embers")
    mesh.from_pydata(verts, [], faces)
    mesh.update()
    obj = bpy.data.objects.new("Embers", mesh)
    bpy.context.collection.objects.link(obj)
    obj.data.materials.append(mat)
    return [obj]


def build_halo(design: dict, mat: bpy.types.Material) -> list[bpy.types.Object]:
    """A halo ring plus a shell of small orbiting motes."""
    shape = design["shape"]
    bpy.ops.mesh.primitive_torus_add(
        major_radius=shape["radius"], minor_radius=shape["tube"],
        major_segments=128, minor_segments=12,
    )
    ring = bpy.context.object
    ring.name = "Halo"
    ring.data.materials.append(mat)
    bpy.ops.object.shade_smooth()
    ring.rotation_euler = (math.radians(78), 0, 0)

    # Orbiting motes distributed on a sphere around the ring.
    count = shape["count"]
    verts, faces = [], []
    for i in range(count):
        golden = math.pi * (3.0 - math.sqrt(5.0))
        y = 1.0 - (i / (count - 1)) * 2.0
        r = math.sqrt(max(0.0, 1.0 - y * y))
        theta = golden * i
        dist = shape["radius"] * 1.55
        x, z = math.cos(theta) * r * dist, math.sin(theta) * r * dist
        yy = y * dist * 0.55

        # Smaller motes: at 0.028 they read as solid pyramids; at 0.011
        # they read as points of light, which is what they are.
        s = 0.011
        b = len(verts)
        verts.extend([
            (x, yy, z + s * 1.7), (x - s, yy - s, z - s), (x + s, yy - s, z - s),
            (x + s, yy + s, z - s), (x - s, yy + s, z - s),
        ])
        faces.extend([
            (b, b + 1, b + 2), (b, b + 2, b + 3), (b, b + 3, b + 4), (b, b + 4, b + 1),
        ])

    mesh = bpy.data.meshes.new("HaloMotes")
    mesh.from_pydata(verts, [], faces)
    mesh.update()
    motes = bpy.data.objects.new("HaloMotes", mesh)
    bpy.context.collection.objects.link(motes)
    motes.data.materials.append(mat)
    return [ring, motes]


def build_disc(design: dict, mat: bpy.types.Material) -> list[bpy.types.Object]:
    """An accretion disc: ONE continuous annulus, seen nearly edge-on.

    Built as a single annular mesh rather than concentric tori — independent rings
    produce visible bullseye banding, whereas a real disc is one surface whose
    brightness falls off with radius.

    Orientation is the subtle part. `primitive_torus_add` lies in the XY plane, so a
    large X rotation still presents a circular profile to a camera on −Y. An
    accretion disc is a flat annulus seen almost edge-on, i.e. rotated ~78° so it is
    nearly in the XZ plane.
    """
    shape = design["shape"]
    inner = shape["inner"]
    outer = shape["radius"]
    segs_r = 44          # radial segments
    segs_a = 160         # angular segments

    verts: list[tuple[float, float, float]] = []
    faces: list[tuple[int, ...]] = []

    for i in range(segs_r + 1):
        t = i / segs_r
        # Slight vertical flare at the rim so the disc has thickness in perspective.
        z = math.sin(t * math.pi) * 0.020
        r = inner + (outer - inner) * t
        for j in range(segs_a):
            ang = (j / segs_a) * math.tau
            # A tiny wobble keeps the rim from being a perfect machine circle.
            rw = r * (1.0 + 0.006 * math.sin(ang * 5.0 + t * 3.0))
            verts.append((math.cos(ang) * rw, math.sin(ang) * rw, z))

    for i in range(segs_r):
        for j in range(segs_a):
            a = i * segs_a + j
            b = i * segs_a + (j + 1) % segs_a
            c = (i + 1) * segs_a + (j + 1) % segs_a
            d = (i + 1) * segs_a + j
            faces.append((a, b, c, d))

    mesh = bpy.data.meshes.new("AccretionDisc")
    mesh.from_pydata(verts, [], faces)
    mesh.update()
    obj = bpy.data.objects.new("AccretionDisc", mesh)
    bpy.context.collection.objects.link(obj)
    obj.data.materials.append(mat)

    # Nearly edge-on: 78° from the XY plane puts the disc almost into the view plane
    # as a thin ellipse, which is the shot everyone recognises as a black hole.
    # Shallow viewing angle: at 18 deg from edge-on the annulus collapses into a
    # thin ellipse, which is the shot that reads as a black hole. Face-on (the
    # previous 78 deg) just looks like an oval plate.
    obj.rotation_euler = (math.radians(18), 0, math.radians(-14))

    bpy.ops.object.select_all(action="DESELECT")
    obj.select_set(True)
    bpy.context.view_layer.objects.active = obj
    bpy.ops.object.shade_smooth()

    # The event horizon: a black sphere sitting in the hole. Not a material trick —
    # it must actually occlude the far side of the disc.
    bpy.ops.mesh.primitive_uv_sphere_add(radius=inner * 1.05, location=(0, 0, 0))
    horizon = bpy.context.object
    horizon.name = "Horizon"
    hmat = bpy.data.materials.new("HorizonMat")
    hmat.use_nodes = True
    hnt = hmat.node_tree
    hnt.nodes.clear()
    h_out = hnt.nodes.new("ShaderNodeOutputMaterial")
    h_bsdf = hnt.nodes.new("ShaderNodeBsdfPrincipled")
    h_bsdf.inputs["Base Color"].default_value = (0, 0, 0, 1)
    h_bsdf.inputs["Roughness"].default_value = 1.0
    h_bsdf.inputs["Specular IOR Level"].default_value = 0.0
    hnt.links.new(h_bsdf.outputs["BSDF"], h_out.inputs["Surface"])
    horizon.data.materials.append(hmat)
    bpy.ops.object.shade_smooth()

    return [obj, horizon]


BUILDERS = {
    "curtain": build_curtain,
    "ring": build_ring,
    "spire": build_spire,
    "column": build_column,
    "halo": build_halo,
    "disc": build_disc,
}


# ---------------------------------------------------------------------------
# Compositor
# ---------------------------------------------------------------------------
def setup_compositor() -> None:
    scene = bpy.context.scene
    scene.use_nodes = True
    ct = scene.node_tree
    ct.nodes.clear()

    rl = ct.nodes.new("CompositorNodeRLayers")

    # Bloom. The threshold matters: too low and the whole frame glows (which is how
    # a lavender wash happened once), too high and only the core blooms.
    glare = ct.nodes.new("CompositorNodeGlare")
    glare.glare_type = "FOG_GLOW"
    glare.quality = "HIGH"
    glare.threshold = 0.90
    glare.size = 8
    glare.mix = -0.40

    # Vignette from a radial blend texture, not an ellipse mask: the mask does not
    # respect a 9:16 aspect and shows a visible rounded rectangle.
    grad = ct.nodes.new("CompositorNodeTexture")
    tex = bpy.data.textures.new("VigTex", type="BLEND")
    tex.progression = "RADIAL"
    grad.texture = tex
    blur = ct.nodes.new("CompositorNodeBlur")
    blur.filter_type = "GAUSS"
    blur.size_x = 160
    blur.size_y = 160
    vig = ct.nodes.new("CompositorNodeMixRGB")
    vig.blend_type = "MULTIPLY"
    vig.inputs[0].default_value = 0.32

    comp = ct.nodes.new("CompositorNodeComposite")

    ct.links.new(rl.outputs["Image"], glare.inputs["Image"])
    ct.links.new(glare.outputs["Image"], vig.inputs[1])
    ct.links.new(grad.outputs["Value"], blur.inputs["Image"])
    ct.links.new(blur.outputs["Image"], vig.inputs[2])
    ct.links.new(vig.outputs[0], comp.inputs["Image"])


# ---------------------------------------------------------------------------
# One design
# ---------------------------------------------------------------------------
def render_design(code: str, design: dict, args: argparse.Namespace) -> str:
    reset_scene()
    setup_render(args)
    setup_world()

    frames = args.frames or int(args.duration * args.fps)
    bpy.context.scene.frame_start = 1
    bpy.context.scene.frame_end = frames

    add_backdrop(design)
    add_lights(design)

    axis = "RADIAL" if design["kind"] == "disc" else "Z"
    mat = make_emissive_material(f"{code}_mat", design, gradient_axis=axis)
    builder = BUILDERS[design["kind"]]
    subjects = builder(design, mat)
    for obj in subjects:
        obj["_gift_subject"] = True

    add_dust(design)

    cam = setup_camera(design["motion"]["dolly"])
    bpy.context.scene.camera = cam
    animate_camera(cam, frames, design["motion"]["dolly"])

    if design["motion"]["twist"] > 0 and subjects:
        animate_rotation(subjects[0], frames, design["motion"]["twist"])

    if design["motion"]["sway"] > 0:
        for idx, obj in enumerate(subjects):
            obj.keyframe_insert("location", frame=1)
            obj.location.x = math.sin(idx) * design["motion"]["sway"] * 0.35
            obj.keyframe_insert("location", frame=frames // 2)
            obj.location.x = 0.0
            obj.keyframe_insert("location", frame=frames)
            for fc in obj.animation_data.action.fcurves:
                for kp in fc.keyframe_points:
                    kp.interpolation = "BEZIER"
                    kp.easing = "EASE_IN_OUT"

    setup_compositor()

    if args.preview:
        bpy.context.scene.frame_set(frames // 2)
        path = os.path.join(ROOT, "out", f"{code}_preview.png")
        bpy.context.scene.render.filepath = path
        bpy.ops.render.render(write_still=True)
        return path

    out_dir = os.path.join(ROOT, "out", "frames", code)
    os.makedirs(out_dir, exist_ok=True)
    bpy.context.scene.render.filepath = os.path.join(out_dir, "frame_")
    bpy.ops.render.render(animation=True)
    return out_dir


ROOT = r"C:\Users\dunuk\Documents\deepseek-harness\default-workspace\DNK-Radio-v3.3.0"


def main() -> None:
    args = parse_args()
    if args.design == "all":
        names = list(DESIGNS)
    else:
        names = [args.design]
    for code in names:
        if code not in DESIGNS:
            print(f"UNKNOWN_DESIGN {code}", file=sys.stderr)
            continue
        d = DESIGNS[code]
        print(f"=== {code} ({d['name']}) kind={d['kind']} ===", flush=True)
        path = render_design(code, d, args)
        print(f"RENDERED {code} -> {path}", flush=True)


if __name__ == "__main__":
    main()
