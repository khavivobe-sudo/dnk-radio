"""Parameter sweep: find volume settings that read as atmosphere, not fog.

The isolation test proved the volume is the only thing washing out the frame, and
that a non-emissive volume with no interior light renders as nothing. So the wash
comes from **scattering of the interior lights through the volume**.

The physical reason: the camera ray traverses the entire depth of the volume cube,
so the integrated in-scatter is (density × depth × light energy). With a 9-unit
cube, density 0.03 and 260 W lights that integral is huge. To get a *shaft* rather
than a *wall* you must shrink all three.

This script renders a grid of (density, light energy, volume depth) so the right
combination is chosen from measurement.

Run: blender -b -P sweep_volume.py
"""
import math
import os

import bpy

OUT = r"C:\Users\dunuk\Documents\deepseek-harness\default-workspace\DNK-Radio-v3.3.0\out\sweep"
os.makedirs(OUT, exist_ok=True)


def build(density: float, energy: float, depth_scale: float):
    bpy.ops.object.select_all(action="SELECT")
    bpy.ops.object.delete(use_global=False)
    for block in (bpy.data.meshes, bpy.data.materials, bpy.data.lights,
                  bpy.data.cameras, bpy.data.worlds):
        for item in list(block):
            if item.users == 0:
                block.remove(item)

    scene = bpy.context.scene
    scene.render.engine = "BLENDER_EEVEE_NEXT"
    scene.render.resolution_x = 240
    scene.render.resolution_y = 426
    scene.eevee.taa_render_samples = 16
    scene.eevee.use_volumetric_lights = True
    scene.view_settings.view_transform = "AgX"
    scene.view_settings.exposure = -0.35
    scene.render.film_transparent = False

    world = bpy.data.worlds.new("W")
    scene.world = world
    world.use_nodes = True
    wnt = world.node_tree
    wnt.nodes.clear()
    w_out = wnt.nodes.new("ShaderNodeOutputWorld")
    w_bg = wnt.nodes.new("ShaderNodeBackground")
    w_bg.inputs["Strength"].default_value = 0.05
    w_bg.inputs["Color"].default_value = (0.02, 0.012, 0.045, 1)
    wnt.links.new(w_bg.outputs["Background"], w_out.inputs["Surface"])

    bpy.ops.object.camera_add(location=(0, -6.4, 0.15), rotation=(math.radians(90), 0, 0))
    cam = bpy.context.object
    cam.data.lens = 68
    scene.camera = cam

    # Subject: emissive band.
    bpy.ops.mesh.primitive_plane_add(size=1)
    rib = bpy.context.object
    rib.scale = (0.85, 1, 3.2)
    rib.rotation_euler = (math.radians(90), 0, 0)
    rmat = bpy.data.materials.new("RM")
    rmat.use_nodes = True
    rnt = rmat.node_tree
    rnt.nodes.clear()
    r_out = rnt.nodes.new("ShaderNodeOutputMaterial")
    r_em = rnt.nodes.new("ShaderNodeEmission")
    r_em.inputs["Color"].default_value = (0.75, 0.45, 1.0, 1)
    r_em.inputs["Strength"].default_value = 5.0
    rnt.links.new(r_em.outputs["Emission"], r_out.inputs["Surface"])
    rib.data.materials.append(rmat)

    # Volume: a thin slab behind the subject, not a cube around the scene.
    bpy.ops.mesh.primitive_cube_add(size=1, location=(0, 2.4, 0))
    vol = bpy.context.object
    vol.scale = (7.0, depth_scale, 9.0)
    vmat = bpy.data.materials.new("VM")
    vmat.use_nodes = True
    vnt = vmat.node_tree
    vnt.nodes.clear()
    v_out = vnt.nodes.new("ShaderNodeOutputMaterial")
    pv = vnt.nodes.new("ShaderNodeVolumePrincipled")
    pv.inputs["Density"].default_value = density
    pv.inputs["Color"].default_value = (0.55, 0.32, 0.95, 1)
    pv.inputs["Emission Strength"].default_value = 0.0
    pv.inputs["Anisotropy"].default_value = 0.5
    vnt.links.new(pv.outputs["Volume"], v_out.inputs["Volume"])
    vol.data.materials.append(vmat)

    # One light inside the slab.
    bpy.ops.object.light_add(type="POINT", location=(0, 2.4, 0.3))
    lamp = bpy.context.object
    lamp.data.energy = energy
    lamp.data.color = (0.55, 0.32, 1.0)
    lamp.data.shadow_soft_size = 1.4

    return scene


CASES = [
    ("d005_e0060", 0.005, 60.0, 0.8),
    ("d010_e0120", 0.010, 120.0, 0.8),
    ("d020_e0240", 0.020, 240.0, 0.8),
    ("d010_e0060", 0.010, 60.0, 0.5),
    ("d005_e0020", 0.005, 20.0, 0.5),
    ("d002_e0010", 0.002, 10.0, 0.4),
]

for name, density, energy, depth in CASES:
    scene = build(density, energy, depth)
    scene.render.filepath = os.path.join(OUT, f"{name}.png")
    bpy.ops.render.render(write_still=True)
    print("WROTE", name, "density=", density, "energy=", energy, "depth=", depth)

print("SWEEP_DONE", OUT)
