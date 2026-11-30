"""Minimal, dependency-free glTF 2.0 / GLB writer for Nairobi Racing assets.

Blender is not available in the build environment, so this module is the offline
authoring backend for the Gate 2.5 vehicle models: the same contract a Blender
export would satisfy (metres, Y-up, -Z forward, origin at ground centre between
the axles, named wheel attachment nodes, per-material primitives, LOD meshes).

Everything here is plain Python: three.js-style maths on tuples, a triangle
soup grouped by material, and a single-buffer GLB container.  No external
packages, deterministic output (no timestamps), so regenerated files diff
cleanly and CI can assert the committed assets are current.
"""

from __future__ import annotations

import json
import math
import struct
from typing import Dict, Iterable, List, Sequence, Tuple

Vec3 = Tuple[float, float, float]


# --- vector helpers ---------------------------------------------------------


def add(a: Vec3, b: Vec3) -> Vec3:
    return (a[0] + b[0], a[1] + b[1], a[2] + b[2])


def sub(a: Vec3, b: Vec3) -> Vec3:
    return (a[0] - b[0], a[1] - b[1], a[2] - b[2])


def scale(a: Vec3, s: float) -> Vec3:
    return (a[0] * s, a[1] * s, a[2] * s)


def cross(a: Vec3, b: Vec3) -> Vec3:
    return (
        a[1] * b[2] - a[2] * b[1],
        a[2] * b[0] - a[0] * b[2],
        a[0] * b[1] - a[1] * b[0],
    )


def norm(a: Vec3) -> Vec3:
    length = math.sqrt(a[0] * a[0] + a[1] * a[1] + a[2] * a[2])
    if length < 1e-9:
        return (0.0, 0.0, 1.0)
    return (a[0] / length, a[1] / length, a[2] / length)


def quat_from_euler(x: float, y: float, z: float) -> Tuple[float, float, float, float]:
    """Intrinsic XYZ Euler (radians) to a glTF quaternion (x, y, z, w)."""
    cx, sx = math.cos(x * 0.5), math.sin(x * 0.5)
    cy, sy = math.cos(y * 0.5), math.sin(y * 0.5)
    cz, sz = math.cos(z * 0.5), math.sin(z * 0.5)
    return (
        sx * cy * cz - cx * sy * sz,
        cx * sy * cz + sx * cy * sz,
        cx * cy * sz - sx * sy * cz,
        cx * cy * cz + sx * sy * sz,
    )


# --- material definitions ---------------------------------------------------


class Material:
    def __init__(
        self,
        name: str,
        base: Sequence[float],
        metallic: float = 0.0,
        roughness: float = 0.8,
        emissive: Sequence[float] | None = None,
        alpha: float = 1.0,
        double_sided: bool = False,
        unshaded: bool = False,
    ) -> None:
        self.name = name
        self.base = [float(c) for c in base]
        self.metallic = metallic
        self.roughness = roughness
        self.emissive = [float(c) for c in emissive] if emissive else [0.0, 0.0, 0.0]
        self.alpha = alpha
        self.double_sided = double_sided
        # glTF has no "unshaded"; keep the flag so Godot-side material
        # overrides can reproduce it (emissive lights, glowing livery).
        self.unshaded = unshaded

    def to_json(self) -> Dict:
        pbr: Dict = {
            "baseColorFactor": [self.base[0], self.base[1], self.base[2], self.alpha],
            "metallicFactor": self.metallic,
            "roughnessFactor": self.roughness,
        }
        out: Dict = {"name": self.name, "pbrMetallicRoughness": pbr}
        if any(self.emissive):
            # Emissive strength is clamped to 1.0: the runtime raises it for
            # brake lights, so a KHR extension would be dead weight.
            out["emissiveFactor"] = [min(1.0, c) for c in self.emissive]
        if self.alpha < 1.0:
            out["alphaMode"] = "BLEND"
        if self.double_sided:
            out["doubleSided"] = True
        return out


# --- mesh construction ------------------------------------------------------


class Part:
    """Triangle soup for one material, with optional smoothing."""

    def __init__(self) -> None:
        self.flat: List[Tuple[Vec3, Vec3, Vec3, Vec3]] = []  # positions + normal
        self.smooth_tris: List[Tuple[Vec3, Vec3, Vec3]] = []


class MeshBuilder:
    def __init__(self) -> None:
        self.parts: Dict[str, Part] = {}

    def _part(self, material: str) -> Part:
        part = self.parts.get(material)
        if part is None:
            part = Part()
            self.parts[material] = part
        return part

    # -- primitives ---------------------------------------------------------

    def face(self, material: str, a: Vec3, b: Vec3, c: Vec3, smooth: bool = False) -> None:
        part = self._part(material)
        if smooth:
            part.smooth_tris.append((a, b, c))
            return
        n = norm(cross(sub(b, a), sub(c, a)))
        part.flat.append((a, b, c, n))

    def quad(self, material: str, a: Vec3, b: Vec3, c: Vec3, d: Vec3, smooth: bool = False) -> None:
        # CCW order when viewed from the front of the surface.
        self.face(material, a, b, c, smooth)
        self.face(material, a, c, d, smooth)

    def box(self, material: str, centre: Vec3, size: Vec3, rotation: Tuple[float, float, float] = (0.0, 0.0, 0.0)) -> None:
        sx, sy, sz = size[0] * 0.5, size[1] * 0.5, size[2] * 0.5
        corners = [
            (-sx, -sy, -sz), (sx, -sy, -sz), (sx, sy, -sz), (-sx, sy, -sz),
            (-sx, -sy, sz), (sx, -sy, sz), (sx, sy, sz), (-sx, sy, sz),
        ]
        rot = rotation
        pts = [add(centre, rotate_local(p, rot)) for p in corners]
        # Winding chosen so every face normal points away from the centre.
        self.quad(material, pts[0], pts[3], pts[2], pts[1])  # -Z
        self.quad(material, pts[4], pts[5], pts[6], pts[7])  # +Z
        self.quad(material, pts[1], pts[2], pts[6], pts[5])  # +X
        self.quad(material, pts[0], pts[4], pts[7], pts[3])  # -X
        self.quad(material, pts[7], pts[6], pts[2], pts[3])  # +Y
        self.quad(material, pts[0], pts[1], pts[5], pts[4])  # -Y

    def cylinder(
        self,
        material: str,
        centre: Vec3,
        radius: float,
        length: float,
        axis: str = "x",
        segments: int = 20,
        caps: bool = True,
        smooth: bool = True,
        taper: float = 1.0,
    ) -> None:
        half = length * 0.5
        rings: List[List[Vec3]] = [[], []]
        for sign_index, sign in enumerate((-1.0, 1.0)):
            r = radius if sign < 0.0 else radius * taper
            for i in range(segments):
                angle = math.tau * i / segments
                u, v = math.cos(angle) * r, math.sin(angle) * r
                if axis == "x":
                    offset = (sign * half, u, v)
                elif axis == "y":
                    offset = (u, sign * half, v)
                else:
                    offset = (u, v, sign * half)
                rings[sign_index].append(add(centre, offset))
        for i in range(segments):
            j = (i + 1) % segments
            self.quad(material, rings[0][i], rings[0][j], rings[1][j], rings[1][i], smooth)
        if caps:
            for ring_index, ring in enumerate(rings):
                centre_pt = (0.0, 0.0, 0.0)
                for p in ring:
                    centre_pt = add(centre_pt, p)
                centre_pt = scale(centre_pt, 1.0 / len(ring))
                for i in range(segments):
                    j = (i + 1) % segments
                    if ring_index == 0:
                        self.face(material, centre_pt, ring[j], ring[i])
                    else:
                        self.face(material, centre_pt, ring[i], ring[j])

    def revolve(
        self,
        material: str,
        centre: Vec3,
        profile: Sequence[Tuple[float, float]],
        segments: int = 24,
        axis: str = "x",
        smooth: bool = True,
        close: bool = False,
        angle_start: float = 0.0,
        angle_end: float = math.tau,
        angle_segments: int | None = None,
    ) -> None:
        """Revolve a closed profile around an axis.

        ``profile`` entries are ``(radius, offset_along_axis)`` and must be
        ordered counter-clockwise in the (along, radius) plane so normals point
        outwards.  ``angle_start``/``angle_end`` allow partial sweeps, which is
        how the wheel-arch flares are built.
        """
        if angle_segments is None:
            angle_segments = segments if abs(angle_end - angle_start) >= math.tau - 1e-6 else max(3, segments)
        full = abs(angle_end - angle_start) >= math.tau - 1e-6

        def ring(radius: float, along: float) -> List[Vec3]:
            points: List[Vec3] = []
            count = angle_segments if not full else angle_segments
            step = (angle_end - angle_start) / count
            for i in range(count + (0 if full else 1)):
                angle = angle_start + step * i
                u, v = math.cos(angle) * radius, math.sin(angle) * radius
                if axis == "x":
                    offset = (along, u, v)
                elif axis == "y":
                    offset = (u, along, v)
                else:
                    offset = (u, v, along)
                points.append(add(centre, offset))
            return points

        rings = [ring(radius, along) for radius, along in profile]
        pairs = list(zip(rings, rings[1:]))
        if close:
            pairs.append((rings[-1], rings[0]))
        for ring_a, ring_b in pairs:
            for i in range(len(ring_a) - 1):
                j = i + 1
                self.quad(material, ring_a[i], ring_b[i], ring_b[j], ring_a[j], smooth)

    def loft(
        self,
        material: str,
        sections: Sequence[Tuple[float, Sequence[Tuple[float, float]]]],
        smooth: bool = True,
        cap_front: bool = True,
        cap_back: bool = True,
    ) -> None:
        """Loft closed 2D profiles along Z. Section = (z, [(x, y), ...])."""
        rings: List[List[Vec3]] = []
        for z, profile in sections:
            rings.append([(x, y, z) for x, y in profile])
        for ring_a, ring_b in zip(rings, rings[1:]):
            count = len(ring_a)
            for i in range(count):
                j = (i + 1) % count
                self.quad(material, ring_a[i], ring_b[i], ring_b[j], ring_a[j], smooth)
        for cap_index, want in ((0, cap_front), (-1, cap_back)):
            if not want:
                continue
            ring_pts = rings[cap_index]
            centre_pt = (0.0, 0.0, 0.0)
            for p in ring_pts:
                centre_pt = add(centre_pt, p)
            centre_pt = scale(centre_pt, 1.0 / len(ring_pts))
            for i in range(len(ring_pts)):
                j = (i + 1) % len(ring_pts)
                if cap_index == 0:
                    self.face(material, centre_pt, ring_pts[i], ring_pts[j])
                else:
                    self.face(material, centre_pt, ring_pts[j], ring_pts[i])

    # -- output -------------------------------------------------------------

    def primitives(self) -> Dict[str, Tuple[List[float], List[float], List[int]]]:
        out: Dict[str, Tuple[List[float], List[float], List[int]]] = {}
        for material, part in self.parts.items():
            positions: List[float] = []
            normals: List[float] = []
            indices: List[int] = []
            for a, b, c, n in part.flat:
                base = len(positions) // 3
                for p in (a, b, c):
                    positions.extend(p)
                    normals.extend(n)
                indices.extend((base, base + 1, base + 2))
            if part.smooth_tris:
                smooth_base = len(positions) // 3
                accum: Dict[Tuple[int, int, int], Vec3] = {}
                lookup: Dict[Tuple[int, int, int], int] = {}
                verts: List[Vec3] = []

                def vertex_index(p: Vec3) -> int:
                    key = (round(p[0], 5), round(p[1], 5), round(p[2], 5))
                    index = lookup.get(key)
                    if index is None:
                        index = len(verts)
                        lookup[key] = index
                        verts.append(p)
                        accum[key] = (0.0, 0.0, 0.0)
                    return index

                for a, b, c in part.smooth_tris:
                    ia, ib, ic = vertex_index(a), vertex_index(b), vertex_index(c)
                    face_n = norm(cross(sub(b, a), sub(c, a)))
                    for p, idx in ((a, ia), (b, ib), (c, ic)):
                        key = (round(p[0], 5), round(p[1], 5), round(p[2], 5))
                        accum[key] = add(accum[key], face_n)
                    indices.extend((smooth_base + ia, smooth_base + ib, smooth_base + ic))
                for index, p in enumerate(verts):
                    key = (round(p[0], 5), round(p[1], 5), round(p[2], 5))
                    n = norm(accum[key])
                    positions.extend(p)
                    normals.extend(n)
            if indices:
                out[material] = (positions, normals, indices)
        return out

    def triangle_count(self) -> int:
        total = 0
        for part in self.parts.values():
            total += len(part.flat) + len(part.smooth_tris)
        return total


def rotate_local(p: Vec3, rotation: Tuple[float, float, float]) -> Vec3:
    x, y, z = p
    rx, ry, rz = rotation
    if rx:
        cy, sy = math.cos(rx), math.sin(rx)
        y, z = y * cy - z * sy, y * sy + z * cy
    if ry:
        cx, sx = math.cos(ry), math.sin(ry)
        x, z = x * cx + z * sx, -x * sx + z * cx
    if rz:
        cx, sx = math.cos(rz), math.sin(rz)
        x, y = x * cx - y * sx, x * sx + y * cx
    return (x, y, z)


# --- GLB container ----------------------------------------------------------


class GlbScene:
    def __init__(self) -> None:
        self.materials: List[Material] = []
        self.meshes: List[Tuple[str, Dict[str, Tuple[List[float], List[float], List[int]]]]] = []
        self.nodes: List[Dict] = []
        self.roots: List[int] = []

    def material_index(self, material: Material) -> int:
        for index, existing in enumerate(self.materials):
            if existing.name == material.name:
                return index
        self.materials.append(material)
        return len(self.materials) - 1

    def add_mesh(self, mesh_name: str, builder: MeshBuilder) -> int:
        """Register a mesh once so several nodes can instance it."""
        self.meshes.append((mesh_name, builder.primitives()))
        return len(self.meshes) - 1

    def add_node(
        self,
        name: str,
        mesh_name: str | None = None,
        builder: MeshBuilder | None = None,
        translation: Vec3 = (0.0, 0.0, 0.0),
        rotation: Tuple[float, float, float] = (0.0, 0.0, 0.0),
        children: Sequence[int] = (),
        extras: Dict | None = None,
        mesh: int | None = None,
    ) -> int:
        node: Dict = {"name": name}
        if any(translation):
            node["translation"] = [float(v) for v in translation]
        if any(rotation):
            node["rotation"] = list(quat_from_euler(*rotation))
        if mesh is not None:
            node["mesh"] = mesh
        elif mesh_name is not None and builder is not None:
            node["mesh"] = self.add_mesh(mesh_name, builder)
        if children:
            node["children"] = list(children)
        if extras:
            node["extras"] = extras
        self.nodes.append(node)
        return len(self.nodes) - 1

    def write(self, path: str) -> None:
        buffer = bytearray()
        views: List[Dict] = []
        accessors: List[Dict] = []

        def push(data: bytes, target: int) -> int:
            while len(buffer) % 4:
                buffer.append(0)
            offset = len(buffer)
            buffer.extend(data)
            views.append({"buffer": 0, "byteOffset": offset, "byteLength": len(data), "target": target})
            return len(views) - 1

        def accessor(view: int, count: int, kind: str, component: str, minimum=None, maximum=None) -> int:
            entry: Dict = {
                "bufferView": view,
                "componentType": 5126 if component == "float" else 5125,
                "count": count,
                "type": kind,
            }
            if minimum is not None:
                entry["min"] = minimum
                entry["max"] = maximum
            accessors.append(entry)
            return len(accessors) - 1

        gltf_meshes: List[Dict] = []
        for mesh_name, primitives in self.meshes:
            prims: List[Dict] = []
            for material_name, (positions, normals, indices) in primitives.items():
                pos_bytes = struct.pack(f"<{len(positions)}f", *positions)
                nrm_bytes = struct.pack(f"<{len(normals)}f", *normals)
                idx_bytes = struct.pack(f"<{len(indices)}I", *indices)
                pos_view = push(pos_bytes, 34962)
                nrm_view = push(nrm_bytes, 34962)
                idx_view = push(idx_bytes, 34963)
                vert_count = len(positions) // 3
                mins = [min(positions[i::3]) for i in range(3)]
                maxs = [max(positions[i::3]) for i in range(3)]
                pos_acc = accessor(pos_view, vert_count, "VEC3", "float", mins, maxs)
                nrm_acc = accessor(nrm_view, vert_count, "VEC3", "float")
                idx_acc = accessor(idx_view, len(indices), "SCALAR", "uint")
                material = next(m for m in self.materials if m.name == material_name)
                prims.append({
                    "attributes": {"POSITION": pos_acc, "NORMAL": nrm_acc},
                    "indices": idx_acc,
                    "material": self.material_index(material),
                    "mode": 4,
                })
            gltf_meshes.append({"name": mesh_name, "primitives": prims})

        document: Dict = {
            "asset": {
                "version": "2.0",
                "generator": "Nairobi Racing AssetForge (glTF 2.0 writer)",
                "copyright": "Original geometry authored for Broka Developers. All rights reserved.",
            },
            "scene": 0,
            "scenes": [{"name": "Vehicle", "nodes": self.roots}],
            "nodes": self.nodes,
            "meshes": gltf_meshes,
            "materials": [m.to_json() for m in self.materials],
            "accessors": accessors,
            "bufferViews": views,
            "buffers": [{"byteLength": len(buffer)}],
        }

        json_bytes = json.dumps(document, separators=(",", ":"), sort_keys=True).encode("utf-8")
        while len(json_bytes) % 4:
            json_bytes += b" "
        while len(buffer) % 4:
            buffer.append(0)

        total = 12 + 8 + len(json_bytes) + 8 + len(buffer)
        with open(path, "wb") as handle:
            handle.write(struct.pack("<III", 0x46546C67, 2, total))
            handle.write(struct.pack("<II", len(json_bytes), 0x4E4F534A))
            handle.write(json_bytes)
            handle.write(struct.pack("<II", len(buffer), 0x004E4942))
            handle.write(bytes(buffer))
