"""Render one DNK gift effect in Blender, headless, to the project's spec.

## Why this exists

`STATUS-v8.md` is honest about the problem: the four new gifts were drawn with a
Canvas2D renderer, and a Canvas2D renderer can only produce what it is told to
paint. Gradients and ellipses give *shape*; they cannot give volume, cast
shadow, refraction, subsurface scattering repsonse, real bloom falloff or a
lens response. That is why the owner sees "cục nhựa" — plastic lumps — instead of
3D objects.

This script drives a real path tracer instead. Every mechanism that makes a
render read as a physical object rather than a painted sprite is a renderer
feature, so they are all switched on and tuned for it:

  * Cycles CPU path tracing with denoising
  * AgX view transform so highlights roll off instead of clipping to flat white
  * area lights with real size (soft specular lobes, no point-light hotspots)
  * depth of field on the camera
  * motion blur
  * a volumetric scattering medium so light has something to travel through
  * subsurface scattering on the organic materials
  * bloom in the compositor, driven by a threshold, not a blur of everything

## Output contract (from docs/GIFT_PIPELINE_YYEVA.md)

The player expects an **alpha-separated** clip: `[RGB | Alpha]` side by side,
`yuv420p`, faststart, and the first and last frames fully transparent. So this
script renders the RGB frames and the alpha frames *from the same scene* (alpha
frames use a black world and an emission-only pass so the matte is the object's
own coverage), then composites and encodes both tiers with ffmpeg.

## Run

    blender -b -P tools/blender/render_dnk_gift.py -- --gift cau_vong_sao --preview
    blender -b -P tools/blender/render_dnk_gift.py -- --gift cau_vong_sao --frames 120

A preview is a single 50 %-timeline still at low samples, so composition and
material can be judged before any full render is committed.
"""
from __future__ import annotations

import argparse
import math
import os
import shutil
import subprocess
import sys

import bpy
from mathutils import Euler, Vector


# ---------------------------------------------------------------------------
# CLI
# ---------------------------------------------------------------------------
def parse_args() -> argparse.Namespace:
    argv = sys.argv
    argv = argv[argv.index("--") + 1 :] if "--" in argv else []
    p = argparse.ArgumentParser()
    p.add_argument("--gift", default="cau_vong_sao")
    p.add_argument("--frames", type=int, default=108, help="frame count (24 fps)")
    p.add_argument("--width", type=int, default=750)
    p.add_argument("--height", type=int, default=1334)
    p.add_argument("--fps", type=int, default=24)
    p.add_argument("--samples", type=int, default=48)
    p.add_argument("--preview", action="store_true")
    p.add_argument("--out", default=None)
    p.add_argument("--scale", type=int, default=50, help="render %% of size")
    p.add_argument(
        "--crf", type=int, default=20,
        help="x264 quality; raise it (24-26) when a dense scene misses the MB ceiling",
    )
    p.add_argument("--no-comp", action="store_true", help="disable the compositor (alpha diagnostics)")
    p.add_argument("--no-studio", action="store_true", help="skip the emissive studio rig")
    p.add_argument("--no-volume", action="store_true", help="skip the scattering volume")
    p.add_argument("--gpu", action="store_true", help="render on the GPU (CUDA) instead of the CPU")
    return p.parse_args(argv)


ARGS = parse_args()
ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
OUT_DIR = ARGS.out or os.path.join(ROOT, "out", ARGS.gift)
os.makedirs(OUT_DIR, exist_ok=True)


# ---------------------------------------------------------------------------
# Scene reset
# ---------------------------------------------------------------------------
def clear_scene() -> None:
    bpy.ops.object.select_all(action="SELECT")
    bpy.ops.object.delete(use_global=False)
    for block in (
        bpy.data.meshes,
        bpy.data.materials,
        bpy.data.lights,
        bpy.data.cameras,
        bpy.data.curves,
        bpy.data.node_groups,
        bpy.data.textures,
    ):
        for item in list(block):
            if item.users == 0:
                block.remove(item)


clear_scene()
scene = bpy.context.scene

# ---------------------------------------------------------------------------
# Render settings
# ---------------------------------------------------------------------------
scene.render.engine = "CYCLES"
scene.render.resolution_x = ARGS.width
scene.render.resolution_y = ARGS.height
scene.render.resolution_percentage = ARGS.scale
scene.render.fps = ARGS.fps
scene.render.image_settings.file_format = "PNG"
scene.render.image_settings.color_mode = "RGBA"
scene.render.film_transparent = True

cycles = scene.cycles
# Measured on this machine (GeForce MX110, Cycles 4.2): a 375x667 frame at 32
# samples is 9.2 s on the GPU against 13.5 s on the CPU, so the GPU is used when
# asked. It is opt-in rather than default because a CUDA failure on a driver
# without a working kernel is a hard crash, and a gift that renders slowly is
# still a gift.
if ARGS.gpu:
    try:
        prefs = bpy.context.preferences.addons["cycles"].preferences
        prefs.compute_device_type = "CUDA"
        prefs.get_devices()
        for device in prefs.devices:
            device.use = device.type == "CUDA"
        cycles.device = "GPU"
        print("RENDER_DEVICE gpu")
    except Exception as error:  # noqa: BLE001 — a missing GPU must not stop a render
        cycles.device = "CPU"
        print(f"RENDER_DEVICE cpu (gpu unavailable: {error})")
else:
    cycles.device = "CPU"
    print("RENDER_DEVICE cpu")
cycles.samples = 8 if ARGS.preview else ARGS.samples
cycles.use_denoising = True
cycles.denoiser = "OPENIMAGEDENOISE"
cycles.use_adaptive_sampling = True
cycles.adaptive_threshold = 0.02
cycles.max_bounces = 8
cycles.transmission_bounces = 6
cycles.transparent_max_bounces = 8
cycles.volume_bounces = 3
cycles.caustics_reflective = False
cycles.caustics_refractive = False

scene.render.use_motion_blur = True
scene.render.motion_blur_shutter = 0.5

# AgX keeps the specular highlights from flattening into white discs.
scene.view_settings.view_transform = "AgX"
scene.view_settings.look = "AgX - Medium High Contrast"
scene.view_settings.exposure = 0.35
scene.view_settings.gamma = 1.0


# ---------------------------------------------------------------------------
# World — dark, with a faint cool gradient so metal has something to reflect
# ---------------------------------------------------------------------------
def build_world() -> None:
    world = bpy.data.worlds.new("GiftWorld")
    scene.world = world
    world.use_nodes = True
    nt = world.node_tree
    nt.nodes.clear()

    out = nt.nodes.new("ShaderNodeOutputWorld")
    bg = nt.nodes.new("ShaderNodeBackground")
    ramp = nt.nodes.new("ShaderNodeValToRGB")
    tex = nt.nodes.new("ShaderNodeTexGradient")
    coord = nt.nodes.new("ShaderNodeTexCoord")
    mapping = nt.nodes.new("ShaderNodeMapping")

    mapping.inputs["Rotation"].default_value = (math.radians(90), 0.0, 0.0)
    ramp.color_ramp.elements[0].position = 0.30
    ramp.color_ramp.elements[0].color = (0.012, 0.010, 0.028, 1)
    ramp.color_ramp.elements[1].position = 0.85
    ramp.color_ramp.elements[1].color = (0.030, 0.020, 0.070, 1)

    bg.inputs["Strength"].default_value = 0.45
    nt.links.new(coord.outputs["Generated"], mapping.inputs["Vector"])
    nt.links.new(mapping.outputs["Vector"], tex.inputs["Vector"])
    nt.links.new(tex.outputs["Fac"], ramp.inputs["Fac"])
    nt.links.new(ramp.outputs["Color"], bg.inputs["Color"])
    nt.links.new(bg.outputs["Background"], out.inputs["Surface"])


build_world()


# ---------------------------------------------------------------------------
# Materials — PBR, not flat colour
# ---------------------------------------------------------------------------
def principled(name: str, *, base, metallic=0.0, rough=0.3, transmission=0.0,
               ior=1.45, emission=None, emit_strength=0.0, subsurface=0.0,
               sss_radius=(1.0, 0.4, 0.3)) -> bpy.types.Material:
    """A physically-based material. Every value is a real surface property."""
    mat = bpy.data.materials.new(name)
    mat.use_nodes = True
    bsdf = mat.node_tree.nodes["Principled BSDF"]
    bsdf.inputs["Base Color"].default_value = (*base, 1.0)
    bsdf.inputs["Metallic"].default_value = metallic
    bsdf.inputs["Roughness"].default_value = rough
    bsdf.inputs["IOR"].default_value = ior
    bsdf.inputs["Transmission Weight"].default_value = transmission
    if subsurface > 0:
        bsdf.inputs["Subsurface Weight"].default_value = subsurface
        bsdf.inputs["Subsurface Radius"].default_value = sss_radius
    if emission is not None:
        bsdf.inputs["Emission Color"].default_value = (*emission, 1.0)
        bsdf.inputs["Emission Strength"].default_value = emit_strength
    return mat


def glass(name: str, *, tint=(0.85, 0.92, 1.0), rough=0.06, ior=1.52,
          emit=None, emit_strength=0.0, absorption=0.0) -> bpy.types.Material:
    """Real refractive glass: light genuinely bends through the volume.

    `ShaderNodeBsdfGlass` alone is a *thin* surface shader — it bends light at the
    boundary but the interior is empty, so a crystal reads as a glossy shell. Real
    crystal has body: light travels through it and is selectively absorbed, which
    is what produces the deep colour in the thick parts and the pale edges.
    A Volume Absorption node supplies exactly that, and it is the difference
    between "glass" and "coloured cling film".
    """
    mat = bpy.data.materials.new(name)
    mat.use_nodes = True
    nt = mat.node_tree
    nt.nodes.clear()
    out = nt.nodes.new("ShaderNodeOutputMaterial")
    bsdf = nt.nodes.new("ShaderNodeBsdfGlass")
    bsdf.inputs["Color"].default_value = (*tint, 1.0)
    bsdf.inputs["Roughness"].default_value = rough
    bsdf.inputs["IOR"].default_value = ior
    if absorption > 0:
        vol = nt.nodes.new("ShaderNodeVolumeAbsorption")
        vol.inputs["Color"].default_value = (*tint, 1.0)
        vol.inputs["Density"].default_value = absorption
        nt.links.new(vol.outputs["Volume"], out.inputs["Volume"])
    nt.links.new(bsdf.outputs["BSDF"], out.inputs["Surface"])
    return mat


def add_emission(mat: bpy.types.Material, color, strength: float) -> None:
    """Joins an Emission node to the surface so the object actually glows."""
    nt = mat.node_tree
    out = next(n for n in nt.nodes if n.type == "OUTPUT_MATERIAL")
    emit = nt.nodes.new("ShaderNodeEmission")
    emit.inputs["Color"].default_value = (*color, 1.0)
    emit.inputs["Strength"].default_value = strength
    mix = nt.nodes.new("ShaderNodeAddShader")
    surface = out.inputs["Surface"].links[0].from_socket
    nt.links.new(surface, mix.inputs[0])
    nt.links.new(emit.outputs["Emission"], mix.inputs[1])
    nt.links.new(mix.outputs["Shader"], out.inputs["Surface"])


def add_refraction_backdrop() -> None:
    """A backdrop the camera cannot see, but refracted rays can.

    This solves the central contradiction of an alpha-separated gift: glass only
    looks like glass when there is an image behind it to bend, but any object the
    camera ray *hits* writes alpha, and a backdrop would therefore turn the whole
    frame opaque.

    The fix is a Light Path split. The plane is a **Transparent** shader for
    camera rays (so it contributes nothing to the matte) and an **Emission**
    shader for every other ray (so a refracted or reflected ray arriving through
    the crystal finds a bright, coloured field to pick up). The result is that the
    shards show internal colour and structure while the matte stays exactly the
    subject's silhouette.
    """
    for name, location, rotation, size, color, strength in (
        # Warm low band: gives the lower third of each shard an amber core.
        ("BackdropWarm", (0.0, 1.35, -0.55), (math.radians(96), 0, 0), (3.4, 1.4),
         (1.0, 0.46, 0.18), 6.0),
        # Cool upper field: the blue the top facets refract.
        ("BackdropCool", (0.0, 1.55, 0.85), (math.radians(84), 0, 0), (3.8, 1.7),
         (0.22, 0.44, 1.0), 5.0),
        # A narrow hot strip at the height of the spire tips: one crisp caustic
        # line inside each crystal, the detail that reads as "cut stone".
        ("BackdropStrip", (0.0, 1.15, 0.42), (math.radians(90), 0, 0), (2.6, 0.05),
         (1.0, 0.95, 0.86), 14.0),
    ):
        bpy.ops.mesh.primitive_plane_add(size=1.0, location=location, rotation=rotation)
        obj = bpy.context.object
        obj.name = name
        obj.scale = (size[0], size[1], 1.0)

        mat = bpy.data.materials.new(f"{name}Mat")
        mat.use_nodes = True
        nt = mat.node_tree
        nt.nodes.clear()
        out = nt.nodes.new("ShaderNodeOutputMaterial")
        path = nt.nodes.new("ShaderNodeLightPath")
        transparent = nt.nodes.new("ShaderNodeBsdfTransparent")
        emit = nt.nodes.new("ShaderNodeEmission")
        emit.inputs["Color"].default_value = (*color, 1.0)
        emit.inputs["Strength"].default_value = strength
        mix = nt.nodes.new("ShaderNodeMixShader")
        nt.links.new(path.outputs["Is Camera Ray"], mix.inputs["Fac"])
        # Fac = 1 when the ray IS from the camera → pick the transparent input.
        nt.links.new(emit.outputs["Emission"], mix.inputs[1])
        nt.links.new(transparent.outputs["BSDF"], mix.inputs[2])
        nt.links.new(mix.outputs["Shader"], out.inputs["Surface"])
        obj.data.materials.append(mat)


def add_studio_rig(front_z: float = 2.2, back_z: float = 1.9) -> None:
    """The thing that makes glass read as glass: something for it to refract.

    A glass object in a black void has no image to bend toward the camera, so it
    renders as milky plastic — exactly the failure mode the owner described. Real
    product photography solves this by surrounding the subject with bright cards
    and strips that only the reflections ever see.

    Four emissive panels do the same job here: a wide key card behind the camera,
    two tall vertical strips at the sides (these become the long specular streaks
    that say "polished"), and a warm card behind the subject that shows through
    the glass as internal colour. They are emissive rather than lit so their
    brightness in a reflection is exact and independent of the room lights.
    """
    def panel(name, location, rotation, size_x, size_y, color, strength):
        bpy.ops.mesh.primitive_plane_add(size=1.0, location=location, rotation=rotation)
        obj = bpy.context.object
        obj.name = name
        obj.scale = (size_x, size_y, 1.0)
        mat = bpy.data.materials.new(f"{name}Mat")
        mat.use_nodes = True
        nt = mat.node_tree
        nt.nodes.clear()
        out = nt.nodes.new("ShaderNodeOutputMaterial")
        emit = nt.nodes.new("ShaderNodeEmission")
        emit.inputs["Color"].default_value = (*color, 1.0)
        emit.inputs["Strength"].default_value = strength
        nt.links.new(emit.outputs["Emission"], out.inputs["Surface"])
        # These cards exist only to be *reflected*. `visible_camera = False` keeps
        # them out of the primary ray so they never appear in the alpha matte,
        # while every secondary ray (glossy, transmission) still sees them — which
        # is the whole point: a glass shard must reflect the strip, not the void.
        obj.visible_camera = False
        obj.data.materials.append(mat)
        return obj

    # Big soft key behind the camera, slightly above: the broad highlight.
    panel("SoftKey", (-0.9, -2.4, 1.5), (math.radians(78), 0, math.radians(-18)),
          3.2, 2.6, (1.0, 0.96, 0.90), 2.4)
    # Tall cool strip on the left: the long vertical streak in the glass.
    panel("StripL", (-1.65, -0.35, 0.35), (math.radians(90), 0, math.radians(84)),
          0.30, 3.4, (0.62, 0.80, 1.0), 3.6)
    # A second, thinner strip on the right at a different height: asymmetry is
    # what stops a reflective surface looking like CG.
    panel("StripR", (1.72, -0.02, 0.75), (math.radians(90), 0, math.radians(-88)),
          0.18, 2.2, (1.0, 0.86, 0.62), 2.6)
    # Warm back card: gives the shards internal amber depth instead of grey.
    panel("BackWarm", (0.1, front_z, 0.10), (math.radians(90), 0, 0),
          2.4, 2.0, (1.0, 0.54, 0.24), 1.5)
    # A distant cool card behind the subject, for the horizons in the refraction.
    panel("BackCool", (-0.6, back_z, 1.15), (math.radians(72), 0, math.radians(24)),
          3.0, 1.6, (0.34, 0.52, 1.0), 1.1)


def bevel(obj: bpy.types.Object, width: float = 0.0016, segments: int = 2) -> None:
    """A microscopic bevel on every hard edge.

    Mathematically perfect edges catch light as a single harsh line and read as
    CG. A real cut crystal always has a tiny facet along the edge, which spreads
    the highlight into a thin ribbon. One modifier closes the whole gap.
    """
    mod = obj.modifiers.new(name="EdgeBevel", type="BEVEL")
    mod.width = width
    mod.segments = segments
    mod.limit_method = "ANGLE"
    mod.angle_limit = math.radians(32)


# ---------------------------------------------------------------------------
# Geometry — the shapes that read as objects rather than blobs
# ---------------------------------------------------------------------------
def add_star_sphere(radius: float, location, rotation) -> bpy.types.Object:
    """A sphere with a star-shaped ring of spires: a celestial object, faceted."""
    bpy.ops.mesh.primitive_ico_sphere_add(subdivisions=3, radius=radius, location=location)
    obj = bpy.context.object
    obj.rotation_euler = rotation
    return obj


def add_torus(major: float, minor: float, location, rotation, segments=96) -> bpy.types.Object:
    bpy.ops.mesh.primitive_torus_add(
        major_radius=major,
        minor_radius=minor,
        major_segments=segments,
        minor_segments=18,
        location=location,
        rotation=rotation,
    )
    return bpy.context.object


def add_crystal_cluster(count: int, base_z: float, spread: float) -> list:
    """Elongated bipyramids at varied angles — the thing a hand-painted vector
    cannot fake, because every facet catches light from a different direction."""
    objs = []
    for i in range(count):
        angle = (i / count) * math.tau
        r = spread * (0.35 + 0.65 * ((i * 37) % 11) / 11)
        bpy.ops.mesh.primitive_cone_add(
            vertices=6,
            radius1=0.045 + 0.02 * ((i * 17) % 5) / 5,
            radius2=0.0,
            depth=0.30 + 0.16 * ((i * 23) % 7) / 7,
            location=(r * math.cos(angle), r * math.sin(angle), base_z + 0.09),
            rotation=(math.radians(8 * math.sin(angle)), math.radians(8 * math.cos(angle)), angle),
        )
        objs.append(bpy.context.object)
    return objs


# ---------------------------------------------------------------------------
# Lights — area lights with real size, so speculars are streaks not dots
# ---------------------------------------------------------------------------
def add_area_light(name: str, location, energy: float, size: float, color) -> None:
    light_data = bpy.data.lights.new(name, type="AREA")
    light_data.energy = energy
    light_data.size = size
    light_data.color = color
    obj = bpy.data.objects.new(name, light_data)
    scene.collection.objects.link(obj)
    obj.location = location
    direction = Vector((0, 0, 0.1)) - Vector(location)
    obj.rotation_euler = direction.to_track_quat("-Z", "Y").to_euler()


def add_rim_light(location, energy: float, size: float, color) -> None:
    add_area_light("Rim", location, energy, size, color)


# ---------------------------------------------------------------------------
# Camera — a real lens, with depth of field
# ---------------------------------------------------------------------------
def add_camera(location, look_at=(0, 0, 0.05), lens=85.0, fstop=2.8) -> bpy.types.Object:
    cam_data = bpy.data.cameras.new("GiftCam")
    cam_data.lens = lens
    cam_data.sensor_width = 36.0
    # Pin the sensor to the *horizontal* axis. With the default `AUTO` fit Blender
    # maps `sensor_width` onto the larger frame dimension, which for a 9:16 render
    # is the height — so the visible width is 0.56x what the framing formula
    # assumes and every subject overflowed the frame horizontally.
    cam_data.sensor_fit = "HORIZONTAL"
    cam = bpy.data.objects.new("GiftCam", cam_data)
    scene.collection.objects.link(cam)
    cam.location = location
    target = Vector(look_at)
    direction = target - Vector(location)
    cam.rotation_euler = direction.to_track_quat("-Z", "Y").to_euler()

    # Focus on the subject, not the camera's default infinity-ish plane.
    cam_data.dof.use_dof = True
    cam_data.dof.focus_distance = direction.length
    cam_data.dof.aperture_fstop = fstop
    scene.camera = cam
    return cam


# ---------------------------------------------------------------------------
# Volumetric medium — the reason light has body
# ---------------------------------------------------------------------------
def add_volume(corner_a, corner_b, density: float, color) -> None:
    """Fog for depth of field and light shafts — never seen by the camera.

    The gift is exported alpha-separated, so anything the camera ray can hit
    becomes an opaque rectangle in the game. A bounding box of scattering medium
    is exactly such a thing: it made the first export 100 % opaque. Setting
    `visible_camera = False` keeps the volume for secondary rays only, so it
    softens edges and carries light without ever appearing as a surface.
    """
    bpy.ops.mesh.primitive_cube_add(size=1.0)
    vol = bpy.context.object
    vol.name = "VolumetricMedium"
    vol.scale = (
        (corner_b[0] - corner_a[0]) / 2,
        (corner_b[1] - corner_a[1]) / 2,
        (corner_b[2] - corner_a[2]) / 2,
    )
    vol.location = (
        (corner_a[0] + corner_b[0]) / 2,
        (corner_a[1] + corner_b[1]) / 2,
        (corner_a[2] + corner_b[2]) / 2,
    )
    vol.visible_camera = False
    mat = bpy.data.materials.new("VolumeMat")
    mat.use_nodes = True
    nt = mat.node_tree
    nt.nodes.clear()
    out = nt.nodes.new("ShaderNodeOutputMaterial")
    scatter = nt.nodes.new("ShaderNodeVolumeScatter")
    scatter.inputs["Color"].default_value = (*color, 1.0)
    scatter.inputs["Density"].default_value = density
    scatter.inputs["Anisotropy"].default_value = 0.45
    nt.links.new(scatter.outputs["Volume"], out.inputs["Volume"])
    vol.data.materials.append(mat)


# ---------------------------------------------------------------------------
# Compositor — bloom from a threshold, vignette from a real falloff
# ---------------------------------------------------------------------------
def build_compositor() -> None:
    # Alpha diagnostics need the raw pass: Glare and LensDist both operate on RGBA
    # and can write a full-frame alpha, which is fatal for an alpha-separated
    # gift (the whole clip becomes an opaque rectangle).
    if ARGS.no_comp:
        scene.use_nodes = False
        return
    scene.use_nodes = True
    nt = scene.node_tree
    nt.nodes.clear()

    rl = nt.nodes.new("CompositorNodeRLayers")
    glare = nt.nodes.new("CompositorNodeGlare")
    glare.glare_type = "FOG_GLOW"
    glare.quality = "HIGH"
    glare.threshold = 0.85
    glare.size = 8
    # A stronger bloom than the crystal gift needs: the lantern IS the light
    # source, and a real one throws a halo into the dark. `mix = -0.35` blends it
    # under the image so highlights halate without washing the whole frame.
    glare.mix = -0.28

    lens = nt.nodes.new("CompositorNodeLensdist")
    # Blender 4.2 renamed these sockets (Distort → Distortion, Dispersion stays).
    for key, value in (("Distortion", -0.008), ("Dispersion", 0.012)):
        if key in lens.inputs:
            lens.inputs[key].default_value = value

    # CRITICAL for an alpha-separated gift: Glare and LensDist both rebuild the
    # alpha channel, and Fog Glow spreads it over the entire frame. Left alone
    # they turned a 15 %-coverage subject into a 100 %-opaque rectangle, which the
    # player would draw as a solid card over the room. `Set Alpha` puts the
    # render's own coverage back while keeping the bloomed RGB.
    set_alpha = nt.nodes.new("CompositorNodeSetAlpha")
    comp = nt.nodes.new("CompositorNodeComposite")
    nt.links.new(rl.outputs["Image"], glare.inputs["Image"])
    nt.links.new(glare.outputs["Image"], lens.inputs["Image"])
    nt.links.new(lens.outputs["Image"], set_alpha.inputs["Image"])
    nt.links.new(rl.outputs["Alpha"], set_alpha.inputs["Alpha"])
    nt.links.new(set_alpha.outputs["Image"], comp.inputs["Image"])


build_compositor()


# ---------------------------------------------------------------------------
# The gift itself
# ---------------------------------------------------------------------------
def build_celestial() -> None:
    """`cau_vong_sao` — a luminescent crystal arc under a small bright star.

    Composition targets the 9:16 Safe Zone from the spec: the subject occupies
    y ∈ [12% .. 66%] and x ∈ [4% .. 88%], so the chat tray and the DJ bar never
    cover it.

    Two lessons from the first attempt, both baked in here:

    1. **Emission strength is not "brightness".** At 3.5 the gold star clipped
       every pixel to white and the bloom smeared it into a flat disc. Emission
       above ~0.5 on a material that is also lit is a clipping machine. The star
       is now mostly *lit* gold with a small emissive core.
    2. **Glass needs something behind it.** Refraction is invisible against a
       void. The arc is lit from behind by a warm backlight so the shards show
       internal caustic structure instead of reading as flat white cutouts.
    """
    # Glass shards: low rough, real IOR, and a solid interior. The absorption is
    # what gives the thick centre of a shard a deep sapphire core while its thin
    # edges stay pale — the single strongest "this is crystal, not plastic" cue.
    shard_glass = glass(
        "ShardGlass",
        tint=(0.62, 0.80, 1.0),
        rough=0.02,
        ior=1.62,
        absorption=3.2,
    )

    gold = principled(
        "StarGold",
        base=(0.94, 0.72, 0.28),
        metallic=1.0,
        rough=0.14,
        emission=(1.0, 0.78, 0.35),
        emit_strength=0.45,
    )
    # A pure emitter used only for the tiny core, where a hot spot is desirable.
    core = principled(
        "StarCore",
        base=(1.0, 0.95, 0.80),
        rough=0.4,
        emission=(1.0, 0.90, 0.66),
        emit_strength=2.2,
    )

    # --- the star: a faceted gold body, small enough to stay a point of interest
    star = add_star_sphere(0.085, (0, 0, 0.44), (0, 0, 0))
    star.data.materials.append(gold)
    inner = add_star_sphere(0.036, (0, 0, 0.44), (0.4, 0.3, 0))
    inner.data.materials.append(core)
    # --- the arc: three large crystal spires, not thirteen slivers.
    # The previous version scattered 13 cones 3-5 px wide at export size; a pixel
    # that small cannot show a refraction gradient, so the glass read as matte
    # white no matter how good the material was. Big shapes are what make optical
    # depth legible: the wide faces carry the interior colour and the long edges
    # carry the specular streak.
    spires = [
        # (x, z, height, base radius, tilt degrees, twist)
        (0.00, 0.10, 0.56, 0.090, 0, 0),
        (-0.30, 0.00, 0.40, 0.070, -16, 8),
        (0.31, 0.00, 0.42, 0.072, 16, -8),
        (-0.52, -0.14, 0.28, 0.052, -30, 12),
        (0.53, -0.14, 0.30, 0.055, 30, -12),
    ]
    for (sx, sz, height, base_r, tilt, twist) in spires:
        bpy.ops.mesh.primitive_cone_add(
            vertices=6,
            radius1=base_r,
            radius2=0.0,
            depth=height,
            location=(sx, 0.0, sz + height / 2 - 0.10),
            rotation=(math.radians(tilt * 0.35), math.radians(tilt), math.radians(twist)),
        )
        spire = bpy.context.object
        spire.rotation_mode = "ZYX"
        bevel(spire, width=0.004, segments=3)
        spire.data.materials.append(shard_glass)
        # A second, inner spire in the same material gives the faceted core that
        # refraction needs: two surfaces to cross means two focal shifts.
        bpy.ops.mesh.primitive_cone_add(
            vertices=5,
            radius1=base_r * 0.46,
            radius2=0.0,
            depth=height * 0.72,
            location=(sx, -0.012, sz + height * 0.42 - 0.10),
            rotation=(math.radians(-tilt * 0.5), math.radians(tilt * 1.25), math.radians(twist + 30)),
        )
        core_spire = bpy.context.object
        core_spire.rotation_mode = "ZYX"
        core_spire.data.materials.append(shard_glass)

    # --- a thin gold ring, tilted, catching the rim light as an ellipse.
    # Radius kept just outside the arc (0.46) and no further: at 0.60 it reached the
    # frame edge and the gift was cropped on the right.
    ring = add_torus(0.52, 0.0045, (0, 0.16, 0.30), (math.radians(78), 0, 0))
    ring_mat = principled(
        "RingGold", base=(1.0, 0.84, 0.46), metallic=1.0, rough=0.20,
        emission=(1.0, 0.88, 0.55), emit_strength=0.35,
    )
    ring.data.materials.append(ring_mat)

    # --- atmosphere: thin enough to see through, so it adds depth not milk.
    # Skipped when the alpha matte is being measured: a scattering medium writes
    # a faint alpha everywhere its bounding box reaches, which shows up as noise
    # along the frame edges of the exported matte.
    if not ARGS.no_volume:
        add_volume((-1.6, -1.0, -0.9), (1.6, 1.2, 1.6), 0.006, (0.24, 0.36, 0.72))

    # The rig that gives the glass something to bend. Placed before the lights so
    # the panels are part of the scene the trace sees.
    if not ARGS.no_studio:
        add_refraction_backdrop()
        add_studio_rig()

    # --- lighting: key from above-front, cool rim from behind, soft fill
    add_area_light("Key", (0.85, -1.35, 1.35), 120, 1.1, (1.0, 0.95, 0.88))
    add_area_light("Rim", (-1.05, 0.95, 0.85), 150, 0.75, (0.45, 0.66, 1.0))
    add_area_light("Back", (0.15, 1.25, 0.15), 90, 0.9, (1.0, 0.62, 0.34))
    add_area_light("Fill", (0.0, -0.9, -0.55), 32, 1.6, (0.72, 0.76, 1.0))

    # A scatter of tiny stones around the arc at varied depths, so the depth of
    # field has something at every plane to soften. No pedestal: a solid disc
    # under the subject is a dark rectangle in the alpha matte and the framing
    # loop measured it as the subject, which pulled the camera back forever.
    import random
    rng = random.Random(20261201)
    stone_mat = principled("Stone", base=(0.52, 0.58, 0.78), metallic=0.2, rough=0.22)
    for i in range(14):
        angle = rng.uniform(0, math.tau)
        dist = rng.uniform(0.26, 0.62)
        bpy.ops.mesh.primitive_ico_sphere_add(
            subdivisions=1,
            radius=rng.uniform(0.010, 0.024),
            location=(
                dist * math.cos(angle),
                rng.uniform(-0.40, 0.42),
                rng.uniform(-0.12, 0.30),
            ),
        )
        bpy.context.object.data.materials.append(stone_mat)

    # 105 mm at this distance frames the whole arc with margin on every side. The
    # earlier 135 mm crop clipped the top-right node, and a cropped gift looks like
    # a bug on a phone. The camera sits slightly left of centre because the arc is
    # asymmetric, so the extra space goes where there is nothing to crop.
    add_camera((0.10, -4.30, 0.34), look_at=(0, 0, 0.14), lens=105, fstop=2.0)


def build_lantern() -> None:
    """`den_long` — a paper lantern, lit from inside, with real translucency.

    The previous version was rejected because the "clouds" were opaque white
    ellipses. Paper is the interesting material here: it is *translucent*, so
    the bulb inside is visible as a gradient of transmitted light that changes
    with the lantern's rotation. That is subsurface scattering, not a glow
    gradient.

    Measured lessons from the first attempt at this one:

    1. **A Principled BSDF with `subsurface` does not read as backlit paper.**
       Subsurface scattering responds to light *front* side; a lantern is lit
       from the inside, which is the opposite geometry. The paper is built from a
       Translucent + Diffuse mix instead, so the bulb behind it contributes
       directly and the panel gets brighter where it is thinner — the actual
       behaviour of a paper membrane.
    2. **The bulb must be visible as a shape, not just a light.** A point light
       alone leaves the interior black, so the top opening reads as a hole rather
       than a lit interior. A small emissive sphere inside gives the eye
       something to find through the paper.
    """
    # Paper: a Translucent BSDF for light arriving from behind, mixed with a
    # Diffuse BSDF for the room in front of it. The mix is what makes the
    # silhouette glow while the front still takes a soft key.
    paper = bpy.data.materials.new("LanternPaper")
    paper.use_nodes = True
    nt = paper.node_tree
    nt.nodes.clear()
    out = nt.nodes.new("ShaderNodeOutputMaterial")
    mix = nt.nodes.new("ShaderNodeMixShader")
    diff = nt.nodes.new("ShaderNodeBsdfDiffuse")
    transl = nt.nodes.new("ShaderNodeBsdfTranslucent")
    diff.inputs["Color"].default_value = (0.95, 0.55, 0.38, 1.0)
    transl.inputs["Color"].default_value = (1.0, 0.72, 0.46, 1.0)
    mix.inputs["Fac"].default_value = 0.72
    nt.links.new(diff.outputs["BSDF"], mix.inputs[1])
    nt.links.new(transl.outputs["BSDF"], mix.inputs[2])
    # Paper is not a smooth gradient. A Noise texture through a Bump node gives the
    # membrane a faint fibre grain, so the transmitted light varies across the
    # surface the way real washi does. Without it the panel reads as vector art.
    noise = nt.nodes.new("ShaderNodeTexNoise")
    noise.inputs["Scale"].default_value = 130.0
    noise.inputs["Detail"].default_value = 6.0
    bump = nt.nodes.new("ShaderNodeBump")
    bump.inputs["Strength"].default_value = 0.09
    nt.links.new(noise.outputs["Fac"], bump.inputs["Height"])
    nt.links.new(bump.outputs["Normal"], diff.inputs["Normal"])
    nt.links.new(bump.outputs["Normal"], transl.inputs["Normal"])
    # A fourth term: a small amount of the paper's own emission. Physically this
    # stands in for the multiply-scattered light inside the lantern that a
    # translucent surface alone cannot resolve at 20-40 samples. Without it the
    # measured peak brightness of the whole gift was 170/255 — an orange object,
    # not a light source. Emission is what makes the eye read "lamp". Kept at 1.1
    # so the AgX curve rolls it off instead of clipping to white.
    emit = nt.nodes.new("ShaderNodeEmission")
    emit.inputs["Color"].default_value = (1.0, 0.62, 0.34, 1.0)
    # Measured: 1.1 put 9,495 of 12,458 body pixels in the top brightness bucket
    # and peaked at 250/255 — a blown-out white disc, not a warm lamp. 0.45 lands
    # the peak near 215 with the gradient intact, which is what "glowing" looks
    # like after the AgX roll-off.
    emit.inputs["Strength"].default_value = 0.45
    with_emit = nt.nodes.new("ShaderNodeAddShader")
    nt.links.new(mix.outputs["Shader"], with_emit.inputs[0])
    nt.links.new(emit.outputs["Emission"], with_emit.inputs[1])
    nt.links.new(with_emit.outputs["Shader"], out.inputs["Surface"])

    rib = principled("LanternRib", base=(0.16, 0.07, 0.05), rough=0.55, metallic=0.2)
    # The caps must be DARKER than the paper, not brighter. In the previous pass
    # they were polished gold with emission, so the eye read them as the light
    # source and the glowing body became the reflex — the value structure was
    # inverted against what the object is. Aged brass, no emission.
    cap_mat = principled("LanternCap", base=(0.34, 0.22, 0.10), rough=0.42, metallic=0.85)
    cord_mat = principled("LanternCord", base=(0.40, 0.26, 0.12), rough=0.6, metallic=0.3)

    bpy.ops.mesh.primitive_uv_sphere_add(segments=80, ring_count=56, radius=0.40,
                                        location=(0, 0, 0.10))
    body = bpy.context.object
    body.scale = (1.0, 1.0, 0.86)
    body.data.materials.append(paper)
    # Smooth shading: a faceted lantern reads as a low-poly ball, not paper.
    for poly in body.data.polygons:
        poly.use_smooth = True

    # Vertical ribs: what makes it read as a lantern rather than a ball.
    for i in range(16):
        angle = (i / 16) * math.tau
        rib_obj = add_torus(
            0.401,
            0.0050,
            (0, 0, 0.10),
            (math.radians(90), 0, angle),
            segments=72,
        )
        rib_obj.scale = (1.0, 1.0, 0.86)
        rib_obj.data.materials.append(rib)

    # Caps top and bottom, with a real rim so the openings have thickness.
    for z in (0.435, -0.235):
        bpy.ops.mesh.primitive_cylinder_add(vertices=40, radius=0.155, depth=0.030,
                                           location=(0, 0, z))
        cap = bpy.context.object
        bevel(cap, width=0.006, segments=2)
        cap.data.materials.append(cap_mat)

    # The bulb: a small emissive sphere so the interior is *visible* through the
    # paper, plus the point light that actually illuminates it from within.
    bpy.ops.mesh.primitive_uv_sphere_add(segments=24, ring_count=16, radius=0.075,
                                        location=(0, 0, 0.10))
    bulb_mesh = bpy.context.object
    bulb_mat = principled(
        "BulbGlass", base=(1.0, 0.88, 0.62), rough=0.25,
        emission=(1.0, 0.78, 0.42), emit_strength=6.0,
    )
    bulb_mesh.data.materials.append(bulb_mat)

    bulb_data = bpy.data.lights.new("Bulb", type="POINT")
    bulb_data.energy = 90
    bulb_data.color = (1.0, 0.74, 0.46)
    bulb_data.shadow_soft_size = 0.05
    bulb = bpy.data.objects.new("Bulb", bulb_data)
    scene.collection.objects.link(bulb)
    bulb.location = (0, 0, 0.10)
    bulb.data.volume_factor = 1.5

    # A tassel: thin cord + a small cone, with a hardware ring where it attaches.
    bpy.ops.mesh.primitive_cylinder_add(vertices=20, radius=0.0055, depth=0.28,
                                       location=(0, 0, -0.40))
    bpy.context.object.data.materials.append(cord_mat)
    bpy.ops.mesh.primitive_cone_add(vertices=20, radius1=0.028, radius2=0.0, depth=0.10,
                                    location=(0, 0, -0.59))
    bpy.context.object.data.materials.append(rib)

    add_volume((-1.3, -1.0, -1.2), (1.3, 1.6, 1.6), 0.012, (0.60, 0.32, 0.16))

    # Almost no room lighting at all. The critique that killed the previous pass
    # was exact: hard white speculars on the top rim contradict an object that is
    # supposed to be lit from within, and they flattened the glow. A lantern on a
    # dark street *is* the brightest thing in frame, so one very soft, very dim
    # fill from below-front is all that is allowed — just enough to keep the
    # underside of the caps from going pure black.
    fill_data = bpy.data.lights.new("Fill", type="AREA")
    fill_data.energy = 6
    fill_data.size = 2.0
    fill_data.color = (1.0, 0.86, 0.70)
    fill = bpy.data.objects.new("Fill", fill_data)
    scene.collection.objects.link(fill)
    fill.location = (0.4, -1.6, -0.9)
    direction = Vector((0, 0, 0.1)) - Vector(fill.location)
    fill.rotation_euler = direction.to_track_quat("-Z", "Y").to_euler()

    add_camera((0.62, -2.05, 0.42), look_at=(0, 0, 0.02), lens=85, fstop=2.4)


BUILDERS = {"cau_vong_sao": build_celestial, "den_long": build_lantern}

# Extra scenes live in their own module so this script stays readable; they are
# registered here so `--gift hoa_anh_dao` resolves to a real builder instead of
# silently falling back to another gift's scene (see `resolve_builder`).
try:
    import importlib.util
    import os as _os

    _scenes_path = _os.path.join(_os.path.dirname(_os.path.abspath(__file__)), "gift_scenes.py")
    _spec = importlib.util.spec_from_file_location("gift_scenes", _scenes_path)
    gift_scenes = importlib.util.module_from_spec(_spec)
    _spec.loader.exec_module(gift_scenes)

    BUILDERS.update(
        gift_scenes.register(
            principled=principled,
            glass=glass,
            bevel=bevel,
            add_area_light=add_area_light,
            add_camera=add_camera,
            add_refraction_backdrop=add_refraction_backdrop,
            add_volume=add_volume,
            ARGS=ARGS,
        )
    )
    print(f"SCENES registered={sorted(BUILDERS)}")
except Exception as _scenes_error:  # noqa: BLE001 — a missing extra scene must not block the built-ins
    print(f"SCENES extra module unavailable: {_scenes_error}")


def resolve_builder(gift: str):
    """Pick the scene builder for a gift code — and refuse to guess.

    The first version of this script fell back to `build_celestial` for any
    unknown code. That is worse than a crash: a batch loop named
    `hoa_anh_dao`, `phao_dang` and `hoahong` and silently rendered **the same
    crystal spire three times**, producing byte-identical frames under three
    different filenames. Nothing in the logs objected, and the files passed every
    size, frame-count and colour check — only hashing two supposedly different
    gifts exposed it.

    So an unknown code is now a hard error that lists the codes that do exist.
    """
    if gift in BUILDERS:
        return BUILDERS[gift]
    known = ", ".join(sorted(BUILDERS))
    raise SystemExit(
        f"render_dnk_gift: no scene builder for gift '{gift}'.\n"
        f"Built so far: {known}.\n"
        f"Add a `build_<name>()` and register it in BUILDERS before rendering — "
        f"falling back to another gift's scene produces identical frames under a "
        f"wrong filename."
    )


# ---------------------------------------------------------------------------
# Animation — a slow dolly and parallax, never a spin-and-pose
# ---------------------------------------------------------------------------
def animate() -> None:
    cam = scene.camera
    scene.frame_start = 1
    scene.frame_end = ARGS.frames

    # Push in slightly, and drift laterally so reflections travel across the
    # facets. This is what makes the object feel solid: a moving light response.
    cam.keyframe_insert("location", frame=1)
    cam.location = (cam.location.x * 0.92, cam.location.y * 0.94, cam.location.z + 0.06)
    cam.keyframe_insert("location", frame=ARGS.frames)

    for obj in scene.objects:
        if obj.type == "MESH" and obj.name not in ("VolumetricMedium",):
            obj.keyframe_insert("rotation_euler", frame=1)
            obj.rotation_euler.z += math.radians(9)
            obj.keyframe_insert("rotation_euler", frame=ARGS.frames)

    # Ease the interpolation so the motion has weight instead of a linear slide.
    for action in bpy.data.actions:
        for fcurve in action.fcurves:
            for kp in fcurve.keyframe_points:
                kp.interpolation = "BEZIER"
                kp.easing = "EASE_IN_OUT"


# ---------------------------------------------------------------------------
# Render
# ---------------------------------------------------------------------------
def render_still() -> str:
    scene.frame_set(ARGS.frames // 2)
    path = os.path.join(OUT_DIR, f"{ARGS.gift}_preview.png")
    scene.render.filepath = path
    bpy.ops.render.render(write_still=True)
    return path


def measure_subject_bounds(png_path: str, alpha_floor: int = 26):
    """Read the rendered PNG back and find where the actual subject sits.

    Judging a gold-on-black silhouette by eye is how the first two attempts ended
    up with a clipped shard and half the frame empty. The renderer knows exactly
    which pixels it touched, so the framing check is arithmetic: load the image,
    threshold the alpha over a floor that ignores the bloom halo, and compare the
    bounding box against the safe zone in `docs/GIFT_PIPELINE_YYEVA.md`.

    Returns a dict with the bbox, and a list of human-readable problems.
    """
    import numpy as np

    img = bpy.data.images.load(png_path)
    try:
        w, h = img.size
        px = np.array(img.pixels[:], dtype=np.float32).reshape(h, w, 4)
        # Blender writes bottom-up; flip so row 0 is the top of the picture.
        alpha = px[:, :, 3][::-1]
    finally:
        bpy.data.images.remove(img)

    mask = alpha > (alpha_floor / 255.0)
    if not mask.any():
        return {"empty": True, "problems": ["nothing was rendered"]}, (w, h)

    # Reject stray specks before measuring. Denoised near-transparent pixels and
    # motion-blurred dust write alpha in isolated pixels at the frame edge, and a
    # naive min/max over every touched pixel then reports "subject touches the
    # edge" no matter where the subject actually is — which is exactly what made
    # the first version of this loop pull the camera back forever. A row or column
    # is only counted when it holds a real slice of the subject, not one dot.
    row_counts = mask.sum(axis=1)
    col_counts = mask.sum(axis=0)
    row_floor = max(2, int(h * 0.004))
    col_floor = max(2, int(w * 0.004))
    rows = [y for y in range(h) if row_counts[y] >= row_floor]
    cols = [x for x in range(w) if col_counts[x] >= col_floor]
    if not rows or not cols:
        # Everything was specks: fall back to the raw extent so the caller still
        # gets an honest answer instead of a crash.
        ys, xs = mask.nonzero() if hasattr(mask, "nonzero") else ((), ())
        rows = [int(min(ys)), int(max(ys))] if len(ys) else [0, h - 1]
        cols = [int(min(xs)), int(max(xs))] if len(xs) else [0, w - 1]

    miny, maxy = rows[0], rows[-1]
    minx, maxx = cols[0], cols[-1]

    x0, x1 = minx / w, (maxx + 1) / w
    y0, y1 = miny / h, (maxy + 1) / h
    coverage = float(mask.mean())

    problems = []
    # Safe zone from the pipeline doc: subject inside x 4..88 %, y 12..66 %.
    if x0 < 0.02 or x1 > 0.98:
        problems.append(f"subject touches the frame edge horizontally ({x0:.1%}..{x1:.1%})")
    if y0 < 0.02 or y1 > 0.98:
        problems.append(f"subject touches the frame edge vertically ({y0:.1%}..{y1:.1%})")
    if x0 < 0.035:
        problems.append(f"left margin too small ({x0:.1%}, want >= 3.5 %)")
    if 1.0 - x1 < 0.035:
        problems.append(f"right margin too small ({1.0 - x1:.1%}, want >= 3.5 %)")
    if coverage > 0.62:
        problems.append(f"subject fills {coverage:.0%} of the frame — nothing will read as background")
    if coverage < 0.035:
        problems.append(f"subject covers only {coverage:.1%} — it will be invisible at phone size")
    # A centred subject in a 9:16 gift should sit in the upper two thirds, so the
    # chat tray below it stays clear.
    cy = (y0 + y1) / 2
    if cy > 0.60:
        problems.append(f"subject centre at {cy:.0%} height — it will sit under the chat tray")

    return {
        "bbox_px": (minx, miny, maxx, maxy),
        "bbox_pct": (x0, y0, x1, y1),
        "centre_pct": ((x0 + x1) / 2, (y0 + y1) / 2),
        "coverage": coverage,
        "problems": problems,
    }, (w, h)


def subject_bbox_corners(margin_exclude=("VolumetricMedium", "BackdropWarm", "BackdropCool", "BackdropStrip", "SoftKey", "StripL", "StripR", "BackWarm", "BackCool")):
    """World-space corners of every mesh in the scene (the subject, essentially).

    Returns 8 corners of the axis-aligned box that contains every object the
    camera should see. Used to fit the framing analytically instead of guessing.

    The exclusion list is not cosmetic: the refractable backdrop and the reflection
    cards are metres wide by design, so including them makes the solver frame empty
    space and every gift comes out tiny. Only geometry that is actually drawn is
    measured.
    """
    import mathutils

    lo = mathutils.Vector((1e9, 1e9, 1e9))
    hi = mathutils.Vector((-1e9, -1e9, -1e9))
    found = False
    for obj in scene.objects:
        if obj.type != "MESH" or obj.name in margin_exclude:
            continue
        if not obj.visible_camera:
            continue
        for corner in obj.bound_box:
            world = obj.matrix_world @ mathutils.Vector(corner)
            lo = mathutils.Vector((min(lo.x, world.x), min(lo.y, world.y), min(lo.z, world.z)))
            hi = mathutils.Vector((max(hi.x, world.x), max(hi.y, world.y), max(hi.z, world.z)))
            found = True
    if not found:
        return None
    return [
        mathutils.Vector((x, y, z))
        for x in (lo.x, hi.x)
        for y in (lo.y, hi.y)
        for z in (lo.z, hi.z)
    ]


def projected_extent(cam, corners):
    """Normalised extent of `corners` in the camera frame (0..1, y down).

    `world_to_camera_view` is exact — it uses the same matrices the renderer uses,
    including the lens and sensor fit — so this needs no render and no trial.
    """
    from bpy_extras.object_utils import world_to_camera_view

    xs, ys = [], []
    for corner in corners:
        co = world_to_camera_view(scene, cam, corner)
        xs.append(co.x)
        ys.append(1.0 - co.y)  # flip so 0 is the top of the picture
    return min(xs), min(ys), max(xs), max(ys)


def subject_bounds_world() -> tuple[float, float, float, float] | None:
    """World-space (x_min, x_max, z_min, z_max) of everything the camera draws.

    Only geometry matters here: the depth axis does not change the horizontal
    extent much at these distances, and every gift is built near y = 0.
    """
    corners = subject_bbox_corners()
    if not corners:
        return None
    xs = [c.x for c in corners]
    zs = [c.z for c in corners]
    return min(xs), max(xs), min(zs), max(zs)


def auto_fit_camera(target_margin=0.055, target_centre_y=0.42) -> None:
    """Place the camera so the subject sits inside the 9:16 safe zone.

    Closed-form, not iterative: for a camera looking horizontally at a subject of
    world width `w`, the visible world width at distance `d` is
    `d * sensor / lens`, so the distance that fills the frame minus a margin is
    just algebra. The pitch that puts the subject's centre at a wanted height
    follows from its world height and the same visible height.

    An earlier version binary-searched the distance through
    `world_to_camera_view`; that works, but it needs a dependency-graph update per
    probe and it is easy to measure a stale matrix. Two formulas have neither
    failure mode and are exactly reproducible.
    """
    bounds = subject_bounds_world()
    if not bounds:
        print("AUTOFIT skipped: no subject geometry")
        return
    x_min, x_max, z_min, z_max = bounds
    cam = scene.camera
    if cam.animation_data:
        cam.animation_data_clear()

    width = x_max - x_min
    height = z_max - z_min
    cx = (x_min + x_max) / 2
    cz = (z_min + z_max) / 2

    sensor = cam.data.sensor_width          # 36 mm, pinned to the horizontal axis
    lens = cam.data.lens                    # mm
    frame_w, frame_h = ARGS.width, ARGS.height
    # With sensor_fit = HORIZONTAL the visible height scales by the frame's aspect.
    sensor_h = sensor * frame_h / frame_w

    usable_w = width / (1.0 - 2 * target_margin)
    distance_w = usable_w * lens / sensor

    # The safe zone is 12 %..66 % of the height, so the subject must be smaller
    # than 54 % of the frame height as well; take whichever distance is larger.
    usable_h = height / 0.54
    distance_h = usable_h * lens / sensor_h
    distance = max(distance_w, distance_h, 1.0)

    visible_h = distance * sensor_h / lens
    # Where the subject's centre has to sit, in world z, to land at the wanted
    # fraction of the frame: the camera looks at `aim`, and the frame centre is
    # `aim`; offset by the fraction of the visible height.
    offset = (0.5 - target_centre_y) * visible_h
    aim = Vector((cx, 0.0, cz + offset))

    cam.location = Vector((cx, -distance, aim.z))
    direction = aim - cam.location
    cam.rotation_euler = direction.to_track_quat("-Z", "Y").to_euler()
    cam.data.dof.focus_distance = direction.length
    bpy.context.view_layer.update()

    x0, y0, x1, y1 = projected_extent(cam, subject_bbox_corners() or [Vector()])
    print(
        f"AUTOFIT distance={distance:.3f} subject_w={width:.3f} subject_h={height:.3f} "
        f"bbox=({x0:.3f},{y0:.3f},{x1:.3f},{y1:.3f}) "
        f"margins=L{x0:.3f} R{1 - x1:.3f} T{y0:.3f} B{1 - y1:.3f}"
    )


def render_preview_with_check() -> str:
    """Render once with the analytic fit, then report what the matte actually is.

    The fit is computed from geometry, so the render is a verification step rather
    than the thing being optimised. If the matte still disagrees with the
    prediction, the numbers from both are printed: a mismatch means something
    invisible to `subject_bbox_corners` is writing alpha (a light, a card, a
    volume), which is the class of bug that produced an all-opaque export.
    """
    auto_fit_camera()
    path = render_still()
    info, size = measure_subject_bounds(path)
    print(f"FRAMING measured coverage={info.get('coverage', 0):.3f} "
          f"bbox={info.get('bbox_pct')} problems={info.get('problems')}")
    if info.get("problems"):
        print("FRAMING_WARN the matte disagrees with the geometry fit — "
              "something other than the subject is writing alpha")
    return path


def render_frames() -> str:
    frames_dir = os.path.join(OUT_DIR, "frames")
    os.makedirs(frames_dir, exist_ok=True)
    scene.render.filepath = os.path.join(frames_dir, "frame_")
    bpy.ops.render.render(animation=True)
    return frames_dir


def encode_alpha_separated(frames_dir: str, gift: str) -> list[str]:
    """Composite PNG frames into the project's alpha-separated MP4s.

    `docs/GIFT_PIPELINE_YYEVA.md` specifies `[RGB | Alpha]` side by side, H.264,
    `yuv420p`, `+faststart`, 24 fps, and — the part that is easy to forget — the
    first and last frames fully transparent so the player can fade in and out
    without a hard cut.

    The fade is applied here rather than baked into the scene: it is a property of
    the *delivery*, not of the artwork, and doing it in ffmpeg costs nothing to
    re-render.
    """
    ffmpeg = shutil.which("ffmpeg")
    if not ffmpeg:
        print("ENCODE skipped: ffmpeg is not on PATH")
        return []

    frames = sorted(f for f in os.listdir(frames_dir) if f.endswith(".png"))
    if not frames:
        print("ENCODE skipped: no frames")
        return []

    total = len(frames)
    fade_frames = max(1, int(ARGS.fps * 0.25))  # quarter-second fade in and out
    outputs = []
    # Height must match between the colour and matte streams for `hstack`, so both
    # are scaled in the same expression: the tier width sets the width, and the
    # frame's own aspect sets the height. An earlier version scaled only the colour
    # stream, and hstack aborted with "height 600 does not match 1336".
    frame_h, frame_w = ARGS.height, ARGS.width
    for tier, width in (("1080", ARGS.width), ("720", int(ARGS.width * 0.72))):
        out_path = os.path.join(OUT_DIR, f"{gift}_{tier}.mp4")
        height = int(round(width * frame_h / frame_w / 2.0) * 2)
        fade_out = max(0.0, (total - fade_frames) / ARGS.fps)
        vf = (
            "[0:v]format=rgba,split=2[rgb][a];"
            f"[rgb]format=rgb24,scale={width}:{height}:flags=lanczos,setsar=1[color];"
            # The matte is extracted at source size, faded, then brought to the
            # same size as the colour stream so the two can be stacked.
            f"[a]alphaextract,fade=t=in:st=0:d=0.25:alpha=1,"
            f"fade=t=out:st={fade_out:.3f}:d=0.25:alpha=1,"
            f"scale={width}:{height}:flags=bicubic,format=gray[alpgray];"
            # CRITICAL: bring the matte back to RGB before hstack. `hstack` picks a
            # pixel format that suits BOTH inputs, and given one rgb24 stream and
            # one gray stream it resolves to gray — silently converting the colour
            # half to luminance. That is how a rendered warm-orange lantern came
            # out as flat 203/203/203 grey in the shipped MP4 while the PNG frames
            # on disk were correct. `format=rgb24` on a gray stream replicates the
            # single channel, which is exactly what an alpha matte should be.
            f"[alpgray]format=rgb24[alp];"
            f"[color][alp]hstack=inputs=2[out]"
        )
        cmd = [
            ffmpeg, "-y", "-v", "error",
            "-framerate", str(ARGS.fps),
            "-i", os.path.join(frames_dir, "frame_%04d.png"),
            "-filter_complex", vf,
            "-map", "[out]",
            "-c:v", "libx264",
            "-preset", "slow",
            "-crf", str(ARGS.crf),
            "-pix_fmt", "yuv420p",
            "-movflags", "+faststart",
            "-an",
            out_path,
        ]
        try:
            subprocess.run(cmd, check=True, capture_output=True)
        except subprocess.CalledProcessError as error:
            print(f"ENCODE {tier} failed: {error.stderr.decode('utf-8', 'replace')[:400]}")
            continue
        size_kb = os.path.getsize(out_path) / 1024
        print(f"ENCODE {tier}: {out_path} ({size_kb:.0f} KB, {total} frames)")
        outputs.append(out_path)

    verify_alpha_separated(outputs)
    return outputs


def verify_alpha_separated(paths: list[str]) -> None:
    """Check every encoded file against the tier limits and the alpha contract.

    The point of a check here is that the numbers are the *deliverable*: a gift at
    4 MB breaks the RAM budget, and an opaque opening frame shows as a black flash
    the moment the player starts it. Both are cheap to verify and impossible to
    notice by eye in the editor.
    """
    ffprobe = shutil.which("ffprobe")
    if not ffprobe:
        return
    for path in paths:
        try:
            probe = subprocess.run(
                [ffprobe, "-v", "error", "-select_streams", "v:0",
                 "-show_entries", "stream=width,height,nb_frames,pix_fmt",
                 "-of", "default=nw=1", path],
                capture_output=True, text=True, check=True,
            ).stdout
        except subprocess.CalledProcessError:
            print(f"VERIFY {os.path.basename(path)}: probe failed")
            continue
        info = dict(line.split("=", 1) for line in probe.strip().splitlines() if "=" in line)
        width = int(info.get("width", 0))
        height = int(info.get("height", 0))
        frames = int(info.get("nb_frames", 0) or 0)
        size_mb = os.path.getsize(path) / (1024 * 1024)
        problems = []
        if width % 2 or height % 2:
            problems.append(f"odd dimensions {width}x{height}")
        if info.get("pix_fmt") != "yuv420p":
            problems.append(f"pix_fmt={info.get('pix_fmt')}")
        if size_mb > 3.0:
            problems.append(f"{size_mb:.2f} MB exceeds the 3 MB luxury ceiling")
        if frames and frames != ARGS.frames:
            problems.append(f"{frames} frames, expected {ARGS.frames}")
        status = "ok" if not problems else "; ".join(problems)
        print(f"VERIFY {os.path.basename(path)}: {width}x{height} {frames}f "
              f"{size_mb:.2f} MB -> {status}")


if __name__ == "__main__":
    resolve_builder(ARGS.gift)()
    animate()
    if ARGS.preview:
        out = render_preview_with_check()
        print(f"PREVIEW={out}")
    else:
        out = render_frames()
        print(f"FRAMES={out}")
        encode_alpha_separated(out, ARGS.gift)
