"""Isolate which scene element is washing out the frame.

Renders four low-res stills with one element disabled each, so the culprit is
identified by measurement rather than by guessing:

  A  world only          (no volume, no ribbon, no dust)
  B  world + volume      (no ribbon, no dust)
  C  world + ribbon      (no volume, no dust)
  D  world + volume with emission disabled

Run: blender -b -P debug_wash.py
"""
import math
import os
import sys

import bpy

OUT = r"C:\Users\dunuk\Documents\deepseek-harness\default-workspace\DNK-Radio-v3.3.0\out\debug"
os.makedirs(OUT, exist_ok=True)

# Reuse the real renderer by executing it with --preview off but we need variants,
# so instead build a minimal scene here that mirrors the real one's key numbers.
bpy.ops.object.select_all(action="SELECT")
bpy.ops.object.delete(use_global=False)

scene = bpy.context.scene
scene.render.engine = "BLENDER_EEVEE_NEXT"
scene.render.resolution_x = 270
scene.render.resolution_y = 480
scene.eevee.taa_render_samples = 16
scene.eevee.use_volumetric_lights = True
scene.view_settings.view_transform = "AgX"
scene.view_settings.exposure = -0.35

# World: same lavender gradient as the real scene.
world = bpy.data.worlds.new("W")
scene.world = world
world.use_nodes = True
wnt = world.node_tree
wnt.nodes.clear()
w_out = wnt.nodes.new("ShaderNodeOutputWorld")
w_bg = wnt.nodes.new("ShaderNodeBackground")
w_bg.inputs["Strength"].default_value = 0.12
w_bg.inputs["Color"].default_value = (0.075, 0.045, 0.135, 1)
wnt.links.new(w_bg.outputs["Background"], w_out.inputs["Surface"])

# Camera.
bpy.ops.object.camera_add(location=(0, -6.4, 0.15), rotation=(math.radians(90), 0, 0))
cam = bpy.context.object
cam.data.lens = 68
scene.camera = cam

# Subject: a bright emissive plane.
bpy.ops.mesh.primitive_plane_add(size=1)
rib = bpy.context.object
rib.scale = (0.85, 1, 4.6)
rib.rotation_euler = (math.radians(90), 0, 0)
rmat = bpy.data.materials.new("RM")
rmat.use_nodes = True
rnt = rmat.node_tree
rnt.nodes.clear()
r_out = rnt.nodes.new("ShaderNodeOutputMaterial")
r_em = rnt.nodes.new("ShaderNodeEmission")
r_em.inputs["Color"].default_value = (0.9, 0.7, 1.0, 1)
r_em.inputs["Strength"].default_value = 4.2
rnt.links.new(r_em.outputs["Emission"], r_out.inputs["Surface"])
rib.data.materials.append(rmat)

# Volume.
bpy.ops.mesh.primitive_cube_add(size=9, location=(0, 3.2, 0))
vol = bpy.context.object
vmat = bpy.data.materials.new("VM")
vmat.use_nodes = True
vnt = vmat.node_tree
vnt.nodes.clear()
v_out = vnt.nodes.new("ShaderNodeOutputMaterial")
pv = vnt.nodes.new("ShaderNodeVolumePrincipled")
pv.inputs["Density"].default_value = 0.085
pv.inputs["Color"].default_value = (0.42, 0.22, 0.86, 1)
pv.inputs["Emission Strength"].default_value = 0.10
pv.inputs["Emission Color"].default_value = (0.22, 0.08, 0.46, 1)
vnt.links.new(pv.outputs["Volume"], v_out.inputs["Volume"])
vol.data.materials.append(vmat)

# Backlight.
bpy.ops.object.light_add(type="AREA", location=(0, 2.9, 0.4), rotation=(math.radians(-90), 0, 0))
lamp = bpy.context.object
lamp.data.size = 2.4
lamp.data.energy = 320


def render(name: str) -> None:
    scene.render.filepath = os.path.join(OUT, f"{name}.png")
    bpy.ops.render.render(write_still=True)
    print("WROTE", name)


# A: world only.
rib.hide_render = True
vol.hide_render = True
lamp.hide_render = True
render("A_world_only")

# B: world + volume.
rib.hide_render = True
vol.hide_render = False
render("B_world_volume")

# B2: world + volume with emission disabled (is the volume self-lit?).
pv.inputs["Emission Strength"].default_value = 0.0
render("B2_volume_no_emission")
pv.inputs["Emission Strength"].default_value = 0.10

# C: world + ribbon only.
vol.hide_render = True
rib.hide_render = False
render("C_world_ribbon")

# D: everything.
vol.hide_render = False
render("D_all")

print("DEBUG_DONE", OUT)
