from pathlib import Path
from PIL import Image
root=Path(__file__).resolve().parents[1]
for folder in ('diagnostico_modelo','diagnostico_hdl'):
    for p in (root/'resultados'/folder).glob('*.ppm'):
        with Image.open(p) as im:im.save(p.with_suffix('.png'))
