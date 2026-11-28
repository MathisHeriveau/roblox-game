"""
World decor models for Comet Raiders, built procedurally in Blender (1 unit = 1 Roblox stud).

  blender -b -P tools/models/decor.py -- --out assets/models --render build/models

Produces assets/models/decor.fbx. Every object is one MeshPart once imported; the game colours
and textures them (MapBuilder), so materials here are only for the preview renders.

Each prop kind is a group of pieces named <Kind><Piece>. The FIRST piece of a kind is its
reference: the whole group is shifted so the reference piece's bounding box is centred on the
origin in X/Y and starts at Z = 0. The game rebuilds a prop from the reference piece's bottom
centre, so the importer may move the model anywhere without breaking the layout.

  TreeA       TreeATrunk, TreeACanopy          round puffy meadow tree (style sheet)
  TreeB       TreeBTrunk, TreeBCanopy          taller, stacked-canopy variant
  Bush        Bush                             small leafy clump (ground decor)
  Pebble      Pebble                           flat faceted stone (ground decor)
  Cluster     ClusterRock, ClusterCrystals     desert crystal cluster on a sandstone rock
  Basalt      Basalt                           lava-field basalt columns
  Pillar      PillarRock, PillarCrystal        sky-zone rock with a tall crystal
  Arch        ArchRock, ArchCrystal            natural desert arch (walkable opening)
  Volcano     VolcanoCone, VolcanoLava         volcano with crater pool and lava rivers
  Island      IslandGrass, IslandRock          floating sky island

Rocks use flat shading (facets read as stone), foliage and grass caps smooth shading. Every mesh
gets box-projected UVs so Roblox materials (Rock, Sandstone, Basalt...) tile on it.
"""
import argparse
import math
import os
import sys

import bmesh
import bpy

sys.dont_write_bytecode = True  # no __pycache__ in the repo
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import luau_mesh  # noqa: E402
from mathutils import Matrix, Vector, noise
from mathutils.bvhtree import BVHTree

UV_SCALE = 1 / 8  # one material tile per 8 studs


# --------------------------------------------------------------------------------------------
# Mesh helpers
# --------------------------------------------------------------------------------------------


def box_uv(bm):
    uv = bm.loops.layers.uv.verify()
    bm.normal_update()
    for face in bm.faces:
        n = face.normal
        axis = max(range(3), key=lambda i: abs(n[i]))
        a, b = ((1, 2), (0, 2), (0, 1))[axis]
        for loop in face.loops:
            loop[uv].uv = (loop.vert.co[a] * UV_SCALE, loop.vert.co[b] * UV_SCALE)


def new_object(name, bm, smooth=False, recalc=True):
    if recalc:
        bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    box_uv(bm)
    mesh = bpy.data.meshes.new(name)
    bm.to_mesh(mesh)
    bm.free()
    obj = bpy.data.objects.new(name, mesh)
    bpy.context.scene.collection.objects.link(obj)
    for poly in obj.data.polygons:
        poly.use_smooth = smooth
    return obj


def lump(bm, center, radius, subdivisions=2, scale=(1, 1, 1)):
    """Icosphere added to bm; returns its vertices."""
    matrix = Matrix.Translation(center) @ Matrix.Diagonal((*scale, 1))
    result = bmesh.ops.create_icosphere(bm, subdivisions=subdivisions, radius=radius, matrix=matrix)
    return result["verts"]


def roughen(verts, amount, frequency, offset=(0, 0, 0), strata=0.0, strata_frequency=1.3):
    """Push vertices along their normals by Perlin noise (+ optional horizontal strata bands)."""
    shift = Vector(offset)
    moves = []
    for v in verts:
        n = noise.noise(v.co * frequency + shift)
        band = 0.5 + 0.5 * math.tanh(4 * math.sin(v.co.z * strata_frequency)) if strata else 0.0
        moves.append((v, v.normal.copy(), n * amount + band * strata))
    for v, normal, distance in moves:
        v.co += normal * distance


def tube(bm, centers, radii, sides=8, cap=True):
    """Loft rings along a path. radii[i] is a number or an (across, depth) pair."""
    rings = []
    count = len(centers)
    for i, c in enumerate(centers):
        tangent = (centers[min(i + 1, count - 1)] - centers[max(i - 1, 0)]).normalized()
        ref = Vector((0, 1, 0)) if abs(tangent.y) < 0.9 else Vector((1, 0, 0))
        u = tangent.cross(ref).normalized()
        w = tangent.cross(u).normalized()
        r = radii[i]
        rx, ry = r if isinstance(r, tuple) else (r, r)
        ring = []
        for k in range(sides):
            a = k / sides * 2 * math.pi
            ring.append(bm.verts.new(c + u * math.cos(a) * rx + w * math.sin(a) * ry))
        rings.append(ring)
    for i in range(count - 1):
        for k in range(sides):
            k2 = (k + 1) % sides
            bm.faces.new((rings[i][k], rings[i][k2], rings[i + 1][k2], rings[i + 1][k]))
    if cap:
        bm.faces.new(list(reversed(rings[0])))
        bm.faces.new(rings[-1])
    return rings


def revolve(bm, profile, segments, radius_at=None):
    """Revolve (r, z) profile points around Z. r == 0 makes a pole. radius_at(r, z, angle) -> r."""
    rings = []
    for r, z in profile:
        if r == 0:
            rings.append([bm.verts.new((0, 0, z))])
            continue
        ring = []
        for k in range(segments):
            a = k / segments * 2 * math.pi
            rr = radius_at(r, z, a) if radius_at else r
            ring.append(bm.verts.new((rr * math.cos(a), rr * math.sin(a), z)))
        rings.append(ring)
    for upper, lower in zip(rings, rings[1:]):
        for k in range(segments):
            k2 = (k + 1) % segments
            if len(upper) == 1:
                bm.faces.new((upper[0], lower[k], lower[k2]))
            elif len(lower) == 1:
                bm.faces.new((upper[k], lower[0], upper[k2]))
            else:
                bm.faces.new((upper[k], lower[k], lower[k2], upper[k2]))
    return rings


def crystal(bm, matrix, height, radius, sides=6, twist=0.35, shoulder=0.6):
    """Cut gem (same silhouette as the shard): point at the bottom, facet ring, shorter top point."""
    profile = ((height * shoulder, radius), (height * (shoulder + 0.16), radius * 0.72))
    rings = []
    for k, (z, r) in enumerate(profile):
        ring = []
        for i in range(sides):
            a = i / sides * 2 * math.pi + twist * k
            ring.append(bm.verts.new(matrix @ Vector((r * math.cos(a), r * math.sin(a), z))))
        rings.append(ring)
    top = bm.verts.new(matrix @ Vector((0, 0, height)))
    bottom = bm.verts.new(matrix @ Vector((0, 0, 0)))
    lower, upper = rings
    for i in range(sides):
        j = (i + 1) % sides
        bm.faces.new((lower[i], lower[j], upper[j]))
        bm.faces.new((lower[i], upper[j], upper[i]))
        bm.faces.new((upper[i], upper[j], top))
        bm.faces.new((lower[j], lower[i], bottom))


def placed(position, azimuth_deg=0.0, tilt_deg=0.0):
    """Matrix that tilts +Z outward by tilt_deg towards azimuth_deg, then moves to position."""
    return (
        Matrix.Translation(position)
        @ Matrix.Rotation(math.radians(azimuth_deg), 4, "Z")
        @ Matrix.Rotation(math.radians(tilt_deg), 4, "Y")
    )


# --------------------------------------------------------------------------------------------
# Trees and ground decor
# --------------------------------------------------------------------------------------------


def trunk(bm, height, base_radius, top_radius, bend, sides=7, steps=9):
    centers, radii = [], []
    for i in range(steps):
        t = i / (steps - 1)
        z = -0.6 + t * (height + 0.6)
        centers.append(Vector((bend * math.sin(t * 2.2), bend * 0.5 * math.sin(t * 1.4 + 1), z)))
        flare = 0.55 * max(0.0, 1 - (z + 0.6) / 1.8) ** 2
        radii.append(top_radius + (base_radius - top_radius) * (1 - t) + flare)
    tube(bm, centers, radii, sides)
    return centers


def branch(bm, start, direction, length, radius):
    end = start + direction.normalized() * length
    mid = start.lerp(end, 0.5) + Vector((0, 0, length * 0.12))
    tube(bm, [start, mid, end], [radius, radius * 0.8, radius * 0.55], sides=6)


def canopy(name, lumps, frequency=0.55, roughness=0.16):
    bm = bmesh.new()
    for center, radius in lumps:
        # Big lumps make the silhouette: give them more facets.
        verts = lump(bm, Vector(center), radius, subdivisions=3 if radius >= 2.7 else 2)
        bm.normal_update()
        roughen(verts, radius * roughness, frequency, offset=center)
    return new_object(name, bm, smooth=True)


def build_tree_a():
    bm = bmesh.new()
    path = trunk(bm, height=7.5, base_radius=1.0, top_radius=0.55, bend=0.4)
    branch(bm, path[6], Vector((1, 0.3, 0.9)), 2.6, 0.34)
    branch(bm, path[7], Vector((-0.8, 0.6, 0.8)), 2.2, 0.3)
    trunk_obj = new_object("TreeATrunk", bm, smooth=True)
    leaves = canopy(
        "TreeACanopy",
        [
            ((0.3, 0, 9.6), 4.3),
            ((3.1, 0.9, 8.3), 2.9),
            ((-2.7, 1.3, 8.6), 3.0),
            ((0.8, -2.9, 8.4), 2.9),
            ((-1.0, 2.8, 10.6), 2.8),
            ((1.4, 0.4, 12.4), 3.0),
            ((-2.0, -1.6, 11.2), 2.5),
        ],
    )
    return [trunk_obj, leaves]


def build_tree_b():
    bm = bmesh.new()
    path = trunk(bm, height=10.0, base_radius=0.85, top_radius=0.45, bend=0.3)
    branch(bm, path[5], Vector((0.9, -0.4, 0.7)), 2.2, 0.28)
    trunk_obj = new_object("TreeBTrunk", bm, smooth=True)
    leaves = canopy(
        "TreeBCanopy",
        [
            ((0.2, 0, 8.6), 3.6),
            ((2.5, -0.6, 7.6), 2.4),
            ((-2.3, 0.8, 7.9), 2.5),
            ((0.4, 0.3, 11.8), 3.1),
            ((-0.3, -0.2, 14.5), 2.3),
            ((1.7, 1.4, 10.4), 2.1),
        ],
        frequency=0.6,
    )
    return [trunk_obj, leaves]


def build_bush():
    bm = bmesh.new()
    for center, radius in (
        ((0, 0, 0.55), 0.95),
        ((0.95, 0.3, 0.42), 0.75),
        ((-0.85, 0.4, 0.45), 0.72),
        ((0.15, -0.85, 0.4), 0.7),
        ((0.2, 0.25, 1.15), 0.68),
    ):
        verts = lump(bm, Vector(center), radius, subdivisions=1)
        bm.normal_update()
        roughen(verts, radius * 0.12, 1.2, offset=center)
    return [new_object("Bush", bm, smooth=True)]


def build_pebble():
    bm = bmesh.new()
    verts = lump(bm, Vector((0, 0, 0)), 1.0, subdivisions=1, scale=(1.0, 0.78, 0.5))
    bm.normal_update()
    roughen(verts, 0.16, 1.4, offset=(3, 1, 2))
    return [new_object("Pebble", bm)]


# --------------------------------------------------------------------------------------------
# Zone props
# --------------------------------------------------------------------------------------------


def build_cluster():
    bm = bmesh.new()
    verts = lump(bm, Vector((0, 0, 0.2)), 2.2, subdivisions=2, scale=(1.3, 1.1, 0.55))
    bm.normal_update()
    roughen(verts, 0.3, 0.9, offset=(5, 2, 1))
    rock = new_object("ClusterRock", bm)
    bm = bmesh.new()
    # (height, radius, tilt, azimuth, distance from centre)
    for height, radius, tilt, azimuth, distance in (
        (7.5, 0.95, 4, 0, 0.0),
        (5.4, 0.75, 24, 40, 0.9),
        (4.6, 0.65, 28, 150, 1.0),
        (5.8, 0.7, 20, 260, 0.9),
        (3.2, 0.5, 38, 95, 1.6),
        (2.8, 0.45, 40, 205, 1.7),
        (3.4, 0.5, 35, 320, 1.6),
    ):
        a = math.radians(azimuth)
        position = Vector((distance * math.cos(a), distance * math.sin(a), 0.1))
        crystal(bm, placed(position, azimuth, tilt), height, radius)
    crystals = new_object("ClusterCrystals", bm)
    return [rock, crystals]


def build_basalt():
    bm = bmesh.new()
    radius = 0.95
    gap = 2 * radius * math.cos(math.radians(30)) * 1.03
    heights = (5.6, 3.8, 2.6, 4.6, 1.8, 3.2, 2.3)
    slopes = ((0.2, 30), (0.3, 120), (0.15, 200), (0.35, 300), (0.25, 60), (0.3, 250), (0.2, 160))
    for index, height in enumerate(heights):
        if index == 0:
            center = Vector((0, 0, 0))
        else:
            a = math.radians(30 + 60 * (index - 1))
            center = Vector((gap * math.cos(a), gap * math.sin(a), 0))
        slope, slope_dir = slopes[index]
        sd = Vector((math.cos(math.radians(slope_dir)), math.sin(math.radians(slope_dir)), 0))
        rings = []
        for r, z in ((radius, -0.8), (radius, height - 0.18), (radius * 0.82, height)):
            ring = []
            for k in range(6):
                a = k / 6 * 2 * math.pi
                offset = Vector((r * math.cos(a), r * math.sin(a), 0))
                tilt = offset.dot(sd) * slope if z > 0 else 0
                ring.append(bm.verts.new(center + offset + Vector((0, 0, z + tilt))))
            rings.append(ring)
        for lower, upper in zip(rings, rings[1:]):
            for k in range(6):
                k2 = (k + 1) % 6
                bm.faces.new((lower[k], lower[k2], upper[k2], upper[k]))
        bm.faces.new(rings[-1])
        bm.faces.new(list(reversed(rings[0])))
    return [new_object("Basalt", bm)]


def build_pillar():
    bm = bmesh.new()
    rings = tube(
        bm,
        [Vector((0, 0, z)) for z in (-0.6, 0.5, 1.2, 1.9, 2.5)],
        [2.5, 2.8, 2.4, 2.2, 1.7],
        sides=9,
    )
    bm.normal_update()
    roughen([v for ring in rings for v in ring], 0.55, 0.55, offset=(7, 3, 1))
    rock = new_object("PillarRock", bm)
    bm = bmesh.new()
    crystal(bm, placed(Vector((0, 0, 1.4)), 30, 5), 10.0, 1.35, shoulder=0.55)
    crystal(bm, placed(Vector((1.4, 0.4, 1.6)), 20, 28), 3.6, 0.55)
    crystal(bm, placed(Vector((-1.2, -0.9, 1.6)), 215, 32), 3.0, 0.5)
    return [rock, new_object("PillarCrystal", bm)]


def build_arch():
    bm = bmesh.new()
    centers, radii = [], []
    steps = 36
    for i in range(steps + 1):
        t = math.pi * (-0.04 + 1.08 * i / steps)
        c, s_ = math.cos(t), math.sin(t)
        # Superellipse: near-vertical legs and a flat lintel, like a weathered sandstone arch.
        x = 8.4 * math.copysign(abs(c) ** 0.55, c)
        z = 15.2 * math.copysign(abs(s_) ** 0.35, s_)
        centers.append(Vector((x, 0, z)))
        foot = abs(c)
        radii.append((2.0 + 1.3 * foot**2, 2.7 + 0.8 * foot))
    rings = tube(bm, centers, radii, sides=8)
    bm.normal_update()
    roughen([v for ring in rings for v in ring], 0.4, 0.4, offset=(2, 8, 4), strata=0.38, strata_frequency=1.0)
    rock = new_object("ArchRock", bm)
    bm = bmesh.new()
    crystal(bm, placed(Vector((-2.5, 0, 16.6)), 0, 8), 4.6, 0.8)
    crystal(bm, placed(Vector((-1.4, 0.5, 16.6)), 20, 32), 2.8, 0.52)
    crystal(bm, placed(Vector((-3.4, -0.4, 16.6)), 200, 36), 2.4, 0.46)
    return [rock, new_object("ArchCrystal", bm)]


VOLCANO_HEIGHT = 27.0


def volcano_radius(h):
    return 6.5 + 13.5 * max(0.0, 1 - h / VOLCANO_HEIGHT) ** 1.5


def volcano_surface(h, a):
    """Outer radius of the cone at height h and angle a (shared by the cone and its lava)."""
    ridge = 0.06 * abs(math.sin(a * 7 + h * 0.08))
    wobble = 0.07 * noise.noise(Vector((math.cos(a) * 2.5, math.sin(a) * 2.5, h * 0.12)))
    return volcano_radius(h) * (1 + wobble + ridge)


def build_volcano():
    segments = 40
    bm = bmesh.new()
    heights = [-1.0, 2, 5, 8, 11, 14, 17, 20, 22.5, 25, VOLCANO_HEIGHT]
    rings = []
    for h in heights:
        ring = []
        for k in range(segments):
            a = k / segments * 2 * math.pi
            r = volcano_surface(h, a)
            ring.append(bm.verts.new((r * math.cos(a), r * math.sin(a), h)))
        rings.append(ring)
    # Rim lip, crater wall and floor.
    for r, h in ((5.9, VOLCANO_HEIGHT + 0.5), (5.0, VOLCANO_HEIGHT - 0.4), (3.6, VOLCANO_HEIGHT - 2.2)):
        rings.append(
            [
                bm.verts.new((r * math.cos(k / segments * 2 * math.pi), r * math.sin(k / segments * 2 * math.pi), h))
                for k in range(segments)
            ]
        )
    for lower, upper in zip(rings, rings[1:]):
        for k in range(segments):
            k2 = (k + 1) % segments
            bm.faces.new((lower[k], lower[k2], upper[k2], upper[k]))
    bm.faces.new(rings[-1])
    bm.faces.new(list(reversed(rings[0])))
    cone = new_object("VolcanoCone", bm)

    bm = bmesh.new()
    pool = [
        bm.verts.new((4.3 * math.cos(k / 24 * 2 * math.pi), 4.3 * math.sin(k / 24 * 2 * math.pi), VOLCANO_HEIGHT - 1.4))
        for k in range(24)
    ]
    bm.faces.new(pool)
    # Rivers follow the real faceted cone: each point is ray-cast onto the mesh, then lifted off it.
    tree = BVHTree.FromPolygons([v.co.copy() for v in cone.data.vertices], [tuple(p.vertices) for p in cone.data.polygons])

    def on_cone(a, h):
        origin = Vector((40 * math.cos(a), 40 * math.sin(a), h))
        hit, normal, _, _ = tree.ray_cast(origin, Vector((-math.cos(a), -math.sin(a), 0)))
        if hit is None:
            r = volcano_surface(h, a)
            return Vector((r * math.cos(a), r * math.sin(a), h))
        return hit + normal * 0.15

    columns = 5  # points across a river, so it bends over the cone's ridges instead of cutting under
    for start in (25, 150, 265):
        a0 = math.radians(start)
        rows = []
        h = VOLCANO_HEIGHT + 0.2
        while h > 1.5:
            a = a0 + 0.14 * math.sin(h * 0.33)
            half = (0.8 + 1.0 * (1 - h / VOLCANO_HEIGHT)) / volcano_surface(h, a)
            rows.append([bm.verts.new(on_cone(a + half * (2 * c / (columns - 1) - 1), h)) for c in range(columns)])
            h -= 0.75
        for upper, lower in zip(rows, rows[1:]):
            for c in range(columns - 1):
                face = bm.faces.new((upper[c], lower[c], lower[c + 1], upper[c + 1]))
                face.normal_update()
                center = face.calc_center_median()
                if face.normal.dot(Vector((center.x, center.y, 0))) < 0:
                    face.normal_flip()
    bm.normal_update()
    for face in bm.faces:
        if len(face.verts) == 24 and face.normal.z < 0:
            face.normal_flip()
    lava = new_object("VolcanoLava", bm, recalc=False)
    return [cone, lava]


def build_island():
    def wobble(r, z, a):
        return r * (1 + 0.06 * noise.noise(Vector((math.cos(a) * 1.5, math.sin(a) * 1.5, 0.3))))

    bm = bmesh.new()
    revolve(
        bm,
        [(0, 0.75), (4.0, 0.7), (6.8, 0.5), (7.9, 0.15), (8.15, -0.55), (7.6, -1.0), (0, -1.0)],
        32,
        wobble,
    )
    grass = new_object("IslandGrass", bm, smooth=True)

    def rocky(r, z, a):
        return wobble(r, 0, a) * (1 + 0.14 * noise.noise(Vector((math.cos(a) * 3, math.sin(a) * 3, z * 0.4))))

    bm = bmesh.new()
    rings = revolve(
        bm,
        [
            (0, -0.9),
            (7.6, -0.9),
            (7.5, -2.5),
            (6.9, -4.5),
            (5.7, -7.0),
            (4.1, -9.5),
            (2.5, -12.0),
            (1.0, -14.5),
            (0, -16.0),
        ],
        24,
        rocky,
    )
    bm.normal_update()
    roughen([v for ring in rings[1:-1] for v in ring], 0.5, 0.5, offset=(4, 4, 9), strata=0.35)
    rock = new_object("IslandRock", bm)
    return [grass, rock]


KINDS = {
    "TreeA": build_tree_a,
    "TreeB": build_tree_b,
    "Bush": build_bush,
    "Pebble": build_pebble,
    "Cluster": build_cluster,
    "Basalt": build_basalt,
    "Pillar": build_pillar,
    "Arch": build_arch,
    "Volcano": build_volcano,
    "Island": build_island,
}


def normalise(pieces):
    """Shift a kind so its reference (first) piece is centred in X/Y and starts at Z = 0."""
    ref = pieces[0].data.vertices
    xs = [v.co.x for v in ref]
    ys = [v.co.y for v in ref]
    zs = [v.co.z for v in ref]
    shift = Vector((-(min(xs) + max(xs)) / 2, -(min(ys) + max(ys)) / 2, -min(zs)))
    for obj in pieces:
        obj.data.transform(Matrix.Translation(shift))


# --------------------------------------------------------------------------------------------
# Preview
# --------------------------------------------------------------------------------------------

PREVIEW_COLORS = {  # sRGB 0-255 like the game's Color3.fromRGB, emission strength
    "TreeATrunk": ((116, 78, 50), 0),
    "TreeBTrunk": ((116, 78, 50), 0),
    "TreeACanopy": ((76, 175, 80), 0),
    "TreeBCanopy": ((96, 190, 86), 0),
    "Bush": ((70, 160, 72), 0),
    "Pebble": ((150, 150, 160), 0),
    "ClusterRock": ((222, 170, 110), 0),
    "ClusterCrystals": ((179, 102, 255), 0.6),
    "Basalt": ((58, 44, 54), 0),
    "PillarRock": ((120, 110, 140), 0),
    "PillarCrystal": ((190, 172, 255), 0.6),
    "ArchRock": ((222, 170, 110), 0),
    "ArchCrystal": ((179, 102, 255), 0.6),
    "VolcanoCone": ((96, 58, 54), 0),
    "VolcanoLava": ((255, 96, 24), 4),
    "IslandGrass": ((86, 178, 78), 0),
    "IslandRock": ((120, 100, 90), 0),
}


def linear(rgb):
    return tuple((c / 255) ** 2.2 for c in rgb)


def material(name, color, emission):
    mat = bpy.data.materials.new(name)
    mat.use_nodes = True
    bsdf = mat.node_tree.nodes.get("Principled BSDF")
    color = linear(color)
    bsdf.inputs["Base Color"].default_value = (*color, 1)
    bsdf.inputs["Roughness"].default_value = 0.6
    if emission:
        bsdf.inputs["Emission Color"].default_value = (*color, 1)
        bsdf.inputs["Emission Strength"].default_value = emission
    return mat


def render(path, groups, placements, ortho_scale, size, camera):
    """Render copies of the given kinds at placements; hides everything else."""
    scene = bpy.context.scene
    for obj in list(scene.collection.objects):
        if obj.type == "MESH":
            obj.hide_render = True
        else:
            bpy.data.objects.remove(obj)
    copies = []
    for kind, offset in placements:
        for src in groups[kind]:
            copy = src.copy()
            copy.data = src.data.copy()
            copy.location = Vector(offset)
            copy.hide_render = False
            color, emission = PREVIEW_COLORS[src.name]
            copy.data.materials.clear()
            copy.data.materials.append(material(src.name + "Mat", color, emission))
            scene.collection.objects.link(copy)
            copies.append(copy)
    ground = bpy.data.meshes.new("Ground")
    gbm = bmesh.new()
    bmesh.ops.create_grid(gbm, x_segments=1, y_segments=1, size=400)
    gbm.to_mesh(ground)
    gbm.free()
    ground_obj = bpy.data.objects.new("Ground", ground)
    ground_obj.data.materials.append(material("GroundMat", (110, 170, 90), 0))
    scene.collection.objects.link(ground_obj)
    copies.append(ground_obj)

    cam_data = bpy.data.cameras.new("Camera")
    cam_data.type = "ORTHO"
    cam_data.ortho_scale = ortho_scale
    cam = bpy.data.objects.new("Camera", cam_data)
    scene.collection.objects.link(cam)
    cam.location, target = Vector(camera[0]), Vector(camera[1])
    cam.rotation_euler = (target - cam.location).to_track_quat("-Z", "Y").to_euler()
    scene.camera = cam
    sun_data = bpy.data.lights.new("Sun", "SUN")
    sun_data.energy = 3.2
    sun = bpy.data.objects.new("Sun", sun_data)
    sun.rotation_euler = (math.radians(50), math.radians(10), math.radians(-35))
    scene.collection.objects.link(sun)
    world = bpy.data.worlds.new("World")
    world.use_nodes = True
    world.node_tree.nodes["Background"].inputs["Color"].default_value = (0.35, 0.55, 1.0, 1)
    world.node_tree.nodes["Background"].inputs["Strength"].default_value = 0.45
    scene.world = world
    scene.view_settings.view_transform = "Standard"
    scene.render.engine = "BLENDER_EEVEE"
    scene.render.resolution_x, scene.render.resolution_y = size
    scene.render.filepath = path
    bpy.ops.render.render(write_still=True)
    for obj in copies:
        bpy.data.objects.remove(obj)


def main():
    argv = sys.argv[sys.argv.index("--") + 1 :] if "--" in sys.argv else []
    parser = argparse.ArgumentParser()
    parser.add_argument("--out", default="assets/models")
    parser.add_argument("--render", default="")
    parser.add_argument("--luau", default="", help="write the MeshService data module here")
    args = parser.parse_args(argv)
    bpy.ops.wm.read_factory_settings(use_empty=True)

    groups = {}
    for kind, build in KINDS.items():
        pieces = build()
        normalise(pieces)
        groups[kind] = pieces

    os.makedirs(args.out, exist_ok=True)
    bpy.ops.object.select_all(action="DESELECT")
    for pieces in groups.values():
        for obj in pieces:
            obj.select_set(True)
    bpy.ops.export_scene.fbx(
        filepath=os.path.join(args.out, "decor.fbx"),
        use_selection=True,
        apply_scale_options="FBX_SCALE_ALL",
        axis_forward="-Z",
        axis_up="Y",
        mesh_smooth_type="FACE",
    )
    total = 0
    for kind, pieces in groups.items():
        for obj in pieces:
            tris = sum(len(p.vertices) - 2 for p in obj.data.polygons)
            total += tris
            dims = obj.dimensions
            print(f"  {obj.name}: {tris} triangles, {dims.x:.1f} x {dims.y:.1f} x {dims.z:.1f} studs")
    print("exported decor.fbx, total", total)
    if args.luau:
        luau_mesh.export([obj for pieces in groups.values() for obj in pieces], args.luau, "Decor", "tools/models/decor.py")

    if args.render:
        os.makedirs(args.render, exist_ok=True)
        render(
            os.path.abspath(os.path.join(args.render, "decor-props.png")),
            groups,
            [
                ("TreeA", (-17, 0, 0)),
                ("TreeB", (-7, 4, 0)),
                ("Bush", (-1, -6, 0)),
                ("Pebble", (2.5, -7, 0)),
                ("Cluster", (5, -1, 0)),
                ("Basalt", (12, 2, 0)),
                ("Pillar", (19, -1, 0)),
            ],
            44,
            (1600, 700),
            ((-10, -60, 26), (1, 0, 6)),
        )
        render(
            os.path.abspath(os.path.join(args.render, "decor-landmarks.png")),
            groups,
            [("Arch", (-30, 0, 0)), ("Volcano", (2, 6, 0)), ("Island", (34, 0, 16))],
            96,
            (1600, 700),
            ((-20, -120, 50), (2, 0, 12)),
        )
        print("rendered", args.render)


main()
