#!/usr/bin/env python3
"""Software-rasterise the runtime-generated vehicle meshes for visual review.

The build environment has no display, GPU or Vulkan/OpenGL driver, so Godot
cannot render a frame here. This script draws the *real* triangles produced by
StylizedVehicle.build() (dumped by tests/dump_vehicle_meshes.gd) with a tiny
z-buffered rasteriser, so proportions, silhouettes, wheel placement and
material colours can at least be inspected before the device pass.

It is a review aid, not a renderer: flat directional shading, no shadows, no
sky reflection, no particles, no anti-aliasing supersampling beyond 2x.

Usage:
    godot --headless --path GodotProject --script res://tests/dump_vehicle_meshes.gd
    python3 Tools/Review/render_vehicle_preview.py [dump.json] [out.png]
"""
import json
import math
import struct
import sys
import zlib

TILE_W, TILE_H = 520, 400
SS = 2  # supersampling factor for the z-buffer pass

VIEWS = [
    ("3/4 front", (4.9, 2.2, -6.8), (0.0, 0.72, 0.0)),
    ("3/4 rear", (5.2, 2.2, 7.0), (0.0, 0.72, 0.0)),
    ("side", (8.2, 1.3, 0.03), (0.0, 0.75, 0.0)),
]


def normalise(v):
    length = math.sqrt(sum(c * c for c in v)) or 1.0
    return tuple(c / length for c in v)


def sub(a, b):
    return (a[0] - b[0], a[1] - b[1], a[2] - b[2])


def cross(a, b):
    return (a[1] * b[2] - a[2] * b[1], a[2] * b[0] - a[0] * b[2], a[0] * b[1] - a[1] * b[0])


def dot(a, b):
    return a[0] * b[0] + a[1] * b[1] + a[2] * b[2]


class Camera:
    def __init__(self, eye, target, fov_deg=34.0):
        self.eye = eye
        forward = normalise(sub(target, eye))
        right = normalise(cross(forward, (0.0, 1.0, 0.0)))
        up = cross(right, forward)
        self.forward, self.right, self.up = forward, right, up
        self.focal = (TILE_W * SS * 0.5) / math.tan(math.radians(fov_deg) * 0.5)

    def project(self, point):
        rel = sub(point, self.eye)
        depth = dot(rel, self.forward)
        if depth <= 0.05:
            return None
        x = dot(rel, self.right)
        y = dot(rel, self.up)
        return (
            (TILE_W * SS * 0.5) + x * self.focal / depth,
            (TILE_H * SS * 0.5) - y * self.focal / depth,
            depth,
        )


def background(width, height):
    pixels = bytearray(width * height * 3)
    for y in range(height):
        t = y / max(height - 1, 1)
        r = int(28 + 34 * t)
        g = int(32 + 38 * t)
        b = int(42 + 46 * t)
        row = y * width * 3
        for x in range(width):
            pixels[row + x * 3] = r
            pixels[row + x * 3 + 1] = g
            pixels[row + x * 3 + 2] = b
    return pixels


def draw_ground(colour, depth_buffer, camera, width, height):
    """Checkerboard ground so wheel contact and ride height are readable."""
    tiles = []
    step = 0.6
    span = 24
    for i in range(-span, span):
        for j in range(-span, span):
            x0, x1 = i * step, (i + 1) * step
            z0, z1 = j * step, (j + 1) * step
            shade = 0.115 if (i + j) % 2 == 0 else 0.145
            if abs(x0) > 7.5 or abs(x1) > 7.5 or abs(z0) > 9.0 or abs(z1) > 9.0:
                continue
            tiles.append(((x0, 0.0, z0), (x1, 0.0, z0), (x1, 0.0, z1), (x0, 0.0, z1), shade))
    for quad in tiles:
        p0, p1, p2, p3, shade = quad
        for a, b, c in ((p0, p1, p2), (p0, p2, p3)):
            s0, s1, s2 = camera.project(a), camera.project(b), camera.project(c)
            if s0 is None or s1 is None or s2 is None:
                continue
            area = (s1[0] - s0[0]) * (s2[1] - s0[1]) - (s2[0] - s0[0]) * (s1[1] - s0[1])
            if abs(area) < 1e-6:
                continue
            inv = 1.0 / area
            rgb = (int(255 * shade), int(255 * shade * 1.04), int(255 * shade * 1.2))
            min_x = max(0, int(min(s0[0], s1[0], s2[0])))
            max_x = min(width - 1, int(max(s0[0], s1[0], s2[0])) + 1)
            min_y = max(0, int(min(s0[1], s1[1], s2[1])))
            max_y = min(height - 1, int(max(s0[1], s1[1], s2[1])) + 1)
            for y in range(min_y, max_y + 1):
                py = y + 0.5
                row = y * width
                for x in range(min_x, max_x + 1):
                    px = x + 0.5
                    w0 = ((s1[0] - px) * (s2[1] - py) - (s2[0] - px) * (s1[1] - py)) * inv
                    w1 = ((s2[0] - px) * (s0[1] - py) - (s0[0] - px) * (s2[1] - py)) * inv
                    w2 = 1.0 - w0 - w1
                    if w0 < 0.0 or w1 < 0.0 or w2 < 0.0:
                        continue
                    depth = w0 * s0[2] + w1 * s1[2] + w2 * s2[2]
                    index = row + x
                    if depth < depth_buffer[index]:
                        depth_buffer[index] = depth
                        offset = index * 3
                        colour[offset], colour[offset + 1], colour[offset + 2] = rgb


def rasterise(meshes, camera, width, height):
    colour = bytearray(background(width, height))
    depth_buffer = [float("inf")] * (width * height)
    draw_ground(colour, depth_buffer, camera, width, height)
    light = normalise((0.45, 0.85, 0.35))
    lighting_pool = {}

    for mesh in meshes:
        r, g, b, a = mesh["colour"]
        base = (r, g, b)
        verts = mesh["vertices"]
        normals = mesh["normals"]
        indices = mesh["indices"]
        tri_count = len(indices) // 3 if indices else len(verts) // 9
        for tri in range(tri_count):
            if indices:
                i0, i1, i2 = indices[tri * 3], indices[tri * 3 + 1], indices[tri * 3 + 2]
            else:
                i0, i1, i2 = tri * 3, tri * 3 + 1, tri * 3 + 2
            p0 = (verts[i0 * 3], verts[i0 * 3 + 1], verts[i0 * 3 + 2])
            p1 = (verts[i1 * 3], verts[i1 * 3 + 1], verts[i1 * 3 + 2])
            p2 = (verts[i2 * 3], verts[i2 * 3 + 1], verts[i2 * 3 + 2])
            s0, s1, s2 = camera.project(p0), camera.project(p1), camera.project(p2)
            if s0 is None or s1 is None or s2 is None:
                continue
            area = (s1[0] - s0[0]) * (s2[1] - s0[1]) - (s2[0] - s0[0]) * (s1[1] - s0[1])
            if abs(area) < 1e-6:
                continue

            if normals:
                n = (normals[i0 * 3], normals[i0 * 3 + 1], normals[i0 * 3 + 2])
            else:
                n = normalise(cross(sub(p1, p0), sub(p2, p0)))
            # Flip faces pointing away from the camera for two-sided material.
            to_eye = normalise(sub(camera.eye, p0))
            if dot(n, to_eye) < 0.0:
                n = (-n[0], -n[1], -n[2])

            key = (round(n[0], 2), round(n[1], 2), round(n[2], 2))
            shade = lighting_pool.get(key)
            if shade is None:
                lambert = max(0.0, dot(n, light))
                sky = max(0.0, n[1]) * 0.16
                shade = 0.30 + 0.62 * lambert + sky
                lighting_pool[key] = shade
            colour_rgb = (
                min(255, int(255 * base[0] * shade)),
                min(255, int(255 * base[1] * shade)),
                min(255, int(255 * base[2] * shade)),
            )

            min_x = max(0, int(min(s0[0], s1[0], s2[0])))
            max_x = min(width - 1, int(max(s0[0], s1[0], s2[0])) + 1)
            min_y = max(0, int(min(s0[1], s1[1], s2[1])))
            max_y = min(height - 1, int(max(s0[1], s1[1], s2[1])) + 1)
            if max_x < min_x or max_y < min_y:
                continue

            inv = 1.0 / area
            for y in range(min_y, max_y + 1):
                py = y + 0.5
                row = y * width
                for x in range(min_x, max_x + 1):
                    px = x + 0.5
                    w0 = ((s1[0] - px) * (s2[1] - py) - (s2[0] - px) * (s1[1] - py)) * inv
                    w1 = ((s2[0] - px) * (s0[1] - py) - (s0[0] - px) * (s2[1] - py)) * inv
                    w2 = 1.0 - w0 - w1
                    if w0 < 0.0 or w1 < 0.0 or w2 < 0.0:
                        continue
                    depth = w0 * s0[2] + w1 * s1[2] + w2 * s2[2]
                    index = row + x
                    if depth < depth_buffer[index]:
                        depth_buffer[index] = depth
                        offset = index * 3
                        colour[offset] = colour_rgb[0]
                        colour[offset + 1] = colour_rgb[1]
                        colour[offset + 2] = colour_rgb[2]
    return colour


def downsample(colour, width, height):
    out = bytearray((width // SS) * (height // SS) * 3)
    w = width // SS
    for y in range(0, height, SS):
        for x in range(0, width, SS):
            r = g = b = 0
            for dy in range(SS):
                for dx in range(SS):
                    offset = ((y + dy) * width + (x + dx)) * 3
                    r += colour[offset]
                    g += colour[offset + 1]
                    b += colour[offset + 2]
            count = SS * SS
            out_offset = ((y // SS) * w + (x // SS)) * 3
            out[out_offset] = r // count
            out[out_offset + 1] = g // count
            out[out_offset + 2] = b // count
    return out


def write_png(path, pixels, width, height):
    raw = bytearray()
    for y in range(height):
        raw.append(0)
        raw.extend(pixels[y * width * 3:(y + 1) * width * 3])

    def chunk(tag, data):
        return (
            struct.pack(">I", len(data))
            + tag
            + data
            + struct.pack(">I", zlib.crc32(tag + data) & 0xFFFFFFFF)
        )

    header = struct.pack(">IIBBBBB", width, height, 8, 2, 0, 0, 0)
    with open(path, "wb") as handle:
        handle.write(b"\x89PNG\r\n\x1a\n")
        handle.write(chunk(b"IHDR", header))
        handle.write(chunk(b"IDAT", zlib.compress(bytes(raw), 6)))
        handle.write(chunk(b"IEND", b""))


def add_label(canvas, width, x0, y0, text):
    """Tiny 3x5 bitmap font, enough to caption the tiles."""
    glyphs = {
        "0": ["111", "101", "101", "101", "111"],
        "1": ["010", "110", "010", "010", "111"],
        "2": ["111", "001", "111", "100", "111"],
        "3": ["111", "001", "111", "001", "111"],
        "4": ["101", "101", "111", "001", "001"],
        "5": ["111", "100", "111", "001", "111"],
        "6": ["111", "100", "111", "101", "111"],
        "7": ["111", "001", "010", "010", "010"],
        "8": ["111", "101", "111", "101", "111"],
        "9": ["111", "101", "111", "001", "111"],
        "/": ["001", "001", "010", "100", "100"],
        " ": ["000", "000", "000", "000", "000"],
        "A": ["111", "101", "111", "101", "101"],
        "B": ["111", "101", "110", "101", "111"],
        "C": ["111", "100", "100", "100", "111"],
        "D": ["110", "101", "101", "101", "110"],
        "E": ["111", "100", "111", "100", "111"],
        "F": ["111", "100", "111", "100", "100"],
        "G": ["111", "100", "101", "101", "111"],
        "H": ["101", "101", "111", "101", "101"],
        "I": ["111", "010", "010", "010", "111"],
        "J": ["001", "001", "001", "101", "111"],
        "K": ["101", "101", "110", "101", "101"],
        "L": ["100", "100", "100", "100", "111"],
        "M": ["101", "111", "111", "101", "101"],
        "N": ["101", "111", "111", "111", "101"],
        "O": ["111", "101", "101", "101", "111"],
        "P": ["111", "101", "111", "100", "100"],
        "Q": ["111", "101", "101", "111", "001"],
        "R": ["111", "101", "111", "110", "101"],
        "S": ["111", "100", "111", "001", "111"],
        "T": ["111", "010", "010", "010", "010"],
        "U": ["101", "101", "101", "101", "111"],
        "V": ["101", "101", "101", "101", "010"],
        "W": ["101", "101", "111", "111", "101"],
        "X": ["101", "101", "010", "101", "101"],
        "Y": ["101", "101", "010", "010", "010"],
        "Z": ["111", "001", "010", "100", "111"],
        "-": ["000", "000", "111", "000", "000"],
        ".": ["000", "000", "000", "000", "010"],
        ">": ["100", "010", "001", "010", "100"],
    }
    scale = 3
    cursor = x0
    for char in text.upper():
        glyph = glyphs.get(char, glyphs[" "])
        for gy, row in enumerate(glyph):
            for gx, bit in enumerate(row):
                if bit != "1":
                    continue
                for dy in range(scale):
                    for dx in range(scale):
                        px = cursor + gx * scale + dx
                        py = y0 + gy * scale + dy
                        if 0 <= px < width:
                            offset = (py * width + px) * 3
                            if offset + 2 < len(canvas):
                                canvas[offset] = 235
                                canvas[offset + 1] = 238
                                canvas[offset + 2] = 242
        cursor += 4 * scale


def main():
    dump_path = sys.argv[1] if len(sys.argv) > 1 else "/tmp/vehicle_mesh_dump.json"
    out_path = sys.argv[2] if len(sys.argv) > 2 else "Documentation/Migration/previews/gate2_vehicles.png"
    with open(dump_path, "r", encoding="utf-8") as handle:
        document = json.load(handle)

    vehicles = document["vehicles"]
    columns = len(VIEWS)
    sheet_w = TILE_W * columns
    sheet_h = TILE_H * len(vehicles)
    sheet = bytearray(sheet_w * sheet_h * 3)
    for index in range(sheet_w * sheet_h):
        sheet[index * 3] = 16
        sheet[index * 3 + 1] = 18
        sheet[index * 3 + 2] = 24

    for row, vehicle in enumerate(vehicles):
        for col, (label, eye, target) in enumerate(VIEWS):
            camera = Camera(eye, target)
            pixels = rasterise(vehicle["meshes"], camera, TILE_W * SS, TILE_H * SS)
            tile = downsample(pixels, TILE_W * SS, TILE_H * SS)
            for y in range(TILE_H):
                dest = ((row * TILE_H + y) * sheet_w + col * TILE_W) * 3
                src = y * TILE_W * 3
                sheet[dest:dest + TILE_W * 3] = tile[src:src + TILE_W * 3]
            add_label(sheet, sheet_w, col * TILE_W + 12, row * TILE_H + 12, label)
        metrics = vehicle["metrics"]
        caption = "%s  %dTRIS %dMESHES" % (
            vehicle["id"],
            metrics["triangles"],
            metrics["mesh_instances"],
        )
        add_label(sheet, sheet_w, 150, row * TILE_H + 12, caption)

    write_png(out_path, sheet, sheet_w, sheet_h)
    print("wrote %s (%dx%d)" % (out_path, sheet_w, sheet_h))
    for vehicle in vehicles:
        metrics = vehicle["metrics"]
        print(
            "  %-8s %4d tris %3d meshes  size %.2f x %.2f x %.2f  y %.2f..%.2f"
            % (
                vehicle["id"],
                metrics["triangles"],
                metrics["mesh_instances"],
                metrics["size"][0],
                metrics["size"][1],
                metrics["size"][2],
                metrics["min_y"],
                metrics["max_y"],
            )
        )


if __name__ == "__main__":
    main()
