#!/usr/bin/env python3
"""Author the three Nairobi Racing production vehicles as glTF 2.0 binaries.

    python3 Tools/AssetForge/build_vehicles.py [--check]

Blender is not installed in the build environment, so this script is the offline
authoring stage.  It writes exactly what a Blender -> glTF export would hand to
Godot, and encodes the same contract:

  * metres, Y-up, -Z forward, origin on the ground between the axles;
  * one GLB per vehicle per LOD (`assets/vehicles/<id>_l0..l2.glb`);
  * named wheel attachment nodes (`wheel_FL`, `wheel_FR`, `wheel_RL`,
    `wheel_RR`), pivots at the wheel centre so spin and steer are pure
    rotations;
  * marker nodes for exhaust tips, headlights and (for the matatu) the route
    board that carries the "111" destination sign;
  * separate materials (paint, glass, tyre, rim, chrome, grille, lamp_lens,
    lamp_tail, interior, caliper, livery);
  * three LODs with a documented triangle budget.

`data/vehicle_art.json` records the metrics the runtime reads (wheel radius,
track, wheelbase, triangle counts, byte sizes, material names), so gameplay code
never guesses dimensions.

No external Python packages are required.
"""

from __future__ import annotations

import json
import math
import os
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))

from gltf import GlbScene, Material, MeshBuilder, add, rotate_local  # noqa: E402

ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), "..", ".."))
OUT_DIR = os.path.join(ROOT, "GodotProject", "assets", "vehicles")
DATA_PATH = os.path.join(ROOT, "GodotProject", "data", "vehicle_art.json")

TAU = math.tau

# --- materials --------------------------------------------------------------


def materials() -> dict:
    def mat(name, base, metallic, roughness, emissive=None, alpha=1.0, double=False) -> Material:
        return Material(name, base, metallic, roughness, emissive, alpha, double)

    return {
        "paint": mat("paint", (0.92, 0.33, 0.05), 0.55, 0.25),
        "paint_accent": mat("paint_accent", (0.98, 0.80, 0.09), 0.45, 0.28),
        "glass": mat("glass", (0.20, 0.26, 0.34), 0.15, 0.06, alpha=0.38, double=True),
        "tyre": mat("tyre", (0.035, 0.035, 0.04), 0.0, 0.92),
        "rim": mat("rim", (0.42, 0.44, 0.47), 0.88, 0.30),
        "rim_dark": mat("rim_dark", (0.06, 0.06, 0.07), 0.5, 0.55),
        "chrome": mat("chrome", (0.78, 0.80, 0.83), 1.0, 0.16),
        "grille": mat("grille", (0.03, 0.03, 0.04), 0.35, 0.55),
        "trim": mat("trim", (0.07, 0.07, 0.08), 0.25, 0.55),
        "lamp_lens": mat("lamp_lens", (1.0, 0.97, 0.88), 0.1, 0.12, emissive=(0.95, 0.92, 0.80)),
        "lamp_tail": mat("lamp_tail", (0.72, 0.06, 0.05), 0.1, 0.25, emissive=(0.85, 0.06, 0.04)),
        "lamp_amber": mat("lamp_amber", (0.9, 0.45, 0.05), 0.1, 0.3, emissive=(0.75, 0.35, 0.02)),
        "interior": mat("interior", (0.11, 0.11, 0.12), 0.0, 0.85),
        "caliper": mat("caliper", (0.85, 0.10, 0.08), 0.4, 0.35),
        "disc": mat("disc", (0.28, 0.28, 0.30), 0.8, 0.45),
        "livery_a": mat("livery_a", (0.06, 0.42, 0.55), 0.3, 0.35),
        "livery_b": mat("livery_b", (0.78, 0.12, 0.36), 0.25, 0.40),
        "livery_white": mat("livery_white", (0.95, 0.95, 0.93), 0.1, 0.45),
        "plate": mat("plate", (0.92, 0.92, 0.88), 0.1, 0.5),
    }


# --- shared geometry helpers ------------------------------------------------


def body_profile(w: float, y1: float, y_lip: float, y_bottom: float, h_ref: float) -> list:
    """Closed cross-section, clockwise seen from behind -> outward normals.

    `y_bottom` is raised at the wheel stations to cut a real, curved wheel arch
    into the hull, so the tyres sit inside an opening instead of behind a slab.
    `y_lip` is the shouldered widest line; the fender covers the top of the tyre
    from there upwards.
    """
    return [
        (-0.80 * w, y1),
        (-0.97 * w, y1 - 0.12 * h_ref),
        (-1.00 * w, y_lip),
        (-0.95 * w, y_bottom),
        (-0.55 * w, y_bottom),
        (0.55 * w, y_bottom),
        (0.95 * w, y_bottom),
        (1.00 * w, y_lip),
        (0.97 * w, y1 - 0.12 * h_ref),
        (0.80 * w, y1),
    ]


def cabin_profile(w: float, y0: float, y1: float) -> list:
    """Tumblehome-heavy cross-section for the greenhouse."""
    h = max(y1 - y0, 0.02)
    return [
        (-0.60 * w, y1),
        (-0.86 * w, y1 - 0.10 * h),
        (-0.97 * w, y0 + 0.55 * h),
        (-0.99 * w, y0),
        (0.99 * w, y0),
        (0.97 * w, y0 + 0.55 * h),
        (0.86 * w, y1 - 0.10 * h),
        (0.60 * w, y1),
    ]


def _lerp_rows(rows: list, z: float) -> tuple:
    """Interpolate (w, y0, y1) of the hull rows at an arbitrary station."""
    if z <= rows[0][0]:
        return rows[0][1:]
    if z >= rows[-1][0]:
        return rows[-1][1:]
    for index in range(len(rows) - 1):
        z_a, w_a, y0_a, y1_a = rows[index]
        z_b, w_b, y0_b, y1_b = rows[index + 1]
        if z_a <= z <= z_b:
            t = 0.0 if z_b == z_a else (z - z_a) / (z_b - z_a)
            return (
                w_a + (w_b - w_a) * t,
                y0_a + (y0_b - y0_a) * t,
                y1_a + (y1_b - y1_a) * t,
            )
    return rows[-1][1:]


def body_sections(rows: list, y_lip: float, arches=(), samples: int = 7) -> list:
    """Hull loft sections with a curved wheel arch cut at each axle.

    `rows` are (z, half_width, y_bottom, y_top); `arches` are (centre_z,
    half_length).  Between the arch stations the hull keeps its sill height, and
    over the axle the bottom edge follows a cosine curve up to just below the
    shoulder line.
    """
    base_bottom = min(row[2] for row in rows)
    arch_top = y_lip - 0.03
    stations = [(z, w, y0, y1) for z, w, y0, y1 in rows]
    for centre, half in arches:
        for index in range(samples):
            t = -1.0 + 2.0 * index / (samples - 1)
            z = centre + t * half
            w, y0, y1 = _lerp_rows(rows, z)
            lift = math.cos(t * math.pi * 0.5) ** 1.5
            y0 = y0 + (arch_top - base_bottom) * lift
            stations.append((z, w, y0, y1))
    stations.sort(key=lambda entry: entry[0])
    sections = []
    for z, w, y0, y1 in stations:
        h_ref = max(y1 - base_bottom, 0.02)
        sections.append((z, body_profile(w, y1, min(y_lip, y1 - 0.02), y0, h_ref)))
    return sections


def roof_skin(
    builder: MeshBuilder,
    rows: list,
    material: str = "paint",
    lift: float = 0.004,
    min_y: float = 0.0,
) -> None:
    """Paints the crown of a greenhouse loft.

    A flat box over a lofted canopy always reads as a floating plate, so the
    roof is skinned quad-by-quad along the same rows as the glass, a few
    millimetres proud of it. The skin follows the rake of the windscreen and the
    tumblehome at the sides exactly.
    """
    for (z_a, w_a, _y0_a, y1_a), (z_b, w_b, _y0_b, y1_b) in zip(rows, rows[1:]):
        if y1_a < min_y or y1_b < min_y:
            continue
        half_a = 0.60 * w_a
        half_b = 0.60 * w_b
        builder.quad(
            material,
            (-half_a, y1_a + lift, z_a),
            (half_a, y1_a + lift, z_a),
            (half_b, y1_b + lift, z_b),
            (-half_b, y1_b + lift, z_b),
        )


def cabin_sections(rows: list) -> list:
    return [(z, cabin_profile(w, y0, y1)) for z, w, y0, y1 in rows]


def wheel_mesh(builder: MeshBuilder, radius: float, width: float, rim_ratio: float, detail: int, accent: str) -> None:
    """Tyre + rim (+ brake hardware at LOD0), centred on the origin, axle along X."""
    half = width * 0.5
    r = radius
    inner = r * 0.58
    # revolve() profiles are (radius, offset_along_axis), ordered CCW in the
    # (along, radius) plane so the surface normals point outwards.
    tyre_profile = [
        (inner, -half),
        (inner, half),
        (r * 0.86, half),
        (r, half * 0.55),
        (r, -half * 0.55),
        (r * 0.86, -half),
    ]
    segments = 26 if detail == 0 else (14 if detail == 1 else 10)
    builder.revolve("tyre", (0.0, 0.0, 0.0), tyre_profile, segments=segments, close=True)

    rim_r = r * rim_ratio
    if detail == 0:
        # Recessed dark barrel behind the spokes, polished lip, hub and five spokes.
        builder.cylinder("rim_dark", (half * 0.14, 0.0, 0.0), rim_r * 0.90, width * 0.10, "x", 20, caps=True)
        builder.revolve(
            "rim",
            (0.0, 0.0, 0.0),
            [(rim_r * 0.92, half * 0.34), (rim_r, half * 0.52), (rim_r * 1.04, half * 0.34)],
            segments=20,
            close=True,
        )
        builder.cylinder("rim_dark", (0.0, 0.0, 0.0), rim_r * 0.34, width * 0.55, "x", 14, caps=True)
        for index in range(5):
            angle = TAU * index / 5.0
            centre = rotate_local((0.0, rim_r * 0.52, 0.0), (angle, 0.0, 0.0))
            builder.box(
                "rim",
                add((half * 0.34, 0.0, 0.0), centre),
                (width * 0.16, rim_r * 1.02, rim_r * 0.20),
                (angle, 0.0, 0.0),
            )
        builder.cylinder("rim", (half * 0.44, 0.0, 0.0), rim_r * 0.20, width * 0.12, "x", 8, caps=True)
        builder.cylinder("disc", (-width * 0.04, 0.0, 0.0), r * 0.52, width * 0.10, "x", 16, caps=True)
        caliper_centre = rotate_local((0.0, r * 0.46, 0.0), (2.3, 0.0, 0.0))
        builder.box(
            accent,
            add((-width * 0.02, 0.0, 0.0), caliper_centre),
            (width * 0.16, r * 0.30, r * 0.16),
            (2.3, 0.0, 0.0),
        )
    elif detail == 1:
        builder.cylinder("rim", (half * 0.28, 0.0, 0.0), rim_r * 0.92, width * 0.22, "x", 14, caps=True)
        builder.cylinder("rim_dark", (half * 0.34, 0.0, 0.0), rim_r * 0.40, width * 0.16, "x", 10, caps=True)
    else:
        builder.cylinder("rim", (half * 0.16, 0.0, 0.0), rim_r * 0.88, width * 0.28, "x", 8, caps=True)


def lamp(
    builder: MeshBuilder,
    centre,
    size,
    housing_material: str = "grille",
    lens_material: str = "lamp_lens",
    forward: float = -1.0,
) -> None:
    """Housing box with an inset lens facing -Z (forward=-1) or +Z."""
    x, y, z = centre
    builder.box(housing_material, (x, y, z), size)
    lens = (size[0] * 0.86, size[1] * 0.72, size[2] * 0.45)
    builder.box(lens_material, (x, y, z + forward * size[2] * 0.42), lens)


def exhaust(builder: MeshBuilder, centre, radius: float, length: float) -> None:
    profile = [
        (radius * 0.72, -length * 0.5),
        (radius * 0.72, length * 0.5),
        (radius, length * 0.5),
        (radius, -length * 0.5),
    ]
    builder.revolve("chrome", centre, profile, segments=14, close=True)
    builder.cylinder("grille", (centre[0], centre[1], centre[2] + length * 0.02), radius * 0.70, 0.02, "z", 12, caps=True)


def mirror(builder: MeshBuilder, side: float, x: float, y: float, z: float, scale: float = 1.0) -> None:
    builder.box("paint", (side * (x + 0.04 * scale), y, z), (0.10 * scale, 0.04, 0.05))
    builder.box("paint", (side * (x + 0.09 * scale), y + 0.02, z), (0.12 * scale, 0.09 * scale, 0.07 * scale))
    builder.box("glass", (side * (x + 0.15 * scale), y + 0.02, z), (0.02, 0.07 * scale, 0.055 * scale))


def arch_flare(
    builder: MeshBuilder,
    side: float,
    centre_z: float,
    wheel_radius: float,
    arch_radius: float = 0.50,
    material: str = "paint",
    segments: int = 7,
    x: float = 0.945,
    depth: float = 0.22,
    liner: bool = True,
) -> None:
    """A raised wheel-arch lip: short tangent boxes swept over the tyre.

    The hull already cuts a real arch; without a proud lip the opening still
    reads as a hole punched in a slab. These segments sit just outside the tyre
    so the fender has a visible edge from the garage and the chase camera.
    """
    for index in range(segments):
        angle = math.pi * (0.10 + 0.80 * index / max(segments - 1, 1))
        y = wheel_radius + arch_radius * math.sin(angle)
        z = centre_z + arch_radius * math.cos(angle)
        builder.box(material, (side * x, y, z), (0.095, depth, 0.050), (-angle, 0.0, 0.0))
    # Arch inner liner, so looking through the opening never shows daylight.
    if liner:
        height = arch_radius * 1.25
        builder.box("grille", (side * (x - 0.11), 0.06 + height * 0.5, centre_z), (0.02, height, arch_radius * 1.15))


def roof_stripes(builder: MeshBuilder, rows: list, min_y: float = 0.0, material: str = "livery_white") -> None:
    """Two livery stripes painted on the crown, following the roof rake."""
    for (z_a, w_a, _y0_a, y1_a), (z_b, w_b, _y0_b, y1_b) in zip(rows, rows[1:]):
        if y1_a < min_y or y1_b < min_y:
            continue
        for offset in (-0.19, 0.13):
            half_a = 0.60 * w_a
            half_b = 0.60 * w_b
            # Keep the stripe inside the crown and clamp near the screen rake.
            if abs(offset) + 0.05 > half_a or abs(offset) + 0.05 > half_b:
                continue
            builder.quad(
                material,
                (offset, y1_a + 0.008, z_a),
                (offset + 0.06, y1_a + 0.008, z_a),
                (offset + 0.06, y1_b + 0.008, z_b),
                (offset, y1_b + 0.008, z_b),
            )


def bonnet_stripes(builder: MeshBuilder, rows: list, z_from: float, z_to: float) -> None:
    """Twin stripes down the bonnet, clipped to the interpolated top line."""
    stations = [row for row in rows if z_from <= row[0] <= z_to]
    for (z_a, w_a, _y0_a, y1_a), (z_b, w_b, _y0_b, y1_b) in zip(stations, stations[1:]):
        for offset in (-0.20, 0.14):
            builder.quad(
                "livery_white",
                (offset, y1_a + 0.006, z_a),
                (offset + 0.06, y1_a + 0.006, z_a),
                (offset + 0.06, y1_b + 0.006, z_b),
                (offset, y1_b + 0.006, z_b),
            )


def cabin_interior(builder: MeshBuilder, width: float, z_front: float, z_back: float, belt_y: float, roof_y: float) -> None:
    """Seats, dash and steering wheel, sized to read through tinted glass."""
    span = abs(z_back - z_front)
    cushion = belt_y - 0.10
    for side in (-1.0, 1.0):
        x = side * width * 0.30
        z = z_front + span * 0.58
        builder.box("interior", (x, cushion, z), (width * 0.46, 0.14, 0.46))
        builder.box("interior", (x, cushion + 0.22, z + 0.20), (width * 0.46, 0.42, 0.12))
        builder.box("interior", (x, roof_y - 0.16, z + 0.16), (width * 0.34, 0.12, 0.24))
    builder.box("interior", (0.0, belt_y + 0.02, z_front + 0.06), (width * 1.45, 0.10, 0.16))
    # Right-hand drive, as in Kenya: the driver sits at +X.
    wheel_centre = (width * 0.30, belt_y + 0.10, z_front + 0.20)
    builder.revolve(
        "interior",
        wheel_centre,
        [(0.12, -0.015), (0.12, 0.015), (0.15, 0.015), (0.15, -0.015)],
        segments=12,
        close=True,
        axis="z",
    )


# --- vehicle: Safari Rally GT ----------------------------------------------


def strut(builder: MeshBuilder, material: str, x: float, y0: float, z0: float, y1: float, z1: float, width: float, thickness: float) -> None:
    """A box aligned between two points in the YZ plane (pillars, cage bars)."""
    length = math.hypot(y1 - y0, z1 - z0)
    angle = math.atan2(z1 - z0, y1 - y0)
    builder.box(material, (x, (y0 + y1) * 0.5, (z0 + z1) * 0.5), (width, length, thickness), (angle, 0.0, 0.0))


def build_rally(detail: int) -> tuple:
    """Safari Rally GT: widebody AWD coupe with a full aero and livery pass.

    Authored parametrically (no Blender in this environment). Every addition is
    driven by shared helpers so LOD1/LOD2 stay inside their triangle budgets:
    silhouette, flares and lamps are kept at every LOD; panel lines, roundels,
    cage, seats and aero furniture are LOD0 only.
    """
    b = MeshBuilder()
    rows = [
        (-2.22, 0.72, 0.32, 0.54),
        (-2.12, 0.84, 0.27, 0.66),
        (-1.98, 0.90, 0.23, 0.74),
        (-1.72, 0.93, 0.20, 0.79),
        (-1.34, 0.94, 0.19, 0.82),
        (-0.96, 0.94, 0.18, 0.845),
        (-0.62, 0.94, 0.18, 0.855),
        (-0.05, 0.94, 0.18, 0.865),
        (0.62, 0.94, 0.18, 0.865),
        (1.10, 0.94, 0.19, 0.855),
        (1.36, 0.94, 0.20, 0.835),
        (1.72, 0.93, 0.23, 0.80),
        (2.04, 0.88, 0.26, 0.75),
        (2.17, 0.79, 0.30, 0.64),
        (2.23, 0.68, 0.33, 0.55),
    ]
    front_z, rear_z = -1.34, 1.36
    b.loft("paint", body_sections(rows, 0.60, [(front_z, 0.44), (rear_z, 0.46)]))
    # Greenhouse is deliberately narrower than the body: a full-width canopy
    # reads as a bubble car, not a rally coupe.
    cabin = [
        (-1.00, 0.50, 0.79, 0.855),
        (-0.80, 0.65, 0.79, 1.02),
        (-0.42, 0.73, 0.79, 1.21),
        (0.02, 0.755, 0.79, 1.30),
        (0.60, 0.755, 0.79, 1.315),
        (1.06, 0.72, 0.795, 1.245),
        (1.42, 0.63, 0.80, 1.05),
        (1.58, 0.50, 0.81, 0.89),
    ]
    b.loft("glass", cabin_sections(cabin))
    roof_skin(b, cabin, min_y=1.19)
    roof_stripes(b, cabin, min_y=1.19)
    bonnet_stripes(b, rows, -1.72, -0.70)
    # Belt rail and chrome window trim, then the pillars themselves.
    for side in (-1.0, 1.0):
        b.box("paint", (side * 0.876, 0.825, 0.26), (0.045, 0.045, 2.30))
        b.box("chrome", (side * 0.868, 0.868, 0.12), (0.028, 0.022, 1.32))
        if detail <= 1:
            b.box("trim", (side * 0.872, 1.005, 0.12), (0.030, 0.012, 1.06))          # window seal
    cabin_interior(b, 0.72, -0.70, 1.20, 0.80, 1.28)
    if detail <= 1:
        # B-pillars split the side glass; without them the greenhouse is one
        # continuous dark band.
        for side in (-1.0, 1.0):
            b.box("paint", (side * 0.744, 1.045, 0.42), (0.030, 0.40, 0.085))
    if detail == 0:
        # Roll cage, buckets and a wheel you can actually see through the glass.
        for side in (-1.0, 1.0):
            strut(b, "trim", side * 0.63, 0.80, 0.72, 1.27, 0.80, 0.045, 0.045)
            strut(b, "trim", side * 0.63, 0.80, 0.70, 1.24, 0.10, 0.040, 0.040)
            strut(b, "trim", side * 0.70, 0.84, -0.42, 1.22, -0.10, 0.038, 0.038)
            b.box("interior", (side * 0.30, 0.98, 0.28), (0.40, 0.34, 0.16))
            b.box("interior", (side * 0.30, 1.14, 0.40), (0.36, 0.30, 0.10))
        b.box("interior", (0.0, 0.865, -0.34), (1.10, 0.10, 0.34))                 # dash
        b.cylinder("rim_dark", (-0.34, 1.02, -0.30), 0.15, 0.03, "z", 14, caps=True)
        b.box("trim", (-0.34, 0.99, -0.40), (0.05, 0.05, 0.24))
    # --- Front end -------------------------------------------------------
    b.box("grille", (0.0, 0.44, -2.175), (1.10, 0.24, 0.07))
    slats = 4 if detail == 0 else 2
    for index in range(slats):
        b.box("chrome", (0.0, 0.35 + 0.06 * index, -2.205), (1.00, 0.014, 0.03))
    b.box("paint_accent", (0.0, 0.50, -2.20), (0.20, 0.06, 0.02))                 # badge bar
    b.box("grille", (0.0, 0.27, -2.15), (1.44, 0.09, 0.10))
    if detail <= 1:
        b.box("grille", (0.0, 0.26, -2.20), (1.46, 0.15, 0.10))                    # front valance
    b.box("grille", (0.0, 0.20, -2.19), (1.72, 0.030, 0.26))                      # splitter
    for side in (-1.0, 1.0):
        if detail <= 1:
            b.box("trim", (side * 0.90, 0.22, -2.30), (0.035, 0.10, 0.26))        # fence
            b.box("trim", (side * 0.72, 0.24, -2.28), (0.16, 0.018, 0.16))           # canard
        lamp(b, (side * 0.50, 0.665, -2.155), (0.38, 0.105, 0.075))
        b.box("lamp_lens", (side * 0.38, 0.585, -2.195), (0.26, 0.020, 0.02))     # DRL
        b.box("lamp_amber", (side * 0.70, 0.585, -2.185), (0.07, 0.024, 0.02))
        b.box("grille", (side * 0.52, 0.395, -2.175), (0.26, 0.14, 0.05))         # brake duct
        b.box("trim", (side * 0.80, 0.24, -2.08), (0.05, 0.16, 0.24))
    # Bonnet: scoop plus two louvre panels.
    b.box("paint", (0.0, 0.878, -0.92), (0.34, 0.045, 0.42))
    b.box("grille", (0.0, 0.895, -0.72), (0.28, 0.022, 0.10))
    for side in (-1.0, 1.0):
        for index in range(3 if detail == 0 else 1):
            louvre_z = -1.30 - 0.09 * index
            hood_y = _lerp_rows(rows, louvre_z)[2]
            b.box("trim", (side * 0.46, hood_y + 0.012, louvre_z), (0.30, 0.012, 0.045))
    if detail == 0:
        # Wipers parked on the screen.
        for side in (-1.0, 1.0):
            b.box("trim", (side * 0.28, 1.075, -0.765), (0.46, 0.012, 0.016), (0.62, 0.0, 0.0))
    # --- Sides -----------------------------------------------------------
    for side in (-1.0, 1.0):
        if detail <= 1:
            b.box("trim", (side * 0.905, 0.19, 0.02), (0.070, 0.075, 2.28))           # sill
            b.box("paint", (side * 0.948, 0.30, 0.02), (0.020, 0.075, 1.86))          # skirt
            b.box("livery_a", (side * 0.952, 0.40, 0.06), (0.012, 0.045, 1.50))
            b.box("livery_b", (side * 0.952, 0.455, 0.06), (0.010, 0.014, 1.50))
            b.box("trim", (side * 0.944, 0.62, 0.05), (0.008, 0.010, 2.90))          # crease
        segments = 7 if detail == 0 else (5 if detail == 1 else 3)
        arch_flare(b, side, front_z, 0.36, 0.435, "paint", segments, liner=detail <= 1)
        arch_flare(b, side, rear_z, 0.36, 0.455, "paint", segments, liner=detail <= 1)
        if detail <= 1:
            mirror(b, side, 0.885, 0.93, -0.70, 1.05)
            b.box("lamp_amber", (side * 0.975, 0.885, -0.70), (0.02, 0.018, 0.10))
        if detail == 0:
            # Door cut lines, handles, roundel and a small vent behind the front arch.
            b.box("trim", (side * 0.944, 0.50, 0.10), (0.006, 0.46, 0.010))
            b.box("trim", (side * 0.944, 0.50, 0.84), (0.006, 0.46, 0.010))
            b.box("chrome", (side * 0.950, 0.70, 0.52), (0.020, 0.030, 0.13))
            b.cylinder("livery_white", (side * 0.955, 0.60, 0.38), 0.215, 0.010, "x", 20, caps=True)
            b.cylinder("livery_a", (side * 0.960, 0.60, 0.38), 0.170, 0.010, "x", 20, caps=True)
            b.cylinder("livery_white", (side * 0.965, 0.60, 0.38), 0.125, 0.010, "x", 16, caps=True)
            b.box("grille", (side * 0.940, 0.55, -0.98), (0.014, 0.10, 0.26))
            for index in range(3):
                b.box("chrome", (side * 0.946, 0.52 + 0.03 * index, -0.98), (0.010, 0.010, 0.24))
    # --- Rear end --------------------------------------------------------
    if detail <= 1:
        b.box("trim", (0.0, 0.31, 2.185), (1.56, 0.16, 0.10))                     # rear valance
    b.box("trim", (0.0, 0.20, 2.18), (1.80, 0.030, 0.24))
    for index in range(5 if detail == 0 else 2):
        b.box("trim", (-0.56 + 0.28 * index, 0.16, 2.10), (0.035, 0.10, 0.24))
    b.box("trim", (0.0, 0.36, 2.17), (1.44, 0.18, 0.08))
    b.box("plate", (0.0, 0.52, 2.225), (0.46, 0.13, 0.012))
    for side in (-1.0, 1.0):
        lamp(b, (side * 0.50, 0.70, 2.17), (0.36, 0.105, 0.06), "grille", "lamp_tail", 1.0)
        b.box("lamp_tail", (side * 0.50, 0.615, 2.20), (0.30, 0.018, 0.02))
        b.box("trim", (side * 0.26, 0.19, 2.20), (0.05, 0.10, 0.08))
    b.box("lamp_tail", (0.0, 0.79, 2.185), (0.52, 0.030, 0.02))                  # third brake light
    exhaust(b, (0.34, 0.325, 2.28), 0.058, 0.15)
    exhaust(b, (0.50, 0.325, 2.28), 0.058, 0.15)
    if detail == 0:
        b.box("lamp_amber", (-0.80, 0.28, 2.25), (0.07, 0.05, 0.10))              # tow hook
    # --- Wing ------------------------------------------------------------
    if detail <= 1:
        for side in (-1.0, 1.0):
            strut(b, "trim", side * 0.46, 0.86, 1.92, 1.03, 1.98, 0.055, 0.10)
        b.box("paint", (0.0, 1.055, 1.99), (1.40, 0.045, 0.30))
        b.box("paint_accent", (0.0, 1.072, 2.09), (1.42, 0.018, 0.045))
        b.box("grille", (0.0, 1.058, 1.84), (1.30, 0.030, 0.06))                  # gurney slot
        for side in (-1.0, 1.0):
            b.box("paint", (side * 0.70, 1.062, 1.99), (0.03, 0.16, 0.32))
        if detail == 0:
            for side in (-1.0, 1.0):
                b.box("trim", (side * 0.26, 0.845, -1.15), (0.24, 0.02, 0.32))
                b.box("trim", (side * 0.26, 0.856, -1.15), (0.20, 0.015, 0.28))

    return b, {
        "wheel_radius": 0.36,
        "wheel_width": 0.27,
        "track_half": 0.80,
        "wheel_front_z": front_z,
        "wheel_rear_z": rear_z,
        "rim_ratio": 0.66,
        "exhaust_points": [(0.34, 0.325, 2.34), (0.50, 0.325, 2.34)],
        "headlight_points": [(-0.50, 0.665, -2.21), (0.50, 0.665, -2.21)],
        "body_half_width": 0.94,
        "length": 4.38,
        "height": 1.33,
    }


# --- vehicle: Nganya 111 Turbo ---------------------------------------------


def build_nganya(detail: int) -> tuple:
    b = MeshBuilder()
    rows = [
        (-2.62, 0.86, 0.36, 0.72),
        (-2.55, 0.96, 0.30, 1.20),
        (-2.45, 1.00, 0.27, 1.96),
        (-2.20, 1.00, 0.25, 2.02),
        (-0.70, 1.00, 0.24, 2.02),
        (1.60, 1.00, 0.24, 2.03),
        (2.20, 0.98, 0.26, 2.00),
        (2.46, 0.94, 0.28, 1.86),
        (2.56, 0.86, 0.32, 1.60),
    ]
    front_z, rear_z = -1.62, 1.72
    b.loft("paint", body_sections(rows, 0.78, [(front_z, 0.58), (rear_z, 0.58)]))
    # Raked windscreen as its own slab so the cab silhouette reads correctly.
    b.box("paint", (0.0, 1.42, -2.545), (1.94, 0.86, 0.05), (0.136, 0.0, 0.0))
    b.box("glass", (0.0, 1.45, -2.575), (1.72, 0.66, 0.06), (0.136, 0.0, 0.0))
    for side in (-1.0, 1.0):
        b.box("glass", (side * 0.995, 1.62, 0.24), (0.03, 0.40, 3.20))
        b.box("livery_white", (side * 1.0, 1.62, 0.32), (0.015, 0.02, 3.44))
        if detail <= 1:
            for index in range(5):
                b.box("paint", (side * 1.002, 1.62, -1.60 + 0.86 * index), (0.035, 0.42, 0.075))
            # Sliding door seam and handle.
            b.box("trim", (side * 1.006, 1.20, -0.72), (0.01, 0.72, 0.012))
            b.box("trim", (side * 1.006, 1.20, 0.58), (0.01, 0.72, 0.012))
            b.box("chrome", (side * 1.012, 1.16, -0.30), (0.02, 0.035, 0.16))
            b.box("trim", (side * 1.006, 1.05, 0.02), (0.012, 0.06, 3.10))
    b.box("glass", (0.0, 1.58, 2.47), (1.44, 0.50, 0.03))

    # Livery: original geometric decoration, no operator artwork.
    for side in (-1.0, 1.0):
        b.box("livery_a", (side * 1.005, 1.14, 0.30), (0.02, 0.26, 3.80))
        b.box("livery_b", (side * 1.008, 0.90, 0.40), (0.02, 0.10, 3.10))
        if detail == 0:
            for index in range(4):
                b.box(
                    "livery_white",
                    (side * 1.012, 1.14, -1.15 + 0.80 * index),
                    (0.016, 0.22, 0.14),
                    (0.62, 0.0, 0.0),
                )
            b.box("trim", (side * 1.008, 1.24, 1.02), (0.012, 0.56, 0.012))
            b.box("chrome", (side * 1.01, 0.98, 0.55), (0.02, 0.04, 0.22))
        if detail <= 1:
            mirror(b, side, 1.00, 1.40, -1.90, 1.1)

    # Front: bull bar, bumper, lamps.
    b.box("trim", (0.0, 0.44, -2.56), (1.82, 0.26, 0.16))
    for side in (-1.0, 1.0):
        b.box("chrome", (side * 0.64, 0.62, -2.60), (0.09, 0.60, 0.09))
        b.box("chrome", (side * 0.30, 0.90, -2.58), (0.07, 0.10, 0.07))
        lamp(b, (side * 0.64, 0.84, -2.49), (0.32, 0.15, 0.07))
        b.box("lamp_amber", (side * 0.64, 0.68, -2.51), (0.18, 0.045, 0.03))
    b.box("chrome", (0.0, 0.90, -2.60), (1.40, 0.08, 0.09))
    b.box("chrome", (0.0, 0.50, -2.62), (1.26, 0.07, 0.09))
    b.box("grille", (0.0, 0.62, -2.55), (0.92, 0.24, 0.05))
    # Route board carrying the route number 111.
    b.box("livery_white", (0.0, 2.05, -2.28), (0.70, 0.26, 0.34))
    b.box("grille", (0.0, 2.05, -2.45), (0.60, 0.17, 0.03))
    if detail == 0:
        for index in range(3):
            b.box("livery_white", (-0.14 + 0.14 * index, 2.05, -2.472), (0.045, 0.125, 0.012))

    # Rear.
    b.box("trim", (0.0, 0.42, 2.52), (1.82, 0.24, 0.12))
    for side in (-1.0, 1.0):
        b.box("lamp_tail", (side * 0.70, 0.86, 2.55), (0.24, 0.28, 0.05))
        b.box("lamp_amber", (side * 0.70, 1.04, 2.55), (0.20, 0.07, 0.04))
    exhaust(b, (0.55, 0.32, 2.56), 0.065, 0.14)

    # Roof furniture.
    if detail <= 1:
        for side in (-1.0, 1.0):
            b.box("trim", (side * 0.62, 2.07, 0.30), (0.06, 0.07, 3.20))
        for index in range(3):
            b.box("trim", (0.0, 2.10, -0.80 + 1.05 * index), (1.26, 0.04, 0.06))
        b.box("lamp_lens", (0.0, 2.07, -0.66), (0.48, 0.06, 0.10))
        b.box("trim", (0.0, 2.06, 1.35), (0.68, 0.10, 0.68))
        b.box("glass", (0.0, 2.12, 1.35), (0.56, 0.03, 0.56))
        b.box("chrome", (0.0, 1.97, 1.94), (0.09, 0.14, 0.09))
        b.box("livery_a", (0.0, 1.99, 1.94), (0.05, 0.18, 0.05))

    return b, {
        "wheel_radius": 0.40,
        "wheel_width": 0.28,
        "track_half": 0.86,
        "wheel_front_z": front_z,
        "wheel_rear_z": rear_z,
        "rim_ratio": 0.62,
        "exhaust_points": [(0.55, 0.32, 2.62)],
        "headlight_points": [(-0.64, 0.84, -2.54), (0.64, 0.84, -2.54)],
        "route_board_point": [0.0, 2.05, -2.47],
        "body_half_width": 1.0,
        "length": 5.16,
        "height": 2.14,
    }


# --- vehicle: Savannah V8 Cruiser ------------------------------------------


def build_safari(detail: int) -> tuple:
    b = MeshBuilder()
    rows = [
        (-2.44, 0.84, 0.36, 0.72),
        (-2.36, 0.94, 0.32, 0.86),
        (-2.14, 0.99, 0.28, 0.96),
        (-1.80, 1.01, 0.26, 1.02),
        (-1.20, 1.02, 0.24, 1.06),
        (-0.30, 1.02, 0.24, 1.08),
        (0.80, 1.02, 0.24, 1.08),
        (1.70, 1.01, 0.26, 1.04),
        (2.16, 0.98, 0.30, 0.96),
        (2.38, 0.92, 0.34, 0.86),
        (2.46, 0.82, 0.38, 0.74),
    ]
    front_z, rear_z = -1.48, 1.52
    b.loft("paint", body_sections(rows, 0.70, [(front_z, 0.60), (rear_z, 0.60)]))
    cabin = [
        (-1.12, 0.66, 1.055, 1.14),
        (-0.78, 0.86, 1.055, 1.50),
        (-0.20, 0.90, 1.055, 1.76),
        (0.90, 0.90, 1.055, 1.80),
        (1.44, 0.86, 1.06, 1.70),
        (1.84, 0.72, 1.06, 1.28),
    ]
    b.loft("glass", cabin_sections(cabin))
    roof_skin(b, cabin, min_y=1.55)
    for side in (-1.0, 1.0):
        b.box("trim", (side * 0.56, 1.800, 0.02), (0.055, 0.05, 1.00))
        b.box("paint", (side * 0.895, 1.07, 0.20), (0.05, 0.05, 2.90))
    cabin_interior(b, 0.90, -0.92, 1.28, 1.06, 1.78)

    # Chrome grille with vertical bars, round lamps, brush guard.
    b.box("grille", (0.0, 0.68, -2.42), (1.32, 0.34, 0.06))
    for index in range(7 if detail == 0 else (3 if detail == 1 else 0)):
        spacing = 0.18 if detail == 0 else 0.42
        b.box("chrome", (-0.54 + spacing * index, 0.68, -2.45), (0.03, 0.30, 0.03))
    b.box("chrome", (0.0, 0.86, -2.44), (1.26, 0.05, 0.05))
    b.box("trim", (0.0, 0.45, -2.40), (1.80, 0.24, 0.14))
    b.box("trim", (0.0, 0.31, -2.36), (1.90, 0.07, 0.30))
    for side in (-1.0, 1.0):
        b.cylinder("grille", (side * 0.70, 0.72, -2.395), 0.17, 0.07, "z", 16, caps=True)
        b.cylinder("lamp_lens", (side * 0.70, 0.72, -2.425), 0.135, 0.04, "z", 16, caps=True)
        b.box("lamp_amber", (side * 0.42, 0.60, -2.43), (0.15, 0.045, 0.03))
        b.box("chrome", (side * 0.44, 0.70, -2.50), (0.06, 0.62, 0.06))
        b.box("trim", (side * 0.995, 0.33, 0.05), (0.14, 0.07, 2.10))
        if detail <= 1:
            mirror(b, side, 0.94, 1.30, -1.00, 1.15)
        if detail == 0:
            b.box("trim", (side * 1.005, 0.62, 0.30), (0.01, 0.40, 0.012))
    b.box("chrome", (0.0, 0.98, -2.48), (1.06, 0.06, 0.07))

    # Rear.
    b.box("trim", (0.0, 0.42, 2.42), (1.84, 0.24, 0.12))
    for side in (-1.0, 1.0):
        b.box("lamp_tail", (side * 0.62, 0.88, 2.395), (0.19, 0.28, 0.04))
        b.box("lamp_tail", (side * 0.62, 1.06, 2.395), (0.14, 0.06, 0.03))
        b.box("trim", (side * 0.38, 0.22, 2.46), (0.055, 0.13, 0.09))
    b.box("lamp_tail", (0.0, 0.99, 2.405), (0.78, 0.035, 0.02))
    exhaust(b, (-0.56, 0.32, 2.48), 0.062, 0.15)
    exhaust(b, (0.56, 0.32, 2.48), 0.062, 0.15)

    if detail <= 1:
        # Roof light bar + bonnet bulge.
        b.box("trim", (0.0, 1.838, -0.90), (1.16, 0.08, 0.14))
        for side in (-1.0, 1.0):
            b.box("trim", (side * 0.42, 1.805, -0.90), (0.05, 0.04, 0.10))
        for index in range(4):
            b.box("lamp_lens", (-0.39 + 0.26 * index, 1.838, -0.965), (0.16, 0.055, 0.03))

    return b, {
        "wheel_radius": 0.40,
        "wheel_width": 0.30,
        "track_half": 0.90,
        "wheel_front_z": front_z,
        "wheel_rear_z": rear_z,
        "rim_ratio": 0.60,
        "exhaust_points": [(-0.56, 0.32, 2.54), (0.56, 0.32, 2.54)],
        "headlight_points": [(-0.70, 0.72, -2.47), (0.70, 0.72, -2.47)],
        "body_half_width": 1.02,
        "length": 4.90,
        "height": 1.90,
    }


# --- assembly ---------------------------------------------------------------

BUILDERS = {
    "rally": (build_rally, "Safari Rally GT", "Twin-turbo AWD rally coupe"),
    "nganya": (build_nganya, "Nganya 111 Turbo", "Widebody Nairobi matatu"),
    "safari": (build_safari, "Savannah V8 Cruiser", "Armoured V8 performance cruiser"),
}

# Catalogue copy shown by the garage showroom. Presentation only: it is emitted
# into data/vehicle_art.json next to the geometry metrics so the UI never
# hardcodes per-vehicle text.
CATALOGUE = {
    "rally": {
        "class_label": "RALLY SPEC",
        "description": (
            "Twin-turbo AWD coupe built for the Uhuru Highway night runs. Wide arches, "
            "splitter, rear wing and a stripped cabin."
        ),
        "paints": [
            {"name": "Factory Inferno", "hex": "#ea580c"},
            {"name": "Rallye White", "hex": "#e8edf2"},
            {"name": "Midnight", "hex": "#1b2430"},
        ],
    },
    "nganya": {
        "class_label": "MATATU CLASS",
        "description": (
            "Route 111 fourteen-seater. Bull bar, roof board and hand-cut livery: the "
            "loudest thing on Moi Avenue."
        ),
        "paints": [
            {"name": "Route 111", "hex": "#f59e0b"},
            {"name": "Teal Express", "hex": "#0e7490"},
            {"name": "Purple Reign", "hex": "#7c3aed"},
        ],
    },
    "safari": {
        "class_label": "V8 CRUISER",
        "description": (
            "Armoured V8 interceptor with brush guard, roof light bar and enough torque "
            "to move a diplomatic convoy."
        ),
        "paints": [
            {"name": "Savannah Green", "hex": "#059669"},
            {"name": "Graphite", "hex": "#374151"},
            {"name": "Ivory", "hex": "#e7e5e4"},
        ],
    },
}

LOD_BUDGET = {0: 9000, 1: 3600, 2: 2400}


def mirror_builder(source: MeshBuilder) -> MeshBuilder:
    """Left-hand wheel: mirrored in X with the winding reversed."""
    flipped = MeshBuilder()
    for material, part in source.parts.items():
        out = flipped._part(material)
        for a, b, c, normal in part.flat:
            out.flat.append(((-a[0], a[1], a[2]), (-c[0], c[1], c[2]), (-b[0], b[1], b[2]), (-normal[0], normal[1], normal[2])))
        for a, b, c in part.smooth_tris:
            out.smooth_tris.append(((-a[0], a[1], a[2]), (-c[0], c[1], c[2]), (-b[0], b[1], b[2])))
    return flipped


def write_vehicle(vehicle_id: str, detail: int) -> dict:
    builder, metrics = BUILDERS[vehicle_id][0](detail)
    wheel = MeshBuilder()
    wheel_mesh(wheel, metrics["wheel_radius"], metrics["wheel_width"], metrics["rim_ratio"], detail, "caliper")
    wheel_left = mirror_builder(wheel)

    scene = GlbScene()
    for material in materials().values():
        scene.material_index(material)

    body_node = scene.add_node("body", mesh_name=f"{vehicle_id}_body", builder=builder)
    right_mesh = scene.add_mesh(f"{vehicle_id}_wheel_right", wheel)
    left_mesh = scene.add_mesh(f"{vehicle_id}_wheel_left", wheel_left)

    radius = metrics["wheel_radius"]
    track = metrics["track_half"]
    children = []
    for name, x, z, mesh in (
        ("wheel_FL", -track, metrics["wheel_front_z"], left_mesh),
        ("wheel_FR", track, metrics["wheel_front_z"], right_mesh),
        ("wheel_RL", -track, metrics["wheel_rear_z"], left_mesh),
        ("wheel_RR", track, metrics["wheel_rear_z"], right_mesh),
    ):
        # Each wheel is its own node so the runtime pivot is the attachment
        # point; the mesh is instanced between the two wheels on each side.
        children.append(scene.add_node(name, translation=(x, radius, z), mesh=mesh))

    markers = []
    for index, point in enumerate(metrics["exhaust_points"]):
        markers.append(scene.add_node(f"exhaust_{index}", translation=tuple(point)))
    for index, point in enumerate(metrics["headlight_points"]):
        markers.append(scene.add_node(f"headlight_{index}", translation=tuple(point)))
    if "route_board_point" in metrics:
        markers.append(scene.add_node("route_board", translation=tuple(metrics["route_board_point"])))

    root = scene.add_node(
        "Vehicle",
        translation=(0.0, 0.0, 0.0),
        children=[body_node] + children + markers,
        extras={"vehicle_id": vehicle_id, "lod": detail, "units": "metres"},
    )
    scene.roots = [root]

    filename = f"{vehicle_id}_l{detail}.glb"
    path = os.path.join(OUT_DIR, filename)
    scene.write(path)
    triangles = builder.triangle_count() + wheel.triangle_count() * 4
    return {
        "lod": detail,
        "path": f"res://assets/vehicles/{filename}",
        "triangles": triangles,
        "bytes": os.path.getsize(path),
    }


def main() -> int:
    os.makedirs(OUT_DIR, exist_ok=True)
    os.makedirs(os.path.dirname(DATA_PATH), exist_ok=True)
    check = "--check" in sys.argv
    document = {
        "schema_version": 1,
        "generated_by": "Tools/AssetForge/build_vehicles.py",
        "units": "metres",
        "axis_convention": "+X right, +Y up, -Z forward (glTF); origin on the ground between the axles",
        "licence": "Original geometry authored for Broka Developers. No third-party or manufacturer model data.",
        "lod_budget": {str(k): v for k, v in LOD_BUDGET.items()},
        "vehicles": [],
    }
    problems = []
    for vehicle_id, (_, display_name, subtitle) in BUILDERS.items():
        _, metrics = BUILDERS[vehicle_id][0](0)
        models = [write_vehicle(vehicle_id, detail) for detail in (0, 1, 2)]
        for model in models:
            if model["triangles"] > LOD_BUDGET[model["lod"]]:
                problems.append(
                    f"{vehicle_id} LOD{model['lod']} is {model['triangles']} tris, over the {LOD_BUDGET[model['lod']]} budget"
                )
        catalogue = CATALOGUE.get(vehicle_id, {})
        document["vehicles"].append({
            "id": vehicle_id,
            "display_name": display_name,
            "subtitle": subtitle,
            "class_label": catalogue.get("class_label", "STREET"),
            "description": catalogue.get("description", subtitle),
            "paints": catalogue.get("paints", []),
            "models": models,
            "wheel_radius": metrics["wheel_radius"],
            "wheel_width": metrics["wheel_width"],
            "track_half": metrics["track_half"],
            "wheel_front_z": metrics["wheel_front_z"],
            "wheel_rear_z": metrics["wheel_rear_z"],
            "body_half_width": metrics["body_half_width"],
            "length": metrics["length"],
            "height": metrics["height"],
            "wheel_nodes": ["wheel_FL", "wheel_FR", "wheel_RL", "wheel_RR"],
            "exhaust_points": [list(p) for p in metrics["exhaust_points"]],
            "headlight_points": [list(p) for p in metrics["headlight_points"]],
            "route_board_point": metrics.get("route_board_point"),
            "paint_material": "paint",
            "accent_material": "paint_accent",
            "glass_material": "glass",
            "tail_light_material": "lamp_tail",
        })

    text = json.dumps(document, indent=2, sort_keys=False) + "\n"
    if check:
        existing = ""
        if os.path.exists(DATA_PATH):
            with open(DATA_PATH, "r", encoding="utf-8") as handle:
                existing = handle.read()
        if existing != text:
            problems.append("data/vehicle_art.json is stale; re-run build_vehicles.py")
    else:
        with open(DATA_PATH, "w", encoding="utf-8") as handle:
            handle.write(text)

    total_bytes = sum(m["bytes"] for v in document["vehicles"] for m in v["models"])
    for vehicle in document["vehicles"]:
        lods = ", ".join(f"L{m['lod']} {m['triangles']} tris / {m['bytes'] // 1024} KiB" for m in vehicle["models"])
        print(f"{vehicle['id']:8s} {lods}")
    print(f"total vehicle assets: {total_bytes / 1024.0:.1f} KiB")
    if problems:
        for problem in problems:
            print(f"ERROR {problem}", file=sys.stderr)
        return 1
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
