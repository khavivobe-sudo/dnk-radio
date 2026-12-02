"""Fix the six parametric gift designs.

## Root cause behind every defect in the first preview

Every subject used a **pure Emission shader**. Emission ignores light entirely, so:

  * a crystal spire renders as a flat silhouette — its facets cannot catch light
    because the shader has no response to light;
  * an ember shard renders as a flat triangle;
  * a halo ring renders as a white band with no thickness;
  * the accretion disc renders as concentric circles with no perspective cue.

The fix is the shader, not per-design tweaking: blend Emission with a Principled
BSDF so ~30 % of the response is diffuse + specular. The object then has form (facets
catch the rim light, edges catch the fill) while still glowing.

## Per-design fixes after that

  solar    rings overflowed the frame → radius 0.92 → 0.40, additive spacing
  crystal  spire too plain            → add a bevel so edges catch a highlight
  ember    shards read as confetti    → tight helix, smaller shards, more of them
  halo     motes are pyramids         → 0.011 size so they read as points of light
  void     disc is a bullseye         → steep tilt so it reads as an ellipse

Run: python tools/fix_designs.py
"""
from __future__ import annotations

import ast
import io
import sys

P = r"C:\Users\dunuk\Documents\deepseek-harness\default-workspace\DNK-Radio-v3.3.0\tools\blender\render_gift_parametric.py"


def main() -> None:
    sys.stdout.reconfigure(encoding="utf-8")
    s = io.open(P, encoding="utf-8").read()
    applied = []

    # =====================================================================
    # 1) THE MATERIAL FIX — emission blended with a lit BSDF
    # =====================================================================
    old_mat = (
        '    out = nt.nodes.new("ShaderNodeOutputMaterial")\n'
        '    emis = nt.nodes.new("ShaderNodeEmission")\n'
        '    tex = nt.nodes.new("ShaderNodeTexCoord")\n'
        '    sep = nt.nodes.new("ShaderNodeSeparateXYZ")\n'
        '    ramp = nt.nodes.new("ShaderNodeValToRGB")\n'
        '    noise = nt.nodes.new("ShaderNodeTexNoise")\n'
        '    mix = nt.nodes.new("ShaderNodeMixRGB")\n'
        '    mix.blend_type = "MULTIPLY"\n'
        '    mix.inputs[0].default_value = 0.18'
    )

    new_mat = old_mat + '\n' + "\n".join([
        "",
        "    # A lit component is what gives the subject FORM.",
        "    #",
        "    # A pure Emission shader has zero response to light, so every facet, edge",
        "    # and curve collapses into a flat silhouette — which is exactly why the",
        "    # first preview looked like coloured stickers. Mixing ~30 % Principled back",
        "    # in lets the rim and fill lights sculpt the surface while the emission",
        "    # still carries the glow.",
        '    bsdf = nt.nodes.new("ShaderNodeBsdfPrincipled")',
        '    bsdf.inputs["Roughness"].default_value = 0.18',
        '    bsdf.inputs["Metallic"].default_value = 0.25',
        "    # Principled v2 socket names differ across Blender versions.",
        '    for socket, value in (("Coat Weight", 0.6), ("Coat Roughness", 0.1),',
        '                          ("Specular IOR Level", 0.85), ("IOR", 1.45)):',
        "        if socket in bsdf.inputs:",
        "            bsdf.inputs[socket].default_value = value",
        '    shader_mix = nt.nodes.new("ShaderNodeMixShader")',
        "    shader_mix.inputs[0].default_value = 0.30  # 30 % lit, 70 % emissive",
    ])

    if old_mat in s:
        s = s.replace(old_mat, new_mat, 1)
        applied.append("material: emission + lit BSDF")
    else:
        print("WARN: material head not matched")

    old_tail = (
        '    nt.links.new(mix.outputs[0], emis.inputs["Color"])\n'
        '    emis.inputs["Strength"].default_value = 1.5\n'
        '    nt.links.new(emis.outputs["Emission"], out.inputs["Surface"])'
    )
    new_tail = (
        '    nt.links.new(mix.outputs[0], emis.inputs["Color"])\n'
        '    nt.links.new(mix.outputs[0], bsdf.inputs["Base Color"])\n'
        '    emis.inputs["Strength"].default_value = 1.5\n'
        '    nt.links.new(emis.outputs["Emission"], shader_mix.inputs[1])\n'
        '    nt.links.new(bsdf.outputs["BSDF"], shader_mix.inputs[2])\n'
        '    nt.links.new(shader_mix.outputs[0], out.inputs["Surface"])'
    )
    if old_tail in s:
        s = s.replace(old_tail, new_tail, 1)
        applied.append("material: rewired through Mix Shader")
    else:
        print("WARN: material tail not matched")

    # =====================================================================
    # 2) per-design shape corrections
    # =====================================================================
    replacements = [
        # ---- solar: rings were 2x too big and overflowed the frame ------
        ('"shape": {"radius": 0.92, "tube": 0.11, "count": 3},',
         '"shape": {"radius": 0.40, "tube": 0.052, "count": 3},',
         "solar: radius"),
        ('        r = shape["radius"] * (1.0 + i * 0.18)\n'
         '        tube = shape["tube"] * (1.0 - i * 0.18)',
         '        # Additive, small spacing: a multiplicative factor on a 0.9-unit\n'
         '        # radius pushed the outer ring outside the frame.\n'
         '        r = shape["radius"] * (1.0 + i * 0.26)\n'
         '        tube = shape["tube"] * (1.0 - i * 0.16)',
         "solar: ring spacing"),
        # ---- ember: confetti -> a rising column ------------------------
        ('"shape": {"count": 90, "spread": 0.62, "height": 3.0},',
         '"shape": {"count": 220, "spread": 0.34, "height": 3.2},',
         "ember: shape"),
        ('        radius = shape["spread"] * (0.35 + 0.65 * abs(math.sin(i * 0.37)))',
         '        # A tight helix: the radius stays inside the column so the shards\n'
         '        # read as a rising stream rather than scattered confetti.\n'
         '        radius = shape["spread"] * (0.18 + 0.42 * abs(math.sin(i * 0.37)))',
         "ember: helix"),
        ('        s = 0.020 + 0.030 * abs(math.sin(i * 1.3))',
         '        s = 0.012 + 0.020 * abs(math.sin(i * 1.3))',
         "ember: shard size"),
        # ---- halo: motes were pyramids --------------------------------
        ('        s = 0.028\n        b = len(verts)',
         '        # Smaller motes: at 0.028 they read as solid pyramids; at 0.011\n'
         '        # they read as points of light, which is what they are.\n'
         '        s = 0.011\n        b = len(verts)',
         "halo: mote size"),
        ('"shape": {"radius": 0.80, "tube": 0.075, "count": 26},',
         '"shape": {"radius": 0.72, "tube": 0.045, "count": 40},',
         "halo: shape"),
        # ---- void: bullseye -> accretion disc ------------------------
        ('"shape": {"radius": 1.5, "inner": 0.34, "count": 3},',
         '"shape": {"radius": 0.95, "inner": 0.26, "count": 4},',
         "void: shape"),
        ('        obj.rotation_euler = (math.radians(76 + i * 2.5), 0, 0)',
         '        # A steep tilt turns concentric circles into an accretion disc: the\n'
         '        # viewer sees an ellipse and the near/far sides separate in depth.\n'
         '        obj.rotation_euler = (math.radians(80 + i * 2.0), 0, math.radians(i * 4))',
         "void: disc tilt"),
        ('bpy.ops.mesh.primitive_uv_sphere_add(radius=shape["inner"] * 0.95, location=(0, 0, 0))',
         'bpy.ops.mesh.primitive_uv_sphere_add(radius=shape["inner"] * 1.15, location=(0, 0, 0))',
         "void: horizon size"),
    ]

    for old, new, label in replacements:
        if old in s:
            s = s.replace(old, new, 1)
            applied.append(label)
        else:
            print(f"WARN: not found -> {label}")

    # ---- crystal: bevel so facets catch a highlight -------------------
    old_crystal = (
        "    # Flat shading on purpose: crystal facets must read as facets.\n"
        "    for poly in mesh.polygons:\n"
        "        poly.use_smooth = False\n"
        "    return [obj]"
    )
    new_crystal = "\n".join([
        "    # Flat shading on purpose: crystal facets must read as facets. With the",
        "    # lit component in the material each facet now catches the rim light at a",
        "    # different angle, which is what makes it read as a crystal, not a cone.",
        "    for poly in mesh.polygons:",
        "        poly.use_smooth = False",
        "",
        "    # A bevel rounds the edges just enough for a highlight to run along them —",
        "    # real stone is never perfectly sharp, and that highlight is the cue.",
        '    bev = obj.modifiers.new("bevel", "BEVEL")',
        "    bev.width = 0.012",
        "    bev.segments = 2",
        '    bev.limit_method = "ANGLE"',
        "",
        "    return [obj]",
    ])
    if old_crystal in s:
        s = s.replace(old_crystal, new_crystal, 1)
        applied.append("crystal: bevel")
    else:
        print("WARN: crystal block not found")

    ast.parse(s)
    io.open(P, "w", encoding="utf-8", newline="").write(s)
    print(f"applied {len(applied)} fixes:")
    for a in applied:
        print("  -", a)


if __name__ == "__main__":
    main()
