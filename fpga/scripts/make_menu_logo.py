# Copyright (c) 2027 Isevision project
# SPDX-License-Identifier: MIT
# Author and contributors: Bloodmosher
"""Regenerate the approved indexed menu logo without changing its layout."""
from pathlib import Path
from PIL import Image

ROOT = Path(__file__).resolve().parents[1]
image = Image.open(ROOT / 'assets/menu-logo-aga-ecs-source.png').convert('RGB')
# Trim the black outer margin only. The internal Isevision / AGA / ECS / URL
# arrangement comes from the approved source image, not a new text layout.
mask = image.convert('L').point(lambda value: 255 if value > 32 else 0)
image = image.crop(mask.getbbox()).resize((512, 64), Image.Resampling.LANCZOS)
# A byte per pixel indexes the 256-entry RGB palette used by the hardware ROM.
# Dithering remains disabled to preserve the original conversion recipe.
indexed = image.quantize(colors=256, dither=Image.Dither.NONE)
indexed.convert('RGB').save(ROOT / 'assets/menu-logo.png')
(ROOT / 'rtl/menu_logo_pixels.hex').write_text(
    ''.join(f'{value:02x}\n' for value in indexed.getdata()), newline='\n')
palette = indexed.getpalette()
(ROOT / 'rtl/menu_logo_palette.hex').write_text(
    ''.join(f'{palette[i]:02x}{palette[i + 1]:02x}{palette[i + 2]:02x}\n'
            for i in range(0, 768, 3)), newline='\n')
