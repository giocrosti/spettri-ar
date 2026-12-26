"""Un foglio con le schermate di una prova, da guardare in un colpo solo:

    python Scripts/schermate.py <cartella di SpettriAR-schermate> <nome della prova> <foglio.png> [numeri] [--gira -90]

I numeri (0,3,5) ne scelgono alcune. Il simulatore le salva in piedi, e il verso cambia da una prova all'altra:
se escono capovolte si aggiunge --gira -90. Serve `pip install pillow`."""
import argparse
import json
from pathlib import Path

from PIL import Image, ImageDraw

options = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
options.add_argument('cartella', type=Path)
options.add_argument('prova')
options.add_argument('foglio')
options.add_argument('numeri', nargs='?')
options.add_argument('--gira', type=int, default=90)
options = options.parse_args()

manifest = next(options.cartella.rglob('manifest.json'))
shots = sorted((shot['timestamp'], shot['suggestedHumanReadableName'].split('_0_')[0], manifest.parent / shot['exportedFileName'])
               for test in json.loads(manifest.read_text(encoding='utf-8')) if options.prova in test['testIdentifier']
               for shot in test['attachments'] if shot['exportedFileName'].endswith('png'))
for index, shot in enumerate(shots):
    print(index, shot[1])
chosen = [shots[int(n)] for n in options.numeri.split(',')] if options.numeri else shots
if not chosen:
    raise SystemExit('Nessuna schermata per questa prova.')

WIDTH = 950
images = []
for _, name, path in chosen:
    image = Image.open(path).convert('RGB')
    if image.height > image.width:
        image = image.rotate(options.gira, expand=True)
    images.append((name, image.resize((WIDTH, WIDTH * image.height // image.width))))
height = max(image.height for _, image in images)
sheet = Image.new('RGB', (WIDTH * 2, -(-len(images) // 2) * height))
draw = ImageDraw.Draw(sheet)
for index, (name, image) in enumerate(images):
    corner = (index % 2 * WIDTH, index // 2 * height)
    sheet.paste(image, corner)
    draw.text((corner[0] + WIDTH // 2, corner[1] + 4), name, fill='magenta')
sheet.save(options.foglio)
