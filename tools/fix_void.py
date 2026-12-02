"""Fix the void design: the accretion disc still reads as concentric circles.

## Why the tilt did nothing

`primitive_torus_add` creates a torus lying in the **XY plane** (its axis is Z).
Rotating it about X by 80° should tip it toward the camera — but the camera looks
down −Y, so a torus tipped about X still presents its full circular profile. The
rotation that actually matters for this camera is about **X only if the torus starts
vertical**. It starts horizontal, so it must be rotated ~10° about X to be seen
almost edge-on, which is what an accretion disc looks like.

The correct mental model: an accretion disc is a flat annulus seen nearly edge-on.
So the torus needs a SMALL tilt from the vertical plane, not a large one from
horizontal.

Second problem: the disc was built from independent tori at increasing radii, which
produces visible concentric rings. A real disc is a continuous surface with a radial
density gradient. So build ONE annulus mesh instead, with a radial emission ramp.

Run: python tools/fix_void.py
"""
from __future__ import annotations

import ast
import io
import sys

P = r"C:\Users\dunuk\Documents\deepseek-harness\default-workspace\DNK-Radio-v3.3.0\tools\blender\render_gift_parametric.py"


def main() -> None:
    sys.stdout.reconfigure(encoding="utf-8")
    s = io.open(P, encoding="utf-8").read()

    # Replace the whole build_disc function.
    start = s.find("def build_disc(")
    end = s.find("BUILDERS = {")
    assert start > 0 and end > start, f"build_disc bounds {start}, {end}"

    new_fn = '''def build_disc(design: dict, mat: bpy.types.Material) -> list[bpy.types.Object]:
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
        z = math.sin(t * math.pi) * 0.045
        r = inner + (outer - inner) * t
        for j in range(segs_a):
            ang = (j / segs_a) * math.tau
            # A tiny wobble keeps the rim from being a perfect machine circle.
            rw = r * (1.0 + 0.018 * math.sin(ang * 5.0 + t * 3.0))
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
    obj.rotation_euler = (math.radians(78), 0, math.radians(-16))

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


'''

    s = s[:start] + new_fn + s[end:]

    # The disc needs a RADIAL gradient (inner hot, outer cold), not the generic
    # Z gradient every other design uses.
    old_grad = (
        '    nt.links.new(tex.outputs["Generated"], sep.inputs["Vector"])\n'
        '    axis_out = sep.outputs["Z"] if gradient_axis == "Z" else sep.outputs["X"]\n'
        '    nt.links.new(axis_out, ramp.inputs["Fac"])'
    )
    new_grad = (
        '    if gradient_axis == "RADIAL":\n'
        '        # For a flat annulus the meaningful axis is distance from the centre:\n'
        '        # hot at the inner edge, cold at the rim.\n'
        '        dist = nt.nodes.new("ShaderNodeVectorMath")\n'
        '        dist.operation = "LENGTH"\n'
        '        nt.links.new(tex.outputs["Object"], dist.inputs[0])\n'
        '        norm = nt.nodes.new("ShaderNodeMath")\n'
        '        norm.operation = "DIVIDE"\n'
        '        norm.inputs[1].default_value = max(0.01, design["shape"].get("radius", 1.0))\n'
        '        nt.links.new(dist.outputs["Value"], norm.inputs[0])\n'
        '        nt.links.new(norm.outputs[0], ramp.inputs["Fac"])\n'
        '    else:\n'
        '        nt.links.new(tex.outputs["Generated"], sep.inputs["Vector"])\n'
        '        axis_out = sep.outputs["Z"] if gradient_axis == "Z" else sep.outputs["X"]\n'
        '        nt.links.new(axis_out, ramp.inputs["Fac"])'
    )
    assert s.count(old_grad) == 1, "gradient block not found"
    s = s.replace(old_grad, new_grad, 1)

    # Edges of a radial ramp must be reversed: `edge` colour at the OUTER radius.
    s = s.replace(
        '    ramp.color_ramp.elements[0].color = (*design["edge"], 1)\n'
        '    ramp.color_ramp.elements[1].color = (*design["core"], 1)',
        '    if gradient_axis == "RADIAL":\n'
        '        ramp.color_ramp.elements[0].color = (*design["core"], 1)\n'
        '        ramp.color_ramp.elements[1].color = (*design["edge"], 1)\n'
        '    else:\n'
        '        ramp.color_ramp.elements[0].color = (*design["edge"], 1)\n'
        '        ramp.color_ramp.elements[1].color = (*design["core"], 1)',
        1,
    )

    # Use the radial gradient for the void design.
    s = s.replace(
        '    mat = make_emissive_material(f"{code}_mat", design)',
        '    axis = "RADIAL" if design["kind"] == "disc" else "Z"\n'
        '    mat = make_emissive_material(f"{code}_mat", design, gradient_axis=axis)',
        1,
    )

    ast.parse(s)
    io.open(P, "w", encoding="utf-8", newline="").write(s)
    print("build_disc rewritten: one annulus, edge-on, radial gradient")


if __name__ == "__main__":
    main()
