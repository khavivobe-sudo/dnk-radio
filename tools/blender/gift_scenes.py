"""Hand-written Blender scenes for gifts whose look cannot be faked cheaply.

Registered by `render_dnk_gift.py`. Every helper it needs is injected by the host,
so the materials, studio rig and 9:16 framing stay consistent with the built-in
scenes.

## What went wrong the first time, and the rule that fixes it

**The firework** was built from `ico_sphere` meshes of constant size and constant
emission. Every spark therefore had the same pixel brightness and the same radius,
so it read as polka dots rather than burning embers. A real shell has *falloff*:
brightness, size and colour all drop with distance from the break.

The fix is not a better sphere. It is a single **point cloud** with a per-point
colour and radius, instanced through geometry nodes, so each spark carries its own
heat in one draw call. Colour ramps white-hot to amber to deep red, and the alpha
that drives brightness is the same number that drives scale.

**The petals** were single-sided sheets lit from the front, so they read as flat
cutouts. What makes a petal dimensional is its *edge*: light passes through, so
the rim is brighter and warmer than the face. That needs (a) a translucent term
weighted by viewing angle, not a fixed 50/50 mix, and (b) a backlight behind the
drift for that translucency to have a source. Both are in now.

Both scenes also gained real depth: a shallow f-stop so petals at different depths
go soft, and a haze volume for the firework so the sparks sit in air.
"""
from __future__ import annotations

import math
import random

import bpy
from mathutils import Vector

# The host script owns the scene; this module is exec'd next to it, so it reads
# the live context rather than receiving it as a parameter (the object only exists
# after Blender's context is up).
scene = bpy.context.scene


def register(*, principled, glass, bevel, add_area_light, add_camera,
             add_refraction_backdrop, add_volume, ARGS):
    """Build both extra scenes and hand them back keyed by gift code.

    The host script calls this with its own helpers, so these scenes share its
    material conventions, studio rig and framing rather than re-implementing them
    (and drifting out of sync).
    """

    # ------------------------------------------------------------------ petals
    def build_petals() -> None:
        """`hoa_anh_dao` — cherry petals tumbling in still air, backlit."""
        petal = bpy.data.materials.new("Petal")
        petal.use_nodes = True
        nt = petal.node_tree
        nt.nodes.clear()
        out = nt.nodes.new("ShaderNodeOutputMaterial")
        mix = nt.nodes.new("ShaderNodeMixShader")
        diff = nt.nodes.new("ShaderNodeBsdfDiffuse")
        trans = nt.nodes.new("ShaderNodeBsdfTranslucent")
        diff.inputs["Color"].default_value = (0.99, 0.52, 0.62, 1.0)
        trans.inputs["Color"].default_value = (1.0, 0.70, 0.78, 1.0)
        # View-angle weighting instead of a fixed mix. A petal seen face-on is
        # mostly diffuse (you see the surface); seen edge-on it is mostly
        # translucent (you see through it). A constant Fac cannot show both, and
        # that is exactly why the first version read as painted card.
        fresnel = nt.nodes.new("ShaderNodeFresnel")
        fresnel.inputs["IOR"].default_value = 1.33
        nt.links.new(fresnel.outputs["Fac"], mix.inputs["Fac"])
        nt.links.new(diff.outputs["BSDF"], mix.inputs[1])
        nt.links.new(trans.outputs["BSDF"], mix.inputs[2])

        # A whisper of emission so a rim never goes to flat grey against the dark.
        emit = nt.nodes.new("ShaderNodeEmission")
        emit.inputs["Color"].default_value = (1.0, 0.60, 0.68, 1.0)
        emit.inputs["Strength"].default_value = 0.08
        add = nt.nodes.new("ShaderNodeAddShader")
        nt.links.new(mix.outputs["Shader"], add.inputs[0])
        nt.links.new(emit.outputs["Emission"], add.inputs[1])
        nt.links.new(add.outputs["Shader"], out.inputs["Surface"])

        stem = principled("PetalStem", base=(0.30, 0.18, 0.14), rough=0.62)

        def petal_sheet(location, rotation, width, length, cup_amount):
            """One petal: a subdivided sheet, cupped along and across its length.

            The cup is what makes it dimensional. A flat card rotated in space
            still presents a single normal and a single flat tone; a cupped petal
            carries a gradient across its own face, which is what the eye reads as
            curvature. `cup_amount` varies per petal so the drift does not look
            like twenty copies of one shape.
            """
            bpy.ops.mesh.primitive_grid_add(
                x_subdivisions=10, y_subdivisions=14, size=1.0, location=location,
            )
            obj = bpy.context.object
            obj.rotation_euler = rotation
            mesh = obj.data
            for v in mesh.vertices:
                x, y, z = v.co
                # x across the width (-0.5..0.5), y along the length (-0.5..0.5).
                narrow = 1.0 - 0.60 * max(0.0, y) ** 1.5
                cup = cup_amount * (x * x) * (1.0 - 0.45 * max(0.0, y))
                camber = -0.28 * (y * y)
                lift = 0.32 * max(0.0, y) ** 1.5
                v.co.x = x * narrow * width
                v.co.y = y * length
                v.co.z = z + cup + camber + lift
            for poly in mesh.polygons:
                poly.use_smooth = True
            obj.data.materials.append(petal)
            solid = obj.modifiers.new("Thickness", "SOLIDIFY")
            solid.thickness = 0.005
            solid.offset = 0.0
            return obj

        rng = random.Random(20261202)
        count = 22
        for i in range(count):
            t = i / (count - 1)
            angle = t * 6.4 + rng.uniform(-0.5, 0.5)
            radius = 0.12 + 0.40 * (t ** 0.65) + rng.uniform(-0.04, 0.04)
            petal_sheet(
                (radius * math.cos(angle), rng.uniform(-0.50, 0.50),
                 -0.44 + 1.10 * t + rng.uniform(-0.05, 0.05)),
                (rng.uniform(-1.0, 1.0), rng.uniform(-1.0, 1.0),
                 rng.uniform(0, math.tau)),
                rng.uniform(0.075, 0.125),
                rng.uniform(0.085, 0.150),
                rng.uniform(0.35, 0.80),
            )

        # Two short twigs, pushed behind the drift. They read as a branch seen
        # through the petals instead of pins stuck into each one.
        for _ in range(2):
            bpy.ops.mesh.primitive_cylinder_add(
                vertices=8, radius=0.007, depth=rng.uniform(0.7, 1.0),
                location=(rng.uniform(-0.5, 0.5), rng.uniform(0.35, 0.65),
                          rng.uniform(-0.5, -0.1)),
            )
            twig = bpy.context.object
            twig.rotation_euler = (rng.uniform(-0.4, 0.4), rng.uniform(-0.4, 0.4),
                                   rng.uniform(0, math.tau))
            twig.data.materials.append(stem)

        if not ARGS.no_volume:
            add_volume((-1.4, -1.0, -1.0), (1.4, 1.5, 1.6), 0.008, (0.85, 0.55, 0.62))

        # Warm light BEHIND the drift. Translucent petals only read as translucent
        # when there is something behind them to transmit; without this the
        # Fresnel mix has nothing to show and the petals stay flat.
        back_data = bpy.data.lights.new("Backlight", type="AREA")
        back_data.energy = 200
        back_data.size = 1.6
        back_data.color = (1.0, 0.72, 0.66)
        back = bpy.data.objects.new("Backlight", back_data)
        scene.collection.objects.link(back)
        back.location = (0.15, 1.15, 0.55)
        back.rotation_euler = (
            Vector((0, 0, 0.1)) - Vector(back.location)
        ).to_track_quat("-Z", "Y").to_euler()

        add_area_light("Key", (0.9, -1.5, 1.2), 55, 1.3, (1.0, 0.94, 0.90))
        add_area_light("Fill", (0.0, -1.0, -0.7), 18, 1.6, (1.0, 0.86, 0.88))

        # f/1.6: petals at different depths MUST defocus, or the drift collapses
        # into one flat plane of cutouts.
        add_camera((0.34, -2.15, 0.26), look_at=(0, 0, 0.02), lens=95, fstop=1.6)

    # --------------------------------------------------------------- firework
    def build_firework() -> None:
        """`phao_dang` — a shell break with cooling sparks, as camera-facing quads.

        Three attempts to carry per-spark heat through instanced geometry all
        failed, and measurement said why each time: instanced spheres do not inherit
        the cloud object's material (every spark rendered as Cycles' grey diffuse);
        once the material was stamped onto them they lost the point-domain colour
        attribute and went completely black. Vertex colours do not survive
        `Instance on Points` — that is an attribute-domain problem, not a tuning
        problem, which is why every brightness change measured identical.

        So the sparks are plain geometry: one camera-facing quad per spark, built in
        Python. Each quad carries its heat colour on all four corners, its streak
        direction lies in the picture plane, and the soft round shape comes from a
        UV-space radial ramp in the shader. No instancing and no attribute plumbing,
        so there is nothing left to silently drop.
        """
        rng = random.Random(20261202)
        rays, per_ray = 96, 9
        origin = Vector((0.0, 0.0, 0.12))
        cam_pos = Vector((0.16, -2.05, 0.24))

        # Screen basis. Every quad faces the camera and every streak lies in the
        # picture plane; a stray 3D orientation would leave half the sparks edge-on
        # and therefore invisible.
        forward = (origin - cam_pos).normalized()
        right = forward.cross(Vector((0.0, 0.0, 1.0))).normalized()
        up = right.cross(forward).normalized()

        verts: list[tuple[float, float, float]] = []
        faces: list[tuple[int, int, int, int]] = []
        uvs: list[tuple[float, float]] = []
        colors: list[tuple[float, float, float, float]] = []

        # A second, much softer copy of every spark. See the halo comment below.
        hverts: list[tuple[float, float, float]] = []
        hfaces: list[tuple[int, int, int, int]] = []
        huvs: list[tuple[float, float]] = []
        hcolors: list[tuple[float, float, float, float]] = []

        for r in range(rays):
            # Golden-angle sphere: even coverage without clustering, the way a real
            # shell breaks.
            theta = math.acos(1.0 - 2.0 * (r + 0.5) / rays)
            phi = r * 2.399963229728653
            direction = Vector((
                math.sin(theta) * math.cos(phi),
                math.sin(theta) * math.sin(phi),
                math.cos(theta),
            ))
            ray_len = 0.34 * rng.uniform(0.76, 1.0)
            for k in range(per_ray):
                f = (k + 1) / per_ray
                # Decelerating expansion: a shell loses speed as it opens.
                dist = ray_len * (1.0 - math.exp(-2.4 * f)) / (1.0 - math.exp(-2.4))
                # Droop: an ember is not weightless. Without this the burst is a
                # perfect sphere, which the eye reads as a graphic, not a shell.
                droop = -0.16 * (f ** 2.2)
                pos = origin + direction * dist + Vector((
                    rng.uniform(-0.009, 0.009),
                    rng.uniform(-0.009, 0.009),
                    droop + rng.uniform(-0.009, 0.009),
                ))

                # Heat ramp: white-hot core, then amber, then deep red as it cools.
                # Saturation is deliberately strong, because a subtle ramp is
                # indistinguishable from white once AgX rolls the highlights off.
                heat = 1.0 - f
                if heat > 0.72:
                    c = (1.0, 0.94, 0.80)
                elif heat > 0.34:
                    t = (heat - 0.34) / 0.38
                    c = (1.0, 0.42 + 0.50 * t, 0.06 + 0.62 * t)
                else:
                    t = heat / 0.34
                    c = (1.0, 0.05 + 0.34 * t, 0.02 + 0.03 * t)
                alpha = 0.16 + 0.84 * (heat ** 1.5)

                # Streak axis in screen space: the direction the spark is flying,
                # projected onto the picture plane. A moving point of light is a
                # short bright line, not a bead.
                g = pos - origin
                gs = Vector((g.dot(right), g.dot(up), 0.0))
                if gs.length < 1e-6:
                    gs = Vector((1.0, 0.0, 0.0))
                gs.normalize()
                perp = Vector((-gs.y, gs.x, 0.0))
                # Narrow and short. A wide quad turns every ray into a continuous
                # glowing ribbon and the burst reads as one starfish; individual
                # straight dashes let the eye count the sparks.
                half_len = 0.008 + 0.020 * heat
                half_wid = 0.0040 + 0.0075 * heat

                base = len(verts)
                for su, sv in ((-1, -1), (1, -1), (1, 1), (-1, 1)):
                    du = (gs.x * half_len * su + perp.x * half_wid * sv)
                    dv = (gs.y * half_len * su + perp.y * half_wid * sv)
                    corner = pos + right * du + up * dv
                    verts.append((corner.x, corner.y, corner.z))
                faces.append((base, base + 1, base + 2, base + 3))
                uvs.extend(((0.0, 0.0), (1.0, 0.0), (1.0, 1.0), (0.0, 1.0)))
                for _ in range(4):
                    colors.append((c[0], c[1], c[2], alpha))

                # Halo quad: same heat colour, much larger, much dimmer. A real
                # photograph of a firework shows every spark sitting inside a soft
                # pool of light because the lens and the air both scatter it.
                # Without this the sparks are hard-edged shards on black, which is
                # what "looks like a video-game effect" actually means.
                hbase = len(hverts)
                hw = half_wid * 2.0
                hl = half_len * 1.15
                for su, sv in ((-1, -1), (1, -1), (1, 1), (-1, 1)):
                    du = (gs.x * hl * su + perp.x * hw * sv)
                    dv = (gs.y * hl * su + perp.y * hw * sv)
                    corner = pos + right * du + up * dv
                    hverts.append((corner.x, corner.y, corner.z))
                hfaces.append((hbase, hbase + 1, hbase + 2, hbase + 3))
                huvs.extend(((0.0, 0.0), (1.0, 0.0), (1.0, 1.0), (0.0, 1.0)))
                for _ in range(4):
                    hcolors.append((c[0], c[1], c[2], alpha))

        mesh = bpy.data.meshes.new("Sparks")
        mesh.from_pydata(verts, [], faces)
        mesh.update()
        cloud = bpy.data.objects.new("Sparks", mesh)
        scene.collection.objects.link(cloud)

        col = mesh.color_attributes.new(name="Col", type="FLOAT_COLOR", domain="POINT")
        for i, c in enumerate(colors):
            col.data[i].color = c
        uv_layer = mesh.uv_layers.new(name="UVMap")
        for loop in mesh.loops:
            uv_layer.data[loop.index].uv = uvs[loop.vertex_index]

        # Emission colour and brightness both come from the corner colour, so a
        # cooled spark is genuinely dimmer and redder instead of just tinted.
        spark = bpy.data.materials.new("SparkCloud")
        spark.use_nodes = True
        snt = spark.node_tree
        snt.nodes.clear()
        sout = snt.nodes.new("ShaderNodeOutputMaterial")

        s_col = snt.nodes.new("ShaderNodeVertexColor")
        s_col.layer_name = "Col"
        s_emit = snt.nodes.new("ShaderNodeEmission")
        snt.links.new(s_col.outputs["Color"], s_emit.inputs["Color"])

        s_bright = snt.nodes.new("ShaderNodeMath")
        s_bright.operation = "POWER"
        s_bright.inputs[1].default_value = 1.6
        snt.links.new(s_col.outputs["Alpha"], s_bright.inputs[0])
        s_mul = snt.nodes.new("ShaderNodeMath")
        s_mul.operation = "MULTIPLY"
        # Measured against AgX: above ~8 every spark clips to white and the heat
        # ramp disappears from the render entirely.
        s_mul.inputs[1].default_value = 4.0
        snt.links.new(s_bright.outputs["Value"], s_mul.inputs[0])
        snt.links.new(s_mul.outputs["Value"], s_emit.inputs["Strength"])

        # Soft round point from the quad's own UVs: centre bright, rim transparent.
        # Sample the soft falloff in the quad's CROSS axis only, and keep the long
        # axis nearly flat: that produces a straight bright dash with feathered
        # sides, which is what a moving ember looks like in a photograph. A fully
        # radial falloff turns each dash into a lozenge and the burst into beads.
        s_uv = snt.nodes.new("ShaderNodeUVMap")
        s_sep = snt.nodes.new("ShaderNodeSeparateXYZ")
        snt.links.new(s_uv.outputs["UV"], s_sep.inputs["Vector"])
        s_across = snt.nodes.new("ShaderNodeMath")
        s_across.operation = "MULTIPLY"
        s_across.inputs[1].default_value = 2.0
        snt.links.new(s_sep.outputs["Y"], s_across.inputs[0])
        s_shift = snt.nodes.new("ShaderNodeMath")
        s_shift.operation = "SUBTRACT"
        s_shift.inputs[1].default_value = 1.0
        snt.links.new(s_across.outputs["Value"], s_shift.inputs[0])
        s_abs = snt.nodes.new("ShaderNodeMath")
        s_abs.operation = "ABSOLUTE"
        snt.links.new(s_shift.outputs["Value"], s_abs.inputs[0])
        # Fade the ends of the dash so a streak tapers instead of stopping square.
        s_along = snt.nodes.new("ShaderNodeMath")
        s_along.operation = "POWER"
        s_along.inputs[1].default_value = 3.0
        snt.links.new(s_sep.outputs["X"], s_along.inputs[0])
        s_end = snt.nodes.new("ShaderNodeMath")
        s_end.operation = "SUBTRACT"
        s_end.inputs[0].default_value = 1.0
        snt.links.new(s_along.outputs["Value"], s_end.inputs[1])
        s_comb = snt.nodes.new("ShaderNodeMath")
        s_comb.operation = "ADD"
        snt.links.new(s_abs.outputs["Value"], s_comb.inputs[0])
        snt.links.new(s_end.outputs["Value"], s_comb.inputs[1])
        s_dist = snt.nodes.new("ShaderNodeMath")
        s_dist.operation = "MULTIPLY"
        s_dist.inputs[1].default_value = 0.5
        snt.links.new(s_comb.outputs["Value"], s_dist.inputs[0])
        s_ramp = snt.nodes.new("ShaderNodeValToRGB")
        s_ramp.color_ramp.interpolation = "EASE"
        s_ramp.color_ramp.elements[0].position = 0.0
        s_ramp.color_ramp.elements[0].color = (1, 1, 1, 1)
        # A hard, small core with a fast shoulder. The earlier 0.5 radius made the
        # quad glow across its whole width, which fused adjacent sparks into one
        # wavy ribbon instead of thousands of separate points of light.
        s_ramp.color_ramp.elements[1].position = 0.34
        s_ramp.color_ramp.elements[1].color = (0, 0, 0, 1)
        snt.links.new(s_dist.outputs["Value"], s_ramp.inputs["Fac"])

        s_trans = snt.nodes.new("ShaderNodeBsdfTransparent")
        s_mix = snt.nodes.new("ShaderNodeMixShader")
        snt.links.new(s_ramp.outputs["Color"], s_mix.inputs["Fac"])
        snt.links.new(s_trans.outputs["BSDF"], s_mix.inputs[1])
        snt.links.new(s_emit.outputs["Emission"], s_mix.inputs[2])
        snt.links.new(s_mix.outputs["Shader"], sout.inputs["Surface"])
        cloud.data.materials.append(spark)

        # ---------------------------------------------------------------- halo
        hmesh = bpy.data.meshes.new("SparkHalo")
        hmesh.from_pydata(hverts, [], hfaces)
        hmesh.update()
        halo_obj = bpy.data.objects.new("SparkHalo", hmesh)
        scene.collection.objects.link(halo_obj)

        hcol = hmesh.color_attributes.new(name="Col", type="FLOAT_COLOR", domain="POINT")
        for i, c in enumerate(hcolors):
            hcol.data[i].color = c
        huv = hmesh.uv_layers.new(name="UVMap")
        for loop in hmesh.loops:
            huv.data[loop.index].uv = huvs[loop.vertex_index]

        halo_mat = bpy.data.materials.new("SparkHalo")
        halo_mat.use_nodes = True
        hnt = halo_mat.node_tree
        hnt.nodes.clear()
        hout = hnt.nodes.new("ShaderNodeOutputMaterial")
        h_vc = hnt.nodes.new("ShaderNodeVertexColor")
        h_vc.layer_name = "Col"
        h_em = hnt.nodes.new("ShaderNodeEmission")
        hnt.links.new(h_vc.outputs["Color"], h_em.inputs["Color"])
        # Halo strength is independent of the core: it must be dim enough to read
        # as scattered light and not as a second, blurrier firework.
        h_str = hnt.nodes.new("ShaderNodeMath")
        h_str.operation = "MULTIPLY"
        h_str.inputs[1].default_value = 0.16
        hnt.links.new(h_vc.outputs["Alpha"], h_str.inputs[0])
        hnt.links.new(h_str.outputs["Value"], h_em.inputs["Strength"])

        # Wide, smooth radial ramp in UV space: bright middle, gone at the rim.
        h_uv = hnt.nodes.new("ShaderNodeUVMap")
        h_sub = hnt.nodes.new("ShaderNodeVectorMath")
        h_sub.operation = "SUBTRACT"
        h_sub.inputs[1].default_value = (0.5, 0.5, 0.0)
        hnt.links.new(h_uv.outputs["UV"], h_sub.inputs[0])
        h_len = hnt.nodes.new("ShaderNodeVectorMath")
        h_len.operation = "LENGTH"
        hnt.links.new(h_sub.outputs["Vector"], h_len.inputs[0])
        h_ramp = hnt.nodes.new("ShaderNodeValToRGB")
        h_ramp.color_ramp.interpolation = "EASE"
        h_ramp.color_ramp.elements[0].position = 0.0
        h_ramp.color_ramp.elements[0].color = (1, 1, 1, 1)
        h_ramp.color_ramp.elements[1].position = 0.5
        h_ramp.color_ramp.elements[1].color = (0, 0, 0, 1)
        hnt.links.new(h_len.outputs["Value"], h_ramp.inputs["Fac"])

        h_tr = hnt.nodes.new("ShaderNodeBsdfTransparent")
        h_mix = hnt.nodes.new("ShaderNodeMixShader")
        hnt.links.new(h_ramp.outputs["Color"], h_mix.inputs["Fac"])
        hnt.links.new(h_tr.outputs["BSDF"], h_mix.inputs[1])
        hnt.links.new(h_em.outputs["Emission"], h_mix.inputs[2])
        hnt.links.new(h_mix.outputs["Shader"], hout.inputs["Surface"])
        halo_obj.data.materials.append(halo_mat)

        # The break itself: a hot core that lights the burst and the haze.
        bpy.ops.mesh.primitive_ico_sphere_add(
            subdivisions=2, radius=0.028, location=tuple(origin),
        )
        core = bpy.context.object
        core_mat = principled("BurstCore", base=(1.0, 0.95, 0.82), rough=0.28,
                             emission=(1.0, 0.92, 0.70), emit_strength=14.0)
        core.data.materials.append(core_mat)

        if not ARGS.no_volume:
            # Haze so the sparks sit in air; the core lights it from inside.
            add_volume((-1.4, -1.0, -1.0), (1.4, 1.4, 1.6), 0.012, (0.62, 0.42, 0.32))

        # A point light at the break makes the nearest sparks catch light without
        # flattening the falloff.
        core_light = bpy.data.lights.new("BurstLight", type="POINT")
        core_light.energy = 45
        core_light.color = (1.0, 0.82, 0.60)
        core_light.shadow_soft_size = 0.04
        cl = bpy.data.objects.new("BurstLight", core_light)
        scene.collection.objects.link(cl)
        cl.location = tuple(origin)
        cl.data.volume_factor = 2.0

        add_area_light("Ambient", (0.6, -1.4, 0.9), 8, 1.8, (1.0, 0.86, 0.72))

        add_camera(tuple(cam_pos), look_at=(0, 0, 0.12), lens=95, fstop=2.0)

    return {"hoa_anh_dao": build_petals, "phao_dang": build_firework}
