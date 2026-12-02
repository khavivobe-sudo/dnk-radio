"""Does Cycles render the volumetric nebula correctly here?

EEVEE Next produced either flat fog (self-emissive volume) or nothing at all
(non-emissive volume with interior lights). Cycles integrates volumes physically,
so it should give a real light shaft. This tests both, at low resolution, before
committing the production render to Cycles.

Run: blender -b -P test_cycles_volume.py
"""
import math
import os

import bpy

OUT = r"C:\Users\dunuk\Documents\deepseek-harness\default-workspace\DNK-Radio-v3.3.0\out\cyc"
os.makedirs(OUT, exist_ok=True)

bpy.ops.object.select_all(action="SELECT")
bpy.ops.object.delete(use_global=False)

scene = bpy.context.scene
scene.render.engine = "CYCLES"
scene.cycles.device = "CPU"
scene.cycles.samples = 24
scene.cycles.use_denoising = True
scene.render.resolution_x = 240
scene.render.resolution_y = 426
scene.view_settings.view_transform = "AgX"
scene.view_settings.exposure = -0.2
scene.render.film_transparent = False

# Nearly black world.
world = bpy.data.worlds.new("W")
scene.world = world
world.use_nodes = True
wnt = world.node_tree
wnt.nodes.clear()
w_out = wnt.nodes.new("ShaderNodeOutputWorld")
w_bg = wnt.nodes.new("ShaderNodeBackground")
w_bg.inputs["Strength"].default_value = 0.04
w_bg.inputs["Color"].default_value = (0.02, 0.012, 0.045, 1)
wnt.links.new(w_bg.outputs["Background"], w_out.inputs["Surface"])

bpy.ops.object.camera_add(location=(0, -6.4, 0.15), rotation=(math.radians(90), 0, 0))
cam = bpy.context.object
cam.data.lens = 68
scene.camera = cam

# Emissive band subject.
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
r_em.inputs["Color"].default_value = (0.72, 0.42, 1.0, 1)
r_em.inputs["Strength"].default_value = 6.0
rnt.links.new(r_em.outputs["Emission"], r_out.inputs["Surface"])
rib.data.materials.append(rmat)

# A thin volume slab behind the subject.
bpy.ops.mesh.primitive_cube_add(size=1, location=(0, 2.2, 0))
vol = bpy.context.object
vol.scale = (6.0, 2.0, 8.0)
vmat = bpy.data.materials.new("VM")
vmat.use_nodes = True
vnt = vmat.node_tree
vnt.nodes.clear()
v_out = vnt.nodes.new("ShaderNodeOutputMaterial")
pv = vnt.nodes.new("ShaderNodeVolumePrincipled")
pv.inputs["Density"].default_value = 0.06
pv.inputs["Color"].default_value = (0.58, 0.34, 0.96, 1)
pv.inputs["Emission Strength"].default_value = 0.0
pv.inputs["Anisotropy"].default_value = 0.45
vnt.links.new(pv.outputs["Volume"], v_out.inputs["Volume"])
vol.data.materials.append(vmat)

# Light inside the volume: this is what gets scattered into the shaft.
bpy.ops.object.light_add(type="POINT", location=(0, 2.2, 0.3))
lamp = bpy.context.object
lamp.data.energy = 420
lamp.data.color = (0.60, 0.36, 1.0)
lamp.data.shadow_soft_size = 1.2

for name, density, energy in (("cyc_a", 0.06, 420), ("cyc_b", 0.025, 260)):
    pv.inputs["Density"].default_value = density
    lamp.data.energy = energy
    scene.render.filepath = os.path.join(OUT, f"{name}.png")
    bpy.ops.render.render(write_still=True)
    print("WROTE", name)

print("CYCLES_DONE", OUT)
