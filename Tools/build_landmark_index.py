"""Build the bundled landmark index. Requires numpy, tflite, ai-edge-litert and Pillow.

Usage: python Tools/build_landmark_index.py /path/to/regional-models
Each region folder contains Google's original 1.tflite. Supplemental photos
live under Tools/LandmarkReferences/<place-id>. See README for model sources.
"""
import json
import sys
from pathlib import Path
from zipfile import ZipFile

import numpy as np
import tflite
from ai_edge_litert.interpreter import Interpreter
from PIL import Image, ImageOps

ROOT = Path(__file__).resolve().parents[1]
RES = ROOT / 'App/Resources'
DIMENSION = 64


def descriptor(interpreter, image):
    rgb = image.convert('RGB').resize((321, 321), Image.Resampling.BILINEAR)
    interpreter.set_tensor(0, np.asarray(rgb)[None])
    interpreter.invoke()
    return interpreter.get_tensor(293).reshape(DIMENSION)


def build(models):
    places = json.loads((RES / 'landmarks.json').read_text())
    vectors = {p['id']: [] for p in places}
    negatives = []
    for region in sorted({p['region'] for p in places}):
        source = models / region / '1.tflite'
        model = tflite.Model.GetRootAsModel(source.read_bytes(), 0)
        tensor = model.Subgraphs(0).Tensors(1)
        samples = model.Buffers(tensor.Buffer()).DataAsNumpy().view('<f4').reshape(-1, DIMENSION)
        with ZipFile(source) as archive:
            labels = np.array(archive.read('probability-labels-en.txt').decode().splitlines())
        assert len(samples) == len(labels)
        selected = np.zeros(len(labels), dtype=bool)
        for place in places:
            if place['region'] != region or not place['modelLabel']:
                continue
            mask = labels == place['modelLabel']
            if not mask.any():
                raise ValueError('Missing label: ' + place['modelLabel'])
            vectors[place['id']].extend(samples[mask])
            selected |= mask
        # Unlisted landmarks compete against the catalog, including visually similar towers.
        negatives.extend(samples[~selected][::24])

    interpreter = Interpreter(model_path=str(models / 'asia/1.tflite'), num_threads=2,
                              experimental_preserve_all_tensors=True)
    interpreter.allocate_tensors()
    for path in sorted((ROOT / 'Tools/LandmarkReferences').glob('*/*.jpg')):
        with Image.open(path) as opened:
            photo = ImageOps.exif_transpose(opened)
            vectors[path.parent.name].append(descriptor(interpreter, photo))
            vectors[path.parent.name].append(descriptor(interpreter, ImageOps.fit(photo, (321, 321))))
    vectors['_other'] = negatives
    groups = []
    with (RES / 'landmark-vectors.bin').open('wb') as output:
        for key, rows in vectors.items():
            if not len(rows): raise ValueError('No examples for ' + key)
            data = np.asarray(rows, dtype='<f4')
            data /= np.linalg.norm(data, axis=1, keepdims=True)
            output.write(data.tobytes())
            groups.append(dict(id=key, count=len(data)))
    (RES / 'landmark-index.json').write_text(json.dumps(groups, indent=2)+'\n')
    print(len(places), 'places,', sum(g['count'] for g in groups[:-1]), 'reference vectors,', len(negatives), 'distractors')


if __name__ == '__main__':
    build(Path(sys.argv[1]))
