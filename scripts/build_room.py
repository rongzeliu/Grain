"""Build Grain's room shell (walls, window, shelves, coaster, anchors) and export it for SceneKit.

Run from the repository root:
    /Applications/Blender.app/Contents/MacOS/Blender --background --python scripts/build_room.py
    ... --python scripts/build_room.py -- --skip-bake   # lighting check only: live-lit preview, no bake/export

Writes two baked USDZ files (Y-up, centimeters, matching the SceneKit scene): Grain/room_shell.usdz (walls,
window, shelves, coaster, anchors) and Grain/desk.usdz (the table), plus scripts/room_shell.blend, baked
lighting maps in scripts/textures/baked/, and a Desk + Shelf preview at scripts/preview/room_preview.png.

Lighting is baked with Cycles: every static mesh gets a Smart UV Project layout ("BakeUV"), a COMBINED bake
(diffuse direct + indirect; glossy is left out because it depends on the viewer), an albedo bake that guides
OpenImageDenoise, and is then exported with an unlit material (black base, baked map as emission) so SceneKit
shows the Cycles lighting as is. The window is a double casement: an outer frame, two sashes meeting in the middle,
and horizontal muntins. The winter backdrop is not baked: it stays an emissive plane mapped straight to
a softly blurred copy of BACKDROP_SOURCE (made on first run) so the view can be swapped. In the sashes sit a faint,
uniform glass pane (WindowGlass, which the app tints per season) and, just in front of it, the winter frost in
the panes' corners (WindowFrost); both let the window light through. The table (Object_41 from scripts/assets/scene.blend) is
scaled to 140 cm wide, its top flush at Z = 0 and its back edge against the back wall, and baked with the room
so it catches the window light and the coaster's contact shadow.

Units: 1 Blender unit = 1 cm. Blender is Z-up; the desk surface is Z = 0 (the desk itself is a separate
model at Z <= 0). The export converts to SceneKit's Y-up, so Blender (x, y, z) becomes SceneKit (x, z, -y):
+Y in Blender points away from the viewer, into the back wall.

Wall positions name each wall's room-facing surface: the back wall's front face is at Y = 32.5 and the
right wall's inner face is at X = 70, each 5 cm thick going outward. This keeps the 16 cm shelves centered
on the Y = 24 slots and the window backdrop (Y = 38) just behind the wall.

Surfaces use Poly Haven sets in scripts/textures/<name>_4k.blend/textures/ (diffuse, roughness, OpenGL normal):
beige_wall_001 (tinted a warm off-white, with baked AO) for the walls, oak_veneer_04 tinted walnut-oak for every
wooden surface (desk, shelves, brackets and window), and chinese_cedar_bark for the coaster's rim. The coaster's top is wood_slice.png from the app's ProceduralTextures.
These materials only feed the bake, so any node setup works; the export carries the baked maps.
"""

import glob
import math
import os
import shutil
import sys
import tempfile
import time
import warnings

import bmesh
import bpy
import numpy as np
from mathutils import Vector

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
TEXTURES = os.path.join(ROOT, "scripts", "textures")
USDZ_PATH = os.path.join(ROOT, "Grain", "room_shell.usdz")
BLEND_PATH = os.path.join(ROOT, "scripts", "room_shell.blend")

# --- Layout (cm, Blender axes) -------------------------------------------------------------------------

BACK_WALL_FACE_Y = 32.5
WALL_THICKNESS = 5.0
WALL_HEIGHT = 120.0
WALL_CENTER_Z = 40.0
BACK_WALL_WIDTH = 160.0
RIGHT_WALL_FACE_X = 70.0
RIGHT_WALL_DEPTH = 100.0

WINDOW_CENTER = (-22.0, 41.0)  # (x, z)
WINDOW_WIDTH = 60.0   # a tall double casement: x -52...8, clear of the shelves (x >= 14)
WINDOW_HEIGHT = 70.0  # z 6...76, its sill just above the desk
FRAME_WIDTH = 3.5
SASH_WIDTH = 2.6      # each casement's own frame; the two meet in the middle as the center split
MUNTIN_WIDTH = 1.3
PANE_ROWS = 3         # lites per sash, divided by horizontal muntins
BACKDROP_Y = 38.0

# L-shaped shelves wrapping the back-right corner. Back wing: X 14...70, Y 16.5...32.5.
# Right wing: X 54...70, Y 16.5 forward to -28 (sharing the back wing's front edge, so one solid plank).
SHELF_BACK_X = (14.0, 70.0)
SHELF_RIGHT_Y_END = -28.0
SHELF_DEPTH = 16.0
SHELF_THICKNESS = 2.0
SHELF_ZS = (28.0, 50.0)
SHELF_BACK_BRACKETS_X = (20.0, 46.0)
SHELF_RIGHT_BRACKETS_Y = (6.0, -19.0)

COASTER_RADIUS = 11.0
COASTER_DEPTH = 1.5
COASTER_CENTER = (0.0, -2.0, 0.75)

WOOD_BEVEL = 0.3
FRAME_BEVEL = 0.25

# Lighting (Cycles). Cycles falls off with distance in Blender units, which are centimeters here,
# so area-light powers are large.
# A broad, soft window light (a 42 cm source, about the size of the sky seen through the window) so the desk
# reads its grain everywhere instead of showing a blown-out pool.
WINDOW_LIGHT = dict(color=0xB8D4FF, location=(-35.0, 75.0, 80.0), target=(0.0, -2.0, 0.0), size=42.0, energy=460_000.0)
WARM_LIGHT = dict(color=0xFFCC88, location=(55.0, -45.0, 80.0), target=(20.0, 10.0, 20.0), size=35.0, energy=45_000.0)
WORLD_COLOR = 0x9A8E82
WORLD_STRENGTH = 0.24

BAKE_SAMPLES = 64
ALBEDO_SAMPLES = 4
BAKE_SIZES = {"BackWall": 2048, "RightWall": 2048, "Desk": 2048}  # everything else: 1024
BAKE_SIZE = 1024
BAKED = os.path.join(TEXTURES, "baked")
DESK_USDZ_PATH = os.path.join(ROOT, "Grain", "desk.usdz")

# Swap BACKDROP_SOURCE to change the view. The script writes a softly blurred copy (BACKDROP_IMAGE, a gentle
# outdoor depth of field) and maps that straight onto the emissive backdrop; it is never baked.
BACKDROP_SOURCE = "winter_scene.jpeg"
BACKDROP_IMAGE = "winter_backdrop_soft.jpg"
BACKDROP_BLUR_SIGMA = 3.0  # pixels on the 2048 px source
# Framing: the square of the image (centre u, v and size, as fractions) seen through the window's clear
# opening from the desk. Chosen so the whole tree, star to snowy base, sits inside the panes.
BACKDROP_CROP = (0.45, 0.50, 0.95)

# Poly Haven sets and how many cm one texture repeat covers.
WALL = ("beige_wall_001", 150.0)
OAK_VENEER = ("oak_veneer_04", 90.0)
BARK = ("chinese_cedar_bark", 25.0)
# Calm warm off-white plaster: less yellow than before (the app adds its own warm wash on top).
WALL_TINT = 0xEFEBE5
WALL_AO_DISTANCE = 7.0  # cm: crisp contact shadow in the corner, under the shelves and round the brackets
# One wood everywhere (desk, shelves, brackets, window): oak veneer tinted to a medium warm walnut-oak.
WOOD_TINT = 0xAE8057

TABLE_BLEND = os.path.join(ROOT, "scripts", "assets", "scene.blend")
TABLE_OBJECT = "Object_41"
TABLE_WIDTH = 140.0
DESK_GRAIN_REPEAT = 100.0  # cm of tabletop per oak texture repeat
PREVIEW_PATH = os.path.join(ROOT, "scripts", "preview", "room_preview.png")

# The app's Desk and Shelf framings, converted from SceneKit (x, y, z) to Blender (x, -z, y).
CAMERAS = {
    "Cam_Desk": ((0.0, -62.0, 24.0), (0.0, 10.0, 18.0)),
    "Cam_Shelf": ((5.0, -48.0, 36.0), (48.0, 12.0, 36.0)),
}
CAMERA_FOV = 52.0  # vertical, degrees
PREVIEW_SIZE = (1100, 760)


# --- Scene setup ---------------------------------------------------------------------------------------

def reset_scene():
    bpy.ops.wm.read_factory_settings(use_empty=True)
    scene = bpy.context.scene
    scene.unit_settings.system = "METRIC"
    scene.unit_settings.length_unit = "CENTIMETERS"
    scene.unit_settings.scale_length = 0.01
    return scene


def collection(name):
    col = bpy.data.collections.new(name)
    bpy.context.scene.collection.children.link(col)
    return col


# --- Textures ------------------------------------------------------------------------------------------

def load_rgba(path):
    image = bpy.data.images.load(path)
    w, h = image.size
    pixels = np.empty(w * h * 4, dtype=np.float32)
    image.pixels.foreach_get(pixels)
    bpy.data.images.remove(image)
    return pixels.reshape(h, w, 4)[::-1].copy()


# --- Materials -----------------------------------------------------------------------------------------

def srgb_to_linear(hex_color):
    def channel(c):
        c /= 255.0
        return c / 12.92 if c <= 0.04045 else ((c + 0.055) / 1.055) ** 2.4
    return tuple(channel(float((hex_color >> s) & 0xFF)) for s in (16, 8, 0)) + (1.0,)


def principled(name, roughness):
    mat = bpy.data.materials.new(name)
    if mat.node_tree is None:  # Blender < 5 creates materials without a node tree
        mat.use_nodes = True
    bsdf = mat.node_tree.nodes["Principled BSDF"]
    bsdf.inputs["Roughness"].default_value = roughness
    bsdf.inputs["Metallic"].default_value = 0.0
    bsdf.inputs["Specular IOR Level"].default_value = 0.35  # soft, chalky highlight
    return mat, bsdf


def image_node(mat, filename, non_color=False):
    node = mat.node_tree.nodes.new("ShaderNodeTexImage")
    node.image = bpy.data.images.load(os.path.join(TEXTURES, filename), check_existing=True)
    if non_color:
        node.image.colorspace_settings.name = "Non-Color"
    # Always read the authored "UVMap": the bake layout ("BakeUV") becomes the active layer later.
    uv = mat.node_tree.nodes.new("ShaderNodeUVMap")
    uv.uv_map = "UVMap"
    mat.node_tree.links.new(uv.outputs["UV"], node.inputs["Vector"])
    return node


def textured_material(name, filename, roughness):
    mat, bsdf = principled(name, roughness)
    tex = image_node(mat, filename)
    mat.node_tree.links.new(tex.outputs["Color"], bsdf.inputs["Base Color"])
    return mat


def poly_haven_material(name, texture_set, tint=None, normal_strength=1.0, ao_distance=None):
    """Diffuse + roughness + OpenGL normal from a Poly Haven folder, read through the authored "UVMap".

    tint (sRGB hex) recolors the diffuse while keeping its variation: diffuse / mean(diffuse) * tint.
    """
    folder = os.path.join(TEXTURES, f"{texture_set}_4k.blend", "textures")
    mat, bsdf = principled(name, 0.85)
    nodes, links = mat.node_tree.nodes, mat.node_tree.links
    diffuse = image_node(mat, os.path.join(folder, f"{texture_set}_diff_4k.jpg"))
    color = diffuse.outputs["Color"]
    if tint is not None:
        multiply = nodes.new("ShaderNodeMix")
        multiply.data_type = "RGBA"
        multiply.blend_type = "MULTIPLY"
        multiply.inputs["Factor"].default_value = 1.0
        mean = mean_linear_color(diffuse.image)
        target = srgb_to_linear(tint)
        multiply.inputs["B"].default_value = tuple(target[i] / max(mean[i], 1e-3) for i in range(3)) + (1.0,)
        links.new(color, multiply.inputs["A"])
        color = multiply.outputs["Result"]
    if ao_distance is not None:  # darken creases into the albedo, so the bake keeps crisp contact shadows
        ao = nodes.new("ShaderNodeAmbientOcclusion")
        ao.samples = 24
        ao.inputs["Distance"].default_value = ao_distance
        links.new(color, ao.inputs["Color"])
        color = ao.outputs["Color"]
    links.new(color, bsdf.inputs["Base Color"])

    rough_path = next(iter(sorted(glob.glob(os.path.join(folder, f"{texture_set}_rough_4k.*")))), None)
    if rough_path is None:
        raise FileNotFoundError(f"No roughness map in {folder}")
    rough = image_node(mat, rough_path, non_color=True)
    clamp = nodes.new("ShaderNodeMapRange")  # keep every surface matte: roughness 0.80...0.95
    clamp.inputs["To Min"].default_value = 0.80
    clamp.inputs["To Max"].default_value = 0.95
    links.new(rough.outputs["Color"], clamp.inputs["Value"])
    links.new(clamp.outputs["Result"], bsdf.inputs["Roughness"])

    normal_tex = image_node(mat, os.path.join(folder, f"{texture_set}_nor_gl_4k.exr"), non_color=True)
    normal_map = nodes.new("ShaderNodeNormalMap")
    normal_map.uv_map = "UVMap"
    normal_map.inputs["Strength"].default_value = normal_strength
    links.new(normal_tex.outputs["Color"], normal_map.inputs["Color"])
    links.new(normal_map.outputs["Normal"], bsdf.inputs["Normal"])
    return mat


def mean_linear_color(image):
    """Average linear (scene-referred) color of an image, from a small copy."""
    small = image.copy()
    small.scale(32, 32)
    pixels = np.empty(32 * 32 * 4, dtype=np.float32)
    small.pixels.foreach_get(pixels)
    bpy.data.images.remove(small)
    rgb = pixels.reshape(-1, 4)[:, :3]
    if not image.is_float:  # 8-bit images report their stored sRGB values, not linear ones
        rgb = np.where(rgb <= 0.04045, rgb / 12.92, ((rgb + 0.055) / 1.055) ** 2.4)
    return rgb.mean(axis=0)


def make_materials():
    mats = {
        # Barely-there normals so the walls read as smooth matte drywall, not stucco. The beige map is a
        # dark taupe on its own (#9D8C78), so it is tinted up to the room's cream, keeping its variation.
        "plaster": poly_haven_material("Wall", WALL[0], tint=WALL_TINT, normal_strength=0.2, ao_distance=WALL_AO_DISTANCE),
        "oak": poly_haven_material("Wood", OAK_VENEER[0], tint=WOOD_TINT, normal_strength=0.6),
        "bark": poly_haven_material("CedarBark", BARK[0]),
        "slice": textured_material("WoodSlice", "wood_slice.png", 0.85),
    }

    # The winter view: emissive so it reads as daylight, not a lit poster. Base color matches so it
    # still looks right in viewers that drop emission. Its texture reads the plane's own UVs.
    backdrop, bsdf = principled("WinterBackdrop", 1.0)
    tex = backdrop.node_tree.nodes.new("ShaderNodeTexImage")
    tex.image = bpy.data.images.load(os.path.join(TEXTURES, BACKDROP_IMAGE), check_existing=True)
    tex.extension = "EXTEND"  # the plane reaches past the photo's edges, out of sight of the desk
    backdrop.node_tree.links.new(tex.outputs["Color"], bsdf.inputs["Base Color"])
    backdrop.node_tree.links.new(tex.outputs["Color"], bsdf.inputs["Emission Color"])
    bsdf.inputs["Emission Strength"].default_value = 1.0
    bsdf.inputs["Specular IOR Level"].default_value = 0.0
    mats["backdrop"] = backdrop
    mats["frost"] = frost_material()
    mats["pane"] = pane_material()
    return mats


def pane_material():
    """The glass itself: a faint, even sheet (alpha 0.08) the app recolors per season. Exported unbaked."""
    mat, bsdf = principled("WindowPane", 0.1)
    bsdf.inputs["Base Color"].default_value = (0.94, 0.96, 1.0, 1.0)
    bsdf.inputs["Alpha"].default_value = 0.08
    bsdf.inputs["Specular IOR Level"].default_value = 0.0
    mat.surface_render_method = "BLENDED"
    return mat


def frost_material():
    """Window glass: clear where the mask is empty, soft backlit frost in the corners.

    The clear parts are true transparency, so the window light's shadow rays pass straight through and only
    the frost dims it a little. Exported as a cutout (opacity from the mask) rather than baked.
    """
    mat, bsdf = principled("FrostedGlass", 1.0)
    tex = mat.node_tree.nodes.new("ShaderNodeTexImage")
    tex.image = bpy.data.images.load(os.path.join(TEXTURES, "frost_mask.png"), check_existing=True)
    tex.image.alpha_mode = "STRAIGHT"
    tex.extension = "EXTEND"
    links = mat.node_tree.links
    links.new(tex.outputs["Color"], bsdf.inputs["Base Color"])
    links.new(tex.outputs["Alpha"], bsdf.inputs["Alpha"])
    # Lit from behind by the snowy daylight, so it glows softly rather than going grey.
    links.new(tex.outputs["Color"], bsdf.inputs["Emission Color"])
    bsdf.inputs["Emission Strength"].default_value = 0.55
    bsdf.inputs["Specular IOR Level"].default_value = 0.0
    mat.surface_render_method = "BLENDED"
    return mat


# --- Generated images ----------------------------------------------------------------------------------

def gaussian_blur(rgb, sigma):
    """Separable Gaussian blur with reflected edges; rgb is (h, w, c)."""
    radius = max(1, int(round(sigma * 3)))
    x = np.arange(-radius, radius + 1)
    kernel = np.exp(-(x ** 2) / (2 * sigma ** 2))
    kernel /= kernel.sum()
    for axis in (0, 1):
        pad = [(0, 0)] * rgb.ndim
        pad[axis] = (radius, radius)
        padded = np.pad(rgb, pad, mode="reflect")
        out = np.zeros_like(rgb)
        n = rgb.shape[axis]
        for offset, weight in zip(range(2 * radius + 1), kernel):
            out += weight * np.take(padded, range(offset, offset + n), axis=axis)
        rgb = out
    return rgb


def write_image(path, rgba, file_format="PNG", quality=92):
    """rgba: float (h, w, 4), row 0 at the top, values in the file's own encoding."""
    h, w, _ = rgba.shape
    image = bpy.data.images.new(os.path.basename(path), width=w, height=h, alpha=True)
    image.colorspace_settings.name = "Non-Color"  # write the values as given
    image.pixels.foreach_set(np.ascontiguousarray(rgba[::-1]).ravel().astype(np.float32))
    image.filepath_raw = path
    image.file_format = file_format
    if file_format == "JPEG":
        bpy.context.scene.render.image_settings.quality = quality
    image.save(quality=quality) if file_format == "JPEG" else image.save()
    bpy.data.images.remove(image)


def make_backdrop_image():
    """Softly blurred copy of the window photo, rebuilt when the source is newer."""
    source = os.path.join(TEXTURES, BACKDROP_SOURCE)
    target = os.path.join(TEXTURES, BACKDROP_IMAGE)
    if os.path.exists(target) and os.path.getmtime(target) >= os.path.getmtime(source):
        return
    image = bpy.data.images.load(source)
    image.colorspace_settings.name = "Non-Color"  # blur the stored sRGB values directly; close enough for a soft blur
    w, h = image.size
    pixels = np.empty(w * h * 4, dtype=np.float32)
    image.pixels.foreach_get(pixels)
    bpy.data.images.remove(image)
    rgba = pixels.reshape(h, w, 4)[::-1].copy()
    rgba[..., :3] = gaussian_blur(rgba[..., :3], BACKDROP_BLUR_SIGMA)
    rgba[..., 3] = 1.0
    write_image(target, rgba, "JPEG")
    print(f"[build_room] wrote {target}")


def pane_size():
    """Clear size (width, height) of one lite: the opening minus the frame, split into two sashes of PANE_ROWS."""
    sash = (WINDOW_WIDTH - 2 * FRAME_WIDTH) / 2
    glass_h = WINDOW_HEIGHT - 2 * FRAME_WIDTH - 2 * SASH_WIDTH
    return sash - 2 * SASH_WIDTH, (glass_h - (PANE_ROWS - 1) * MUNTIN_WIDTH) / PANE_ROWS


def make_frost_mask():
    """White frost with soft, crystalline edges gathered in a pane's corners, heavier at the bottom where
    snow settles. Alpha carries the frost; the pane's centre stays clear. Sized to the panes' shape."""
    pw, ph = pane_size()
    w, h = 640, int(round(640 * ph / pw))
    rng = np.random.default_rng(7)
    v, u = np.mgrid[0:h, 0:w].astype(np.float32)
    u /= w - 1
    v = 1.0 - v / (h - 1)  # 0 at the bottom edge
    aspect = w / h
    frost = np.zeros((h, w), np.float32)
    for cu, cv, radius in ((0, 0, 0.46), (1, 0, 0.46), (0, 1, 0.30), (1, 1, 0.30)):
        d = np.sqrt(((u - cu) * aspect) ** 2 + (v - cv) ** 2)
        frost = np.maximum(frost, np.exp(-(d / radius) ** 2))
    frost = np.maximum(frost, 0.70 * np.exp(-v / 0.08))  # a drift along the bottom of each pane
    frost = np.maximum(frost, 0.45 * np.exp(-np.minimum(u, 1 - u) * aspect / 0.045))  # creeping up the sides
    frost = np.maximum(frost, 0.40 * np.exp(-(1 - v) / 0.05))  # a hint along the top

    def noise(scale):
        field = rng.random((h // scale + 2, w // scale + 2)).astype(np.float32)
        field = np.kron(field, np.ones((scale, scale), np.float32))[:h, :w]
        return gaussian_blur(field[..., None], scale * 0.6)[..., 0]
    grain = 0.45 * noise(32) + 0.30 * noise(10) + 0.25 * noise(3)
    edge = frost + 0.55 * (grain - 0.5)
    alpha = np.clip((edge - 0.32) / (0.88 - 0.32), 0, 1)  # wide ramp: feathered, not a hard-edged blob
    alpha = alpha * alpha * (3 - 2 * alpha) * 0.9  # smoothstep; never fully opaque

    rgba = np.empty((h, w, 4), np.float32)
    rgba[..., 0], rgba[..., 1], rgba[..., 2] = 0.95, 0.97, 1.0
    rgba[..., :3] -= 0.05 * (1 - grain[..., None])  # faint crystal texture
    rgba[..., 3] = alpha
    write_image(os.path.join(TEXTURES, "frost_mask.png"), rgba)


# --- Geometry helpers ----------------------------------------------------------------------------------

def link(obj, col):
    for c in obj.users_collection:
        c.objects.unlink(obj)
    col.objects.link(obj)


def box(name, size, center, mat, col, bevel=None, grain_axis=0, uv_scale=60.0):
    """Axis-aligned box with world-scaled box-projected UVs (grain runs along grain_axis)."""
    mesh = bpy.data.meshes.new(name)
    bm = bmesh.new()
    bmesh.ops.create_cube(bm, size=1.0)
    bmesh.ops.scale(bm, vec=Vector(size), verts=bm.verts)
    bm.to_mesh(mesh)
    bm.free()
    obj = bpy.data.objects.new(name, mesh)
    obj.location = center
    col.objects.link(obj)
    mesh.materials.append(mat)
    box_project_uvs(obj, uv_scale, grain_axis)
    if bevel:
        add_bevel(obj, bevel)
    return obj


def box_project_uvs(obj, scale, grain_axis=0):
    """World-space box projection, `scale` cm per texture repeat, keeping wood grain along grain_axis.

    grain_axis is an axis index, or a function of the face's world center returning one.
    """
    mesh = obj.data
    uv_layer = mesh.uv_layers.get("UVMap") or mesh.uv_layers.new(name="UVMap")
    origin = obj.matrix_world
    for poly in mesh.polygons:
        n = poly.normal
        dominant = max(range(3), key=lambda i: abs(n[i]))
        plane = [i for i in range(3) if i != dominant]
        axis = grain_axis(origin @ poly.center) if callable(grain_axis) else grain_axis
        if axis in plane:
            plane = [axis] + [i for i in plane if i != axis]
        for loop_index in poly.loop_indices:
            co = origin @ mesh.vertices[mesh.loops[loop_index].vertex_index].co
            uv_layer.data[loop_index].uv = (co[plane[0]] / scale, co[plane[1]] / scale)


def add_bevel(obj, width, segments=3):
    mod = obj.modifiers.new("Bevel", "BEVEL")
    mod.width = width
    mod.segments = segments
    mod.limit_method = "ANGLE"
    mod.angle_limit = math.radians(40)
    mod.miter_outer = "MITER_ARC"
    mod.harden_normals = False
    return mod


def auto_smooth(obj, angle=40):
    """Smooth shading with sharp edges past `angle` (Blender's Shade Auto Smooth, as a modifier after the bevel)."""
    bpy.ops.object.select_all(action="DESELECT")
    bpy.context.view_layer.objects.active = obj
    obj.select_set(True)
    try:
        bpy.ops.object.shade_auto_smooth(angle=math.radians(angle))
    except (RuntimeError, TypeError) as error:
        # Fall back to marking sharp edges directly if the Smooth by Angle asset is unavailable.
        print(f"[build_room] shade_auto_smooth unavailable on {obj.name} ({error}); using set_sharp_from_angle")
        obj.data.shade_smooth()
        obj.data.set_sharp_from_angle(angle=math.radians(angle))


def join(name, parts):
    bpy.ops.object.select_all(action="DESELECT")
    for part in parts:
        part.select_set(True)
    bpy.context.view_layer.objects.active = parts[0]
    bpy.ops.object.join()
    obj = bpy.context.view_layer.objects.active
    obj.name = name
    obj.data.name = name
    return obj


def anchor(name, location, col):
    empty = bpy.data.objects.new(name, None)
    empty.empty_display_type = "ARROWS"
    empty.empty_display_size = 3.0
    empty.location = location
    col.objects.link(empty)
    return empty


# --- Room parts ----------------------------------------------------------------------------------------

def build_walls(mats):
    col = collection("Walls")
    right_x = RIGHT_WALL_FACE_X + WALL_THICKNESS
    left_x = right_x - BACK_WALL_WIDTH
    back = box("BackWall", (BACK_WALL_WIDTH, WALL_THICKNESS, WALL_HEIGHT),
               ((left_x + right_x) / 2, BACK_WALL_FACE_Y + WALL_THICKNESS / 2, WALL_CENTER_Z),
               mats["plaster"], col, uv_scale=WALL[1])

    # Window opening: a boolean cutter, kept live (hidden) so the opening can be moved in Blender.
    cutter = box("WindowCutter", (WINDOW_WIDTH, WALL_THICKNESS * 3, WINDOW_HEIGHT),
                 (WINDOW_CENTER[0], BACK_WALL_FACE_Y + WALL_THICKNESS / 2, WINDOW_CENTER[1]),
                 mats["plaster"], col, uv_scale=WALL[1])
    cutter.display_type = "WIRE"
    cutter.hide_render = True
    cutter.hide_set(True)
    boolean = back.modifiers.new("WindowOpening", "BOOLEAN")
    boolean.operation = "DIFFERENCE"
    boolean.object = cutter
    boolean.solver = "EXACT"

    front_y = BACK_WALL_FACE_Y + WALL_THICKNESS  # back face of the back wall, where the right wall starts
    box("RightWall", (WALL_THICKNESS, RIGHT_WALL_DEPTH, WALL_HEIGHT),
        (RIGHT_WALL_FACE_X + WALL_THICKNESS / 2, front_y - RIGHT_WALL_DEPTH / 2, WALL_CENTER_Z),
        mats["plaster"], col, uv_scale=WALL[1])
    return col, cutter


def build_window(mats):
    """A tall double casement: an outer frame, two sashes side by side (their meeting stiles form the center
    split), PANE_ROWS lites per sash divided by slim muntins, the glass and frost, a sill and the backdrop."""
    col = collection("Window")
    cx, cz = WINDOW_CENTER
    hw, hh = WINDOW_WIDTH / 2, WINDOW_HEIGHT / 2
    fw = FRAME_WIDTH
    frame_d = 4.5
    frame_y = BACK_WALL_FACE_Y + WALL_THICKNESS / 2  # casement sits mid-reveal
    wood, repeat = mats["oak"], OAK_VENEER[1]

    parts = [
        box("Frame_Top", (WINDOW_WIDTH, frame_d, fw), (cx, frame_y, cz + hh - fw / 2), wood, col, grain_axis=0, uv_scale=repeat),
        box("Frame_Bottom", (WINDOW_WIDTH, frame_d, fw), (cx, frame_y, cz - hh + fw / 2), wood, col, grain_axis=0, uv_scale=repeat),
        box("Frame_Left", (fw, frame_d, WINDOW_HEIGHT - 2 * fw), (cx - hw + fw / 2, frame_y, cz), wood, col, grain_axis=2, uv_scale=repeat),
        box("Frame_Right", (fw, frame_d, WINDOW_HEIGHT - 2 * fw), (cx + hw - fw / 2, frame_y, cz), wood, col, grain_axis=2, uv_scale=repeat),
    ]
    frame = join("WindowFrame", parts)
    add_bevel(frame, FRAME_BEVEL)
    auto_smooth(frame)

    # The two sashes, slightly proud of the frame's center so their edges catch light, and their muntins.
    inner_w, inner_h = WINDOW_WIDTH - 2 * fw, WINDOW_HEIGHT - 2 * fw
    sash_w, sash_d = SASH_WIDTH, 3.2
    sash_y = frame_y - 0.3
    muntin_d = 1.8
    pane_w, pane_h = pane_size()
    sash_parts, lites = [], []
    for index, x0 in enumerate((cx - inner_w / 2, cx)):
        x1 = x0 + inner_w / 2
        sx = (x0 + x1) / 2
        z0, z1 = cz - inner_h / 2, cz + inner_h / 2
        tag = f"Sash{index}"
        sash_parts += [
            box(tag + "_Top", (inner_w / 2, sash_d, sash_w), (sx, sash_y, z1 - sash_w / 2), wood, col, grain_axis=0, uv_scale=repeat),
            box(tag + "_Bottom", (inner_w / 2, sash_d, sash_w), (sx, sash_y, z0 + sash_w / 2), wood, col, grain_axis=0, uv_scale=repeat),
            box(tag + "_Left", (sash_w, sash_d, inner_h - 2 * sash_w), (x0 + sash_w / 2, sash_y, (z0 + z1) / 2), wood, col, grain_axis=2, uv_scale=repeat),
            box(tag + "_Right", (sash_w, sash_d, inner_h - 2 * sash_w), (x1 - sash_w / 2, sash_y, (z0 + z1) / 2), wood, col, grain_axis=2, uv_scale=repeat),
        ]
        gx0, gx1 = x0 + sash_w, x1 - sash_w
        gz = z0 + sash_w
        for row in range(PANE_ROWS):
            lites.append((gx0, gx1, gz, gz + pane_h))
            gz += pane_h
            if row < PANE_ROWS - 1:
                sash_parts.append(box(f"{tag}_Muntin{row}", (gx1 - gx0, muntin_d, MUNTIN_WIDTH), (sx, sash_y, gz + MUNTIN_WIDTH / 2),
                                      wood, col, grain_axis=0, uv_scale=repeat))
                gz += MUNTIN_WIDTH
    grid = join("WindowMullions", sash_parts)
    add_bevel(grid, 0.2, segments=2)
    auto_smooth(grid)

    def panes(name, y, material, overlap):
        """One quad per lite at depth y (0...1 UVs per lite), joined into a single mesh."""
        quads = []
        for i, (x0, x1, z0, z1) in enumerate(lites):
            x0, x1, z0, z1 = x0 - overlap, x1 + overlap, z0 - overlap, z1 + overlap
            mesh = bpy.data.meshes.new(f"{name}_{i}")
            mesh.from_pydata([(x0, y, z0), (x1, y, z0), (x1, y, z1), (x0, y, z1)], [], [(0, 1, 2, 3)])
            layer = mesh.uv_layers.new(name="UVMap")
            for loop, coord in zip(layer.data, [(0, 0), (1, 0), (1, 1), (0, 1)]):
                loop.uv = coord
            mesh.materials.append(material)
            obj = bpy.data.objects.new(f"{name}_{i}", mesh)
            col.objects.link(obj)
            quads.append(obj)
        joined = join(name, quads)
        joined.data.name = name
        return joined

    # Glass at the sash's center plane, tucked under the wood so no light leaks round its edges. The frost
    # floats 0.35 cm in front of it (still inside the muntins' depth): separate planes, no z-fighting.
    panes("WindowGlass", sash_y, mats["pane"], overlap=0.3)
    panes("WindowFrost", sash_y - 0.35, mats["frost"], overlap=0.0)

    # Sill: protrudes into the room, its top flush with the bottom of the opening.
    sill_depth = 7.5
    sill_back_y = BACK_WALL_FACE_Y + WALL_THICKNESS / 2 + frame_d / 2
    sill = box("WindowSill", (WINDOW_WIDTH + 8, sill_depth, 2.0),
               (cx, sill_back_y - sill_depth / 2, cz - hh - 1.0), wood, col, grain_axis=0, uv_scale=repeat)
    add_bevel(sill, WOOD_BEVEL)
    auto_smooth(sill)

    # Backdrop: a flat plane facing the room, with 0...1 UVs so any picture can be swapped in.
    width, height = WINDOW_WIDTH * 1.7, WINDOW_HEIGHT * 1.35
    mesh = bpy.data.meshes.new("WinterBackdrop")
    verts = [(-width / 2, 0, -height / 2), (width / 2, 0, -height / 2), (width / 2, 0, height / 2), (-width / 2, 0, height / 2)]
    mesh.from_pydata(verts, [], [(0, 1, 2, 3)])  # counter-clockwise seen from -Y: normal faces the room
    uv = mesh.uv_layers.new(name="UVMap")
    # Map the crop square onto what the desk sees through the clear opening. The plane is slightly behind the
    # opening, so the view through it covers a little more of the plane than the opening itself.
    uc, vc, crop = BACKDROP_CROP
    eye_y = CAMERAS["Cam_Desk"][0][1]
    clear = WINDOW_HEIGHT - 2 * fw  # the crop square spans the clear height (the taller side)
    seen = clear * (BACKDROP_Y - eye_y) / (frame_y - eye_y)
    for loop, (x, _, z) in zip(uv.data, verts):
        loop.uv = (uc + x / seen * crop, vc + z / seen * crop)
    mesh.materials.append(mats["backdrop"])
    backdrop = bpy.data.objects.new("WinterBackdrop", mesh)
    backdrop.location = (cx, BACKDROP_Y, cz)
    col.objects.link(backdrop)
    return col


def l_plank(name, z, mat, col):
    """One solid L-shaped plank: two top faces sharing an edge, extruded, so the wings never overlap."""
    x0, x2 = SHELF_BACK_X
    x1 = x2 - SHELF_DEPTH
    y_wall = BACK_WALL_FACE_Y
    y_front = y_wall - SHELF_DEPTH
    y_end = SHELF_RIGHT_Y_END
    bottom = z - SHELF_THICKNESS / 2

    mesh = bpy.data.meshes.new(name)
    bm = bmesh.new()
    v = {key: bm.verts.new((x, y, bottom)) for key, (x, y) in {
        "a": (x0, y_front), "b": (x1, y_front), "c": (x1, y_wall), "d": (x0, y_wall),
        "e": (x1, y_end), "f": (x2, y_end), "g": (x2, y_wall)}.items()}
    bm.faces.new([v["a"], v["b"], v["c"], v["d"]])            # back wing, left of the corner
    bm.faces.new([v["e"], v["f"], v["g"], v["c"], v["b"]])    # right wing, running up into the corner
    extruded = bmesh.ops.extrude_face_region(bm, geom=list(bm.faces))
    bmesh.ops.translate(bm, vec=(0, 0, SHELF_THICKNESS),
                        verts=[g for g in extruded["geom"] if isinstance(g, bmesh.types.BMVert)])
    bmesh.ops.recalc_face_normals(bm, faces=list(bm.faces))
    bm.to_mesh(mesh)
    bm.free()

    obj = bpy.data.objects.new(name, mesh)
    col.objects.link(obj)
    mesh.materials.append(mat)
    # Grain runs along each wing: X on the back wing, Y on the right wing.
    box_project_uvs(obj, OAK_VENEER[1], grain_axis=lambda c: 0 if c.x < x1 else 1)
    add_bevel(obj, WOOD_BEVEL)
    auto_smooth(obj)
    return obj


def bracket(name, z, mat, col, wall_point, facing_right_wall):
    """L-bracket with a diagonal brace under the plank at height z, its arm pointing out of the wall."""
    bar = 1.6
    arm = SHELF_DEPTH - 3.0
    leg = 9.0
    top = z - SHELF_THICKNESS / 2 - bar / 2
    run, rise = arm * 0.62, leg * 0.72
    # Built against a wall at y = 0 with the arm along -Y, then placed and turned.
    parts = [
        box(name + "_arm", (bar, arm, bar), (0, -arm / 2, top), mat, col, grain_axis=1, uv_scale=OAK_VENEER[1]),
        box(name + "_leg", (bar, bar, leg), (0, -bar / 2, top - leg / 2 + bar / 2), mat, col, grain_axis=2, uv_scale=OAK_VENEER[1]),
    ]
    brace = box(name + "_brace", (bar * 0.8, math.hypot(run, rise), bar * 0.8),
                (0, -bar - run / 2 + 0.6, top - rise / 2), mat, col, grain_axis=1, uv_scale=OAK_VENEER[1])
    brace.rotation_euler.x = -math.atan2(rise, run)
    parts.append(brace)
    obj = join(name, parts)
    bpy.ops.object.transform_apply(location=True, rotation=True, scale=False)
    obj.location = (wall_point[0], wall_point[1], 0)
    obj.rotation_euler.z = -math.pi / 2 if facing_right_wall else 0.0  # arm along -X off the right wall
    return obj


def build_shelves(mats):
    col = collection("Shelves")
    oak = mats["oak"]
    for index, z in enumerate(SHELF_ZS, start=1):
        l_plank(f"Shelf_{index:02d}", z, oak, col)
        brackets = [bracket(f"Shelf_{index:02d}_Back_{i}", z, oak, col, (x, BACK_WALL_FACE_Y), False)
                    for i, x in enumerate(SHELF_BACK_BRACKETS_X)]
        brackets += [bracket(f"Shelf_{index:02d}_Right_{i}", z, oak, col, (RIGHT_WALL_FACE_X, y), True)
                     for i, y in enumerate(SHELF_RIGHT_BRACKETS_Y)]
        joined = join(f"Shelf_{index:02d}_Brackets", brackets)
        add_bevel(joined, 0.2, segments=2)
        auto_smooth(joined)
    return col


def build_coaster(mats):
    col = collection("Coaster")
    mesh = bpy.data.meshes.new("Coaster")
    bm = bmesh.new()
    bmesh.ops.create_cone(bm, cap_ends=True, cap_tris=False, segments=96,
                          radius1=COASTER_RADIUS, radius2=COASTER_RADIUS, depth=COASTER_DEPTH)
    uv = bm.loops.layers.uv.new("UVMap")
    circumference = 2 * math.pi * COASTER_RADIUS
    repeats = max(1, round(circumference / BARK[1]))  # whole repeats, so the seam matches
    for face in bm.faces:
        cap = abs(face.normal.z) > 0.5
        face.material_index = 0 if cap else 1
        for loop in face.loops:
            co = loop.vert.co
            if cap:  # planar: the slice texture's rings centered on the coaster
                loop[uv].uv = (co.x / (2 * COASTER_RADIUS) + 0.5, co.y / (2 * COASTER_RADIUS) + 0.5)
            else:  # wrap the bark texture around the rim
                angle = math.atan2(co.y, co.x) / (2 * math.pi) + 0.5
                loop[uv].uv = (angle * repeats, co.z / (circumference / repeats))
        if not cap:  # fix the seam face that spans u = 1 -> 0
            us = [l[uv].uv.x for l in face.loops]
            if max(us) - min(us) > repeats / 2:
                for l in face.loops:
                    if l[uv].uv.x < repeats / 2:
                        l[uv].uv.x += repeats
    bm.to_mesh(mesh)
    bm.free()
    mesh.materials.append(mats["slice"])
    mesh.materials.append(mats["bark"])
    coaster = bpy.data.objects.new("Coaster", mesh)
    coaster.location = COASTER_CENTER
    col.objects.link(coaster)
    bevel = add_bevel(coaster, 0.35)
    bevel.angle_limit = math.radians(60)  # only the rims, not the 3.75° steps between side faces
    auto_smooth(coaster, angle=60)
    return col


def build_anchors():
    col = collection("Anchors")
    anchor("JarAnchor", (0.0, -2.0, 1.5), col)
    anchor("CorkRestAnchor", (15.0, -6.0, 3.0), col)
    # Six per shelf, skipping the 16 x 16 cm corner where the wings meet: three along the back wing,
    # three along the right wing. 01-06 on the lower shelf top (Z = 29), 07-12 on the upper (Z = 51).
    spots = [(22.0, 24.5), (35.0, 24.5), (48.0, 24.5), (62.0, 8.0), (62.0, -6.0), (62.0, -20.0)]
    index = 1
    for z in (29.0, 51.0):
        for x, y in spots:
            anchor(f"ShelfSlot_{index:02d}", (x, y, z), col)
            index += 1
    return col


# --- Lighting, desk, cameras ----------------------------------------------------------------------------

def area_light(name, color, location, target, size, energy):
    light = bpy.data.lights.new(name, "AREA")
    light.shape = "SQUARE"
    light.size = size
    light.energy = energy
    light.color = srgb_to_linear(color)[:3]
    obj = bpy.data.objects.new(name, light)
    obj.location = location
    obj.rotation_euler = (Vector(target) - Vector(location)).to_track_quat("-Z", "Y").to_euler()
    return obj


def build_lighting(scene):
    col = collection("Lighting")
    # Cool winter daylight from just outside the window, raking down across the desk and coaster; the
    # mullions throw soft bars. The backdrop plane sits between it and the room, so it is made
    # transparent to shadow rays (it still glows into the room).
    col.objects.link(area_light("WindowLight", **WINDOW_LIGHT))
    # Warm lamp-like fill from the front right, above the shelves, for warm bounce and soft shelf shadows.
    col.objects.link(area_light("WarmLight", **WARM_LIGHT))

    world = bpy.data.worlds.new("RoomWorld")
    scene.world = world
    background = world.node_tree.nodes["Background"]
    background.inputs["Color"].default_value = srgb_to_linear(WORLD_COLOR)
    background.inputs["Strength"].default_value = WORLD_STRENGTH
    return col


def import_desk(oak):
    """Append the Sketchfab table, scale it to TABLE_WIDTH, top flush at Z = 0, back edge on the back wall."""
    col = collection("Desk")
    with bpy.data.libraries.load(TABLE_BLEND, link=False) as (source, target):
        if TABLE_OBJECT not in source.objects:
            raise KeyError(f"{TABLE_OBJECT} not found in {TABLE_BLEND}")
        target.objects = [TABLE_OBJECT]
    desk = target.objects[0]
    desk.name = desk.data.name = "Desk"
    col.objects.link(desk)

    def bounds():
        coords = np.array([desk.matrix_world @ v.co for v in desk.data.vertices])
        return coords.min(axis=0), coords.max(axis=0)

    bpy.ops.object.select_all(action="DESELECT")
    desk.select_set(True)
    bpy.context.view_layer.objects.active = desk
    lo, hi = bounds()
    desk.scale = desk.scale * (TABLE_WIDTH / (hi[0] - lo[0]))
    bpy.ops.object.transform_apply(location=False, rotation=True, scale=True)
    lo, hi = bounds()
    desk.location += Vector((-(lo[0] + hi[0]) / 2, BACK_WALL_FACE_Y - hi[1], -hi[2]))
    bpy.ops.object.transform_apply(location=True, rotation=False, scale=False)
    lo, hi = bounds()
    print(f"[build_room] desk bounds x {lo[0]:.1f}...{hi[0]:.1f}  y {lo[1]:.1f}...{hi[1]:.1f}  z {lo[2]:.1f}...{hi[2]:.1f}")

    # Replace the 256 px Sketchfab wood with the 4K oak veneer, grain running along the 140 cm width.
    if desk.data.uv_layers[0].name != "UVMap":
        desk.data.uv_layers[0].name = "UVMap"
    for extra in list(desk.data.uv_layers)[1:]:
        desk.data.uv_layers.remove(extra)
    desk.data.materials.clear()
    desk.data.materials.append(oak)
    for poly in desk.data.polygons:
        poly.material_index = 0
    box_project_uvs(desk, DESK_GRAIN_REPEAT, grain_axis=0)
    return desk


def build_cameras(scene):
    col = collection("Cameras")
    cams = {}
    for name, (location, target) in CAMERAS.items():
        data = bpy.data.cameras.new(name)
        data.sensor_fit = "VERTICAL"
        data.angle_y = math.radians(CAMERA_FOV)
        data.clip_start = 2.0
        data.clip_end = 800.0
        cam = bpy.data.objects.new(name, data)
        cam.location = location
        cam.rotation_euler = (Vector(target) - Vector(location)).to_track_quat("-Z", "Y").to_euler()
        col.objects.link(cam)
        cams[name] = cam
    scene.camera = cams["Cam_Desk"]
    return cams


def setup_cycles(scene):
    scene.render.engine = "CYCLES"
    device = "CPU"
    try:
        prefs = bpy.context.preferences.addons["cycles"].preferences
        prefs.compute_device_type = "METAL"
        prefs.get_devices()
        gpus = [d for d in prefs.devices if d.type == "METAL"]
        for d in prefs.devices:
            d.use = d.type == "METAL"
        if gpus:
            device = "GPU"
    except (KeyError, TypeError, AttributeError) as error:
        print(f"[build_room] Metal unavailable ({error}); baking on CPU")
    scene.cycles.device = device
    scene.cycles.samples = BAKE_SAMPLES
    scene.cycles.use_denoising = True
    scene.cycles.denoiser = "OPENIMAGEDENOISE"
    # Bakes and previews are written as-is: no filmic curve, so SceneKit shows the same values.
    scene.view_settings.view_transform = "Standard"
    scene.view_settings.look = "None"
    scene.view_settings.exposure = 0.0
    scene.render.image_settings.file_format = "PNG"
    scene.render.image_settings.color_mode = "RGB"
    scene.render.image_settings.color_depth = "8"
    print(f"[build_room] Cycles on {device} ({', '.join(d.name for d in gpus) if device == 'GPU' else 'CPU'})")


def set_compositor(scene, tree):
    # Blender 5.3 flags compositing_node_group for change in 6.0 but offers no replacement yet.
    with warnings.catch_warnings():
        warnings.simplefilter("ignore", DeprecationWarning)
        scene.compositing_node_group = tree


# --- Bake ----------------------------------------------------------------------------------------------

def apply_modifiers(objects):
    """Bake on final geometry: apply bevels, smoothing and the window boolean."""
    bpy.ops.object.select_all(action="DESELECT")
    for obj in objects:
        obj.select_set(True)
    bpy.context.view_layer.objects.active = objects[0]
    bpy.ops.object.convert(target="MESH")


def smart_uv(obj):
    layer = obj.data.uv_layers.new(name="BakeUV")
    obj.data.uv_layers.active = layer
    bpy.ops.object.select_all(action="DESELECT")
    obj.select_set(True)
    bpy.context.view_layer.objects.active = obj
    bpy.ops.object.mode_set(mode="EDIT")
    bpy.ops.mesh.select_all(action="SELECT")
    bpy.ops.uv.smart_project(angle_limit=math.radians(66), island_margin=0.02)
    bpy.ops.object.mode_set(mode="OBJECT")


def bake_pass(obj, image, bake_type, pass_filter, samples):
    for slot in obj.material_slots:
        nodes = slot.material.node_tree.nodes
        target = nodes.get("BakeTarget") or nodes.new("ShaderNodeTexImage")
        target.name = "BakeTarget"
        target.image = image
        nodes.active = target
    bpy.ops.object.select_all(action="DESELECT")
    obj.select_set(True)
    bpy.context.view_layer.objects.active = obj
    bpy.context.scene.cycles.samples = samples
    bpy.ops.object.bake(type=bake_type, pass_filter=pass_filter, margin=8, margin_type="EXTEND",
                        uv_layer="BakeUV", use_clear=True, target="IMAGE_TEXTURES")


def denoise_to_png(scene, combined, albedo, path):
    """OpenImageDenoise via the compositor (Cycles bakes aren't denoised), guided by the albedo so the wood
    grain and plaster stay crisp. With no Render Layers node, rendering runs only the compositor."""
    tree = bpy.data.node_groups.get("BakeDenoise")
    if tree is None:
        tree = bpy.data.node_groups.new("BakeDenoise", "CompositorNodeTree")
        tree.interface.new_socket("Image", in_out="OUTPUT", socket_type="NodeSocketColor")
        color_in = tree.nodes.new("CompositorNodeImage")
        color_in.name = "Color"
        albedo_in = tree.nodes.new("CompositorNodeImage")
        albedo_in.name = "Albedo"
        denoise = tree.nodes.new("CompositorNodeDenoise")
        denoise.inputs["HDR"].default_value = True
        out = tree.nodes.new("NodeGroupOutput")
        tree.links.new(color_in.outputs["Image"], denoise.inputs["Image"])
        tree.links.new(albedo_in.outputs["Image"], denoise.inputs["Albedo"])
        tree.links.new(denoise.outputs["Image"], out.inputs[0])
    tree.nodes["Color"].image = combined
    tree.nodes["Albedo"].image = albedo
    set_compositor(scene, tree)
    scene.render.resolution_x, scene.render.resolution_y = combined.size
    scene.render.resolution_percentage = 100
    scene.render.filepath = path
    bpy.ops.render.render(write_still=True)
    set_compositor(scene, None)


def baked_material(obj, path):
    """Unlit export material: black base, the baked lighting as emission, no highlight."""
    mat, bsdf = principled(obj.name + "_Baked", 1.0)
    bsdf.inputs["Base Color"].default_value = (0.0, 0.0, 0.0, 1.0)
    bsdf.inputs["Specular IOR Level"].default_value = 0.0
    tex = mat.node_tree.nodes.new("ShaderNodeTexImage")
    tex.image = bpy.data.images.load(path, check_existing=False)
    mat.node_tree.links.new(tex.outputs["Color"], bsdf.inputs["Emission Color"])
    bsdf.inputs["Emission Strength"].default_value = 1.0
    return mat


def bake_all(scene, objects):
    os.makedirs(BAKED, exist_ok=True)
    for obj in objects:
        smart_uv(obj)
    baked = {}
    for obj in objects:
        started = time.time()
        size = BAKE_SIZES.get(obj.name, BAKE_SIZE)
        combined = bpy.data.images.new(obj.name + "_combined", size, size, float_buffer=True)
        albedo = bpy.data.images.new(obj.name + "_albedo", size, size, float_buffer=True)
        bake_pass(obj, combined, "COMBINED", {"DIRECT", "INDIRECT", "DIFFUSE"}, BAKE_SAMPLES)
        bake_pass(obj, albedo, "DIFFUSE", {"COLOR"}, ALBEDO_SAMPLES)
        path = os.path.join(BAKED, obj.name + ".png")
        denoise_to_png(scene, combined, albedo, path)
        bpy.data.images.remove(combined)
        bpy.data.images.remove(albedo)
        baked[obj] = path
        print(f"[build_room] baked {obj.name} {size}x{size} in {time.time() - started:.1f}s")
    scene.cycles.samples = BAKE_SAMPLES

    for obj, path in baked.items():
        mesh = obj.data
        mesh.materials.clear()
        mesh.materials.append(baked_material(obj, path))
        for poly in mesh.polygons:
            poly.material_index = 0
        # Only the bake layout is exported.
        mesh.uv_layers.remove(mesh.uv_layers["UVMap"])
        mesh.uv_layers["BakeUV"].active = True
        mesh.uv_layers["BakeUV"].active_render = True


def render_preview(scene, cams, path, samples=32):
    """Desk + Shelf views side by side."""
    set_compositor(scene, None)
    scene.cycles.samples = samples
    scene.render.resolution_x, scene.render.resolution_y = PREVIEW_SIZE
    scene.render.resolution_percentage = 100
    os.makedirs(os.path.dirname(path), exist_ok=True)
    frames = []
    for name in ("Cam_Desk", "Cam_Shelf"):
        scene.camera = cams[name]
        scene.render.filepath = os.path.join(tempfile.gettempdir(), f"grain_{name}.png")
        bpy.ops.render.render(write_still=True)
        frames.append(load_rgba(scene.render.filepath))
    scene.camera = cams["Cam_Desk"]
    sheet = np.concatenate(frames, axis=1)
    sheet[..., 3] = 1.0
    h, w, _ = sheet.shape
    image = bpy.data.images.new("preview_sheet", width=w, height=h, alpha=False)
    image.pixels.foreach_set(np.ascontiguousarray(sheet[::-1]).ravel().astype(np.float32))
    image.filepath_raw = path
    image.file_format = "PNG"
    image.save()
    bpy.data.images.remove(image)
    scene.cycles.samples = BAKE_SAMPLES
    print(f"[build_room] wrote {path}")


# --- Export --------------------------------------------------------------------------------------------

def export(objects, path, root):
    """Export a .usdc, then stamp centimeter units and package the .usdz.

    Blender's convert_scene_units treats one Blender unit as one meter regardless of scale_length, so
    asking it for centimeters multiplies every coordinate by 100. Instead the geometry is exported
    unscaled (values already in cm) and metersPerUnit is set to 0.01 afterwards.
    """
    from pxr import Sdf, Usd, UsdGeom, UsdUtils

    staging = tempfile.mkdtemp(prefix="grain_room_")
    usdc_path = os.path.join(staging, os.path.splitext(os.path.basename(path))[0] + ".usdc")

    bpy.ops.object.select_all(action="DESELECT")
    for obj in objects:
        obj.select_set(True)
    bpy.ops.wm.usd_export(
        filepath=usdc_path,
        selected_objects_only=True,
        export_materials=True,
        generate_preview_surface=True,
        export_textures_mode="NEW",
        overwrite_textures=True,
        export_uvmaps=True,
        export_normals=True,
        evaluation_mode="RENDER",
        convert_orientation=True,
        export_global_forward_selection="NEGATIVE_Z",
        export_global_up_selection="Y",
        convert_scene_units="METERS",  # no scaling; see the docstring
        convert_world_material=False,
        export_lights=False,
        export_cameras=False,
        export_animation=False,
        root_prim_path=root,
        triangulate_meshes=True,  # SceneKit fan-triangulates n-gons, which breaks concave faces like the L-plank
    )

    stage = Usd.Stage.Open(usdc_path)
    UsdGeom.SetStageMetersPerUnit(stage, UsdGeom.LinearUnits.centimeters)
    UsdGeom.SetStageUpAxis(stage, UsdGeom.Tokens.y)
    stage.GetRootLayer().Save()
    del stage

    if os.path.exists(path):
        os.remove(path)
    if not UsdUtils.CreateNewUsdzPackage(Sdf.AssetPath(usdc_path), path):
        raise RuntimeError("usdz packaging failed")
    shutil.rmtree(staging, ignore_errors=True)


def main():
    skip_bake = "--skip-bake" in (sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else [])
    if not os.path.exists(os.path.join(TEXTURES, BACKDROP_SOURCE)):
        raise FileNotFoundError(os.path.join(TEXTURES, BACKDROP_SOURCE))
    scene = reset_scene()
    make_backdrop_image()
    make_frost_mask()
    mats = make_materials()
    _, cutter = build_walls(mats)
    build_window(mats)
    build_shelves(mats)
    build_coaster(mats)
    anchors = list(build_anchors().objects)
    desk = import_desk(mats["oak"])
    build_lighting(scene)
    cams = build_cameras(scene)
    setup_cycles(scene)

    backdrop = bpy.data.objects["WinterBackdrop"]
    backdrop.visible_shadow = False  # let the window light through; it still glows into the room

    if skip_bake:
        render_preview(scene, cams, PREVIEW_PATH)
        return

    room = [bpy.data.objects[name] for name in (
        "BackWall", "RightWall", "WindowFrame", "WindowMullions", "WindowSill",
        "Shelf_01", "Shelf_01_Brackets", "Shelf_02", "Shelf_02_Brackets", "Coaster")]
    apply_modifiers(room)
    bpy.data.objects.remove(cutter)
    bpy.ops.wm.save_as_mainfile(filepath=BLEND_PATH)  # save first so texture paths can be made relative
    bake_all(scene, room + [desk])
    render_preview(scene, cams, PREVIEW_PATH)

    glass = [bpy.data.objects[name] for name in ("WindowGlass", "WindowFrost")]  # unbaked, like the backdrop
    export(room + [backdrop] + glass + anchors, USDZ_PATH, "/RoomShell")
    export([desk], DESK_USDZ_PATH, "/Desk")
    bpy.ops.file.make_paths_relative()
    bpy.ops.wm.save_as_mainfile(filepath=BLEND_PATH)
    for path in (USDZ_PATH, DESK_USDZ_PATH, BLEND_PATH):
        print(f"[build_room] wrote {path}")


try:
    main()
except Exception:
    import traceback
    traceback.print_exc()
    sys.exit(1)
