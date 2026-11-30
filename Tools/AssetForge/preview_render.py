#!/usr/bin/env python3
"""Software geometry previewer for the AssetForge GLB assets.

    python3 Tools/AssetForge/preview_render.py <asset.glb> <out.png> [--views 3]

This is a development aid, not a renderer for approval.  It z-buffers the glTF
triangles on the CPU so the authored silhouettes, material split and proportions
can be checked on a machine with no GPU.  Final visual approval still has to come
from a real Godot render or an Android build.

Requires numpy (the audio toolchain's virtualenv has it: /tmp/avenv/bin/python).
"""

from __future__ import annotations

import json
import math
import os
import struct
import sys
import zlib

import numpy as np

COMPONENT = {5120: ("b", 1), 5121: ("B", 1), 5122: ("h", 2), 5123: ("H", 2), 5125: ("I", 4), 5126: ("f", 4)}
NCOMP = {"SCALAR": 1, "VEC2": 2, "VEC3": 3, "VEC4": 4, "MAT4": 16}


def load_glb(path: str):
    data = open(path, "rb").read()
    magic, version, _ = struct.unpack("<III", data[:12])
    if magic != 0x46546C67 or version != 2:
        raise ValueError(f"{path} is not a glTF 2.0 binary")
    offset = 12
    js = None
    binary = b""
    while offset < len(data):
        length, kind = struct.unpack("<II", data[offset : offset + 8])
        chunk = data[offset + 8 : offset + 8 + length]
        if kind == 0x4E4F534A:
            js = json.loads(chunk.decode("utf-8"))
        elif kind == 0x004E4942:
            binary = chunk
        offset += 8 + length + ((4 - length % 4) % 4 if length % 4 else 0)
    return js, binary


def read_accessor(gltf, binary, index: int) -> np.ndarray:
    accessor = gltf["accessors"][index]
    view = gltf["bufferViews"][accessor["bufferView"]]
    count = accessor["count"]
    ncomp = NCOMP[accessor["type"]]
    fmt, size = COMPONENT[accessor["componentType"]]
    stride = view.get("byteStride") or ncomp * size
    start = view.get("byteOffset", 0) + accessor.get("byteOffset", 0)
    out = np.empty((count, ncomp), dtype=np.float64)
    for i in range(count):
        base = start + i * stride
        out[i] = struct.unpack_from("<" + fmt * ncomp, binary, base)
    if accessor.get("normalized") and fmt in "BH":
        out /= 255.0 if fmt == "B" else 65535.0
    return out


def quat_matrix(q) -> np.ndarray:
    x, y, z, w = q
    return np.array([
        [1 - 2 * (y * y + z * z), 2 * (x * y - z * w), 2 * (x * z + y * w)],
        [2 * (x * y + z * w), 1 - 2 * (x * x + z * z), 2 * (y * z - x * w)],
        [2 * (x * z - y * w), 2 * (y * z + x * w), 1 - 2 * (x * x + y * y)],
    ])


def node_matrix(node) -> np.ndarray:
    matrix = np.eye(4)
    if "matrix" in node:
        return np.array(node["matrix"], dtype=np.float64).reshape(4, 4).T
    rotation = quat_matrix(node["rotation"]) if "rotation" in node else np.eye(3)
    scale = np.diag(node.get("scale", [1.0, 1.0, 1.0]))
    matrix[:3, :3] = rotation @ scale
    matrix[:3, 3] = node.get("translation", [0.0, 0.0, 0.0])
    return matrix


def gather(gltf, binary):
    """Flatten the scene into (triangles, colour, emissive) with node transforms."""
    materials = gltf.get("materials", [])
    colour_of = []
    emissive_of = []
    gloss_of = []
    for material in materials:
        pbr = material.get("pbrMetallicRoughness", {})
        base = pbr.get("baseColorFactor", [0.8, 0.8, 0.8, 1.0])
        colour_of.append(np.array(base[:3], dtype=np.float64))
        emissive_of.append(np.array(material.get("emissiveFactor", [0.0, 0.0, 0.0]), dtype=np.float64))
        roughness = pbr.get("roughnessFactor", 0.5)
        gloss_of.append((1.0 - min(max(roughness, 0.0), 1.0)) ** 2)

    tris = []
    face_colour = []
    face_emissive = []
    face_gloss = []

    def walk(index: int, parent: np.ndarray):
        node = gltf["nodes"][index]
        local = parent @ node_matrix(node)
        if "mesh" in node:
            for primitive in gltf["meshes"][node["mesh"]]["primitives"]:
                position = read_accessor(gltf, binary, primitive["attributes"]["POSITION"])
                indices = read_accessor(gltf, binary, primitive["indices"]).astype(np.int64).ravel()
                world = (local @ np.hstack([position, np.ones((len(position), 1))]).T).T[:, :3]
                material = primitive.get("material", 0)
                for k in range(0, len(indices), 3):
                    tri = world[indices[k : k + 3]]
                    tris.append(tri)
                    face_colour.append(colour_of[material])
                    face_emissive.append(emissive_of[material])
                    face_gloss.append(gloss_of[material])
        for child in node.get("children", []):
            walk(child, local)

    for root in gltf.get("scenes", [{}])[0].get("nodes", []):
        walk(root, np.eye(4))
    return np.array(tris), np.array(face_colour), np.array(face_emissive), np.array(face_gloss)


def look_at(eye, target, up=(0.0, 1.0, 0.0)) -> np.ndarray:
    eye = np.array(eye, dtype=np.float64)
    target = np.array(target, dtype=np.float64)
    forward = target - eye
    forward /= np.linalg.norm(forward)
    right = np.cross(forward, np.array(up))
    right /= np.linalg.norm(right)
    true_up = np.cross(right, forward)
    matrix = np.eye(4)
    matrix[0, :3] = right
    matrix[1, :3] = true_up
    matrix[2, :3] = -forward
    matrix[:3, 3] = -matrix[:3, :3] @ eye
    return matrix


def render(tris, colours, emissive, gloss, width=900, height=560, eye=(4.6, 2.4, -5.6), target=(0.0, 0.85, 0.0), fov=34.0):
    image = np.zeros((height, width, 3), dtype=np.float64)
    # Studio backdrop: vertical gradient plus a soft horizon.
    rows = np.linspace(0.0, 1.0, height)[:, None, None]
    top = np.array([0.055, 0.075, 0.105])
    bottom = np.array([0.16, 0.18, 0.22])
    image[:] = top + (bottom - top) * rows
    horizon = 0.62
    glow = np.exp(-((rows - horizon) ** 2) / 0.02) * 0.10
    image += glow

    view = look_at(eye, target)
    aspect = width / height
    near, far = 0.05, 200.0
    f = 1.0 / math.tan(math.radians(fov) * 0.5)

    flat = tris.reshape(-1, 3)
    hom = np.hstack([flat, np.ones((len(flat), 1))])
    cam = (view @ hom.T).T[:, :3].reshape(-1, 3, 3)
    depth = -cam[:, :, 2]
    with np.errstate(divide="ignore", invalid="ignore"):
        ndc_x = (cam[:, :, 0] * f / aspect) / depth
        ndc_y = (cam[:, :, 1] * f) / depth
    screen_x = (ndc_x * 0.5 + 0.5) * width
    screen_y = (0.5 - ndc_y * 0.5) * height
    one_over_w = 1.0 / np.maximum(depth, 1e-6)

    normals = np.cross(tris[:, 1] - tris[:, 0], tris[:, 2] - tris[:, 0])
    length = np.linalg.norm(normals, axis=1, keepdims=True)
    normals = normals / np.maximum(length, 1e-9)
    centroid = tris.mean(axis=1)
    if np.dot(normals.mean(axis=0), np.array(eye) - np.array(target)) < 0:
        normals = -normals

    key = np.array([-0.45, 0.82, -0.36])
    key /= np.linalg.norm(key)
    fill = np.array([0.62, 0.35, 0.30])
    fill /= np.linalg.norm(fill)
    rim = np.array([0.30, 0.55, 0.78])
    rim /= np.linalg.norm(rim)
    view_dir = np.array(eye) - centroid
    view_dir /= np.maximum(np.linalg.norm(view_dir, axis=1, keepdims=True), 1e-9)

    lambert_key = np.clip(normals @ key, 0.0, 1.0)
    lambert_fill = np.clip(normals @ fill, 0.0, 1.0)
    lambert_rim = np.clip(normals @ rim, 0.0, 1.0)
    half_vector = key + view_dir
    half_vector /= np.maximum(np.linalg.norm(half_vector, axis=1, keepdims=True), 1e-9)
    specular = np.clip((normals * half_vector).sum(axis=1), 0.0, 1.0) ** 48

    light = 0.18 + 0.82 * lambert_key + 0.36 * lambert_fill + 0.20 * lambert_rim
    highlight = specular * gloss * 0.32
    shaded = colours * light[:, None] + highlight[:, None] + emissive * 1.15
    shaded = np.clip(shaded, 0.0, 1.0)

    # Painter-friendly floor: dark plane with a soft contact shadow.
    yy, xx = np.mgrid[0:height, 0:width]
    horizon_row = int(height * horizon)
    if horizon_row < height - 1:
        floor = 0.5 + 0.5 * (yy[horizon_row:] - horizon_row) / max(height - horizon_row, 1)
        image[horizon_row:] *= (0.55 + 0.45 * floor[:, :, None]) * 0.55 + 0.16

    zbuffer = np.full((height, width), np.inf)
    order = np.argsort(-depth.mean(axis=1))
    for i in order:
        if np.any(depth[i] <= near):
            continue
        xs = screen_x[i]
        ys = screen_y[i]
        if xs.max() < 0 or xs.min() > width - 1 or ys.max() < 0 or ys.min() > height - 1:
            continue
        x0, x1 = int(max(0, math.floor(xs.min()))), int(min(width - 1, math.ceil(xs.max())))
        y0, y1 = int(max(0, math.floor(ys.min()))), int(min(height - 1, math.ceil(ys.max())))
        if x1 < x0 or y1 < y0:
            continue
        area = (xs[1] - xs[0]) * (ys[2] - ys[0]) - (xs[2] - xs[0]) * (ys[1] - ys[0])
        if abs(area) < 1e-9:
            continue
        px, py = np.meshgrid(np.arange(x0, x1 + 1) + 0.5, np.arange(y0, y1 + 1) + 0.5)
        w0 = ((xs[1] - px) * (ys[2] - py) - (xs[2] - px) * (ys[1] - py)) / area
        w1 = ((xs[2] - px) * (ys[0] - py) - (xs[0] - px) * (ys[2] - py)) / area
        w2 = 1.0 - w0 - w1
        inside = (w0 >= -1e-6) & (w1 >= -1e-6) & (w2 >= -1e-6)
        if not inside.any():
            continue
        inv = warning_suppressed(w0, w1, w2, one_over_w[i])
        pixel_depth = 1.0 / np.maximum(inv, 1e-9)
        patch = zbuffer[y0 : y1 + 1, x0 : x1 + 1]
        mask = inside & (pixel_depth < patch)
        if not mask.any():
            continue
        patch[mask] = pixel_depth[mask]
        target_pixels = image[y0 : y1 + 1, x0 : x1 + 1]
        target_pixels[mask] = shaded[i] * 1.0

    # Tone map + dither.
    image = np.clip(image, 0.0, 1.0)
    image = image ** (1.0 / 1.9)
    rng = np.random.default_rng(7)
    image += (rng.random(image.shape) - 0.5) / 255.0
    return (np.clip(image, 0.0, 1.0) * 255.0).astype(np.uint8)


def warning_suppressed(w0, w1, w2, one_over_w):
    with np.errstate(divide="ignore", invalid="ignore"):
        return w0 * one_over_w[0] + w1 * one_over_w[1] + w2 * one_over_w[2]


def write_png(path: str, image: np.ndarray) -> None:
    height, width, _ = image.shape
    raw = b"".join(b"\x00" + image[y].tobytes() for y in range(height))

    def chunk(kind: bytes, payload: bytes) -> bytes:
        return (
            struct.pack(">I", len(payload))
            + kind
            + payload
            + struct.pack(">I", zlib.crc32(kind + payload) & 0xFFFFFFFF)
        )

    png = b"\x89PNG\r\n\x1a\n"
    png += chunk(b"IHDR", struct.pack(">IIBBBBB", width, height, 8, 2, 0, 0, 0))
    png += chunk(b"IDAT", zlib.compress(raw, 9))
    png += chunk(b"IEND", b"")
    with open(path, "wb") as handle:
        handle.write(png)


VIEWS = {
    "front34": ((4.4, 2.15, -5.4), (0.0, 0.82, 0.0)),
    "side": ((7.6, 1.55, 0.0), (0.0, 0.85, 0.0)),
    "rear34": ((-4.2, 2.2, 5.2), (0.0, 0.82, 0.0)),
    "top34": ((3.2, 4.6, -4.4), (0.0, 0.6, 0.0)),
}


def main() -> int:
    if len(sys.argv) < 3:
        print(__doc__)
        return 2
    source, destination = sys.argv[1], sys.argv[2]
    gltf, binary = load_glb(source)
    tris, colours, emissive, gloss = gather(gltf, binary)
    if not len(tris):
        print("no geometry", file=sys.stderr)
        return 1
    width, height = 760, 470
    tiles = []
    for name in ("front34", "side", "rear34"):
        eye, target = VIEWS[name]
        tiles.append(render(tris, colours, emissive, gloss, width, height, eye, target))
    gutter = 6
    total_width = width * len(tiles) + gutter * (len(tiles) - 1)
    sheet = np.full((height, total_width, 3), 18, dtype=np.uint8)
    for index, tile in enumerate(tiles):
        x = index * (width + gutter)
        sheet[:, x : x + width] = tile
    write_png(destination, sheet)
    bounds_min = tris.reshape(-1, 3).min(axis=0)
    bounds_max = tris.reshape(-1, 3).max(axis=0)
    print(
        f"{os.path.basename(source)}: {len(tris)} tris, "
        f"bounds min {np.round(bounds_min, 3)} max {np.round(bounds_max, 3)} -> {destination}"
    )
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
