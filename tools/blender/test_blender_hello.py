"""Smoke test: can Blender run headless and render a single frame here?

Run: blender -b -P test_blender_hello.py
"""
import bpy
import sys

print("=" * 60)
print("BLENDER HEADLESS OK")
print("version:", bpy.app.version_string)
print("scene engines:", [i.identifier for i in bpy.types.RenderSettings.bl_rna.properties["engine"].enum_items])

# EEVEE Next in 4.2 is BLENDER_EEVEE_NEXT
scene = bpy.context.scene
print("current engine:", scene.render.engine)

# Try to set EEVEE Next
for candidate in ("BLENDER_EEVEE_NEXT", "BLENDER_EEVEE"):
    try:
        scene.render.engine = candidate
        print("set engine to:", candidate)
        break
    except Exception as exc:  # noqa: BLE001
        print("could not set", candidate, "->", exc)

# Minimal scene: a cube and a light.
bpy.ops.object.select_all(action="SELECT")
bpy.ops.object.delete()
bpy.ops.mesh.primitive_monkey_add()
bpy.ops.object.light_add(type="AREA", location=(3, -3, 4))
bpy.ops.object.camera_add(location=(0, -5, 0), rotation=(1.5708, 0, 0))
scene.camera = bpy.context.object

scene.render.resolution_x = 256
scene.render.resolution_y = 256
scene.render.filepath = "C:/temp/blender_test.png"
scene.render.image_settings.file_format = "PNG"

try:
    bpy.ops.render.render(write_still=True)
    print("RENDER OK ->", scene.render.filepath)
except Exception as exc:  # noqa: BLE001
    print("RENDER FAILED:", exc)
    sys.exit(1)
