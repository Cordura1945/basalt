#!/usr/bin/env python3
"""Render the wallpaper with the logo for device/basalt/look/home.

Needs the packages bpy (Blender 5) and Pillow. The whole scene is in this file, nothing is loaded.

Usage: wallpaper.py [--size WIDTH] [--samples N] [--out DIRECTORY]
"""
import argparse
import math
import tempfile
from pathlib import Path

import bpy
from mathutils import Vector
from PIL import Image

RES = Path(__file__).resolve().parents[2] / "device/basalt/look/home/res"


def linear(colour):
    channels = [int(colour[i:i + 2], 16) / 255 for i in (1, 3, 5)]
    return [c / 12.92 if c <= .04045 else ((c + .055) / 1.055) ** 2.4 for c in channels] + [1]


def material(colour, roughness, emission=0, coat=0):
    result = bpy.data.materials.new("material")
    result.use_nodes = True
    inputs = result.node_tree.nodes["Principled BSDF"].inputs
    inputs["Base Color"].default_value = linear(colour)
    inputs["Roughness"].default_value = roughness
    inputs["Coat Weight"].default_value = coat
    inputs["Coat Roughness"].default_value = .12
    if emission:
        inputs["Emission Color"].default_value = linear(colour)
        inputs["Emission Strength"].default_value = emission
    return result


def add(name, data, location=(0, 0, 0)):
    result = bpy.data.objects.new(name, data)
    result.location = location
    bpy.context.scene.collection.objects.link(result)
    return result


def mesh(vertices, faces, look, location=(0, 0, 0)):
    data = bpy.data.meshes.new("mesh")
    data.from_pydata(vertices, [], faces)
    data.materials.append(look)
    return add("mesh", data, location)


def hexagon(x, y, height, radius, look, bevel):
    corners = [math.radians(30 + 60 * i) for i in range(6)]
    vertices = [(radius * math.cos(a), radius * math.sin(a), z) for z in (0, height) for a in corners]
    faces = [(5, 4, 3, 2, 1, 0), (6, 7, 8, 9, 10, 11)]
    faces += [(i, (i + 1) % 6, 6 + (i + 1) % 6, 6 + i) for i in range(6)]
    modifier = mesh(vertices, faces, look, (x, y, 0)).modifiers.new("bevel", "BEVEL")
    modifier.width = bevel
    modifier.segments = 8
    modifier.limit_method = "ANGLE"


def light(location, target, size, energy, colour):
    data = bpy.data.lights.new("light", "AREA")
    data.shape = "DISK"
    data.size = size
    data.energy = energy
    data.color = linear(colour)[:3]
    direction = Vector(target) - Vector(location)
    add("light", data, location).rotation_euler = direction.to_track_quat("-Z", "Y").to_euler()


def render(dark, width, samples, path):
    bpy.ops.wm.read_factory_settings(use_empty=True)
    scene = bpy.context.scene
    world = scene.world = bpy.data.worlds.new("world")
    world.use_nodes = True
    background = world.node_tree.nodes["Background"].inputs

    floor = material("#0a0e13", .5) if dark else material("#eef2f5", .6)
    mesh([(-60, -60, 0), (60, -60, 0), (60, 60, 0), (-60, 60, 0)], [(0, 1, 2, 3)], floor)

    radius, gap = 2.05, .12
    x, y = 4.5, .75
    dx, dy = radius * math.sqrt(3) / 2 + gap / 2, radius * .75 + gap * .43
    if dark:
        glow = material("#19d6ec", .4, 1.7)
        hexagon(x - dx, y - dy, .76, radius + .012, glow, .14)
        hexagon(x + dx, y - dy, .46, radius + .012, glow, .14)
    hexagon(x, y + dy, 1.25, radius, material("#13cfe3", .28, .4 if dark else 0, .7), .16)
    hexagon(x - dx, y - dy, .85, radius, material("#0a5c6d", .3, 0, .7), .16)
    hexagon(x + dx, y - dy, .55, radius,
            material("#121c24" if dark else "#0b151b", .26, 0, .8), .16)

    if dark:
        background[0].default_value, background[1].default_value = linear("#0c1a24"), .22
        light((-6, 8, 8), (4, 0, 0), 4, 360, "#cdeeff")
        light((13, -3, 5), (5, 0, 0), 4, 330, "#58e2f5")
    else:
        background[0].default_value, background[1].default_value = linear("#f6fafc"), .6
        light((-8, 8, 10), (3, 0, 0), 5, 1350, "#fffaf3")
        light((12, 3, 8), (5, 0, 0), 6, 260, "#d9f6ff")

    camera = bpy.data.cameras.new("camera")
    camera.type = "ORTHO"
    camera.ortho_scale = 18.6
    scene.camera = add("camera", camera, (0, -6, 24))
    scene.camera.rotation_euler = (math.radians(14), 0, 0)

    scene.render.engine = "CYCLES"
    scene.cycles.samples = samples
    scene.cycles.use_denoising = True
    scene.cycles.max_bounces = 4
    scene.render.resolution_x, scene.render.resolution_y = width, width * 10 // 16
    scene.view_settings.view_transform = "Standard"
    scene.render.filepath = str(path)
    bpy.ops.render.render(write_still=True)


def main():
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    parser.add_argument("--size", type=int, default=2560)
    parser.add_argument("--samples", type=int, default=32)
    parser.add_argument("--out", type=Path, default=RES)
    args = parser.parse_args()
    for dark, folder in ((False, "drawable-nodpi"), (True, "drawable-night-nodpi")):
        with tempfile.TemporaryDirectory() as directory:
            png = Path(directory) / "wallpaper.png"
            render(dark, args.size, args.samples, png)
            target = args.out / folder / "wallpaper.jpg"
            target.parent.mkdir(parents=True, exist_ok=True)
            Image.open(png).convert("RGB").save(target, quality=92)


if __name__ == "__main__":
    main()
