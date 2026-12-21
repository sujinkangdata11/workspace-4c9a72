"""Local ONNX background removal worker. One session serves an entire batch."""
import json
import os
import sys
import traceback
import numpy as np
import onnxruntime as ort
from PIL import Image, ImageOps

model_type, model_path = sys.argv[1:3]
sizes = {'birefnet-general': 1024, 'bria-rmbg': 1024, 'u2net': 320}
try:
    size = sizes[model_type]
    options = ort.SessionOptions()
    options.intra_op_num_threads = min(4, max(1, os.cpu_count() or 1))
    options.log_severity_level = 3
    session = ort.InferenceSession(model_path, sess_options=options, providers=['CPUExecutionProvider'])
    input_name = session.get_inputs()[0].name
    print(json.dumps({'ok': True, 'ready': True}), flush=True)
except Exception as error:
    print(json.dumps({'ok': False, 'error': str(error)}, ensure_ascii=False), flush=True)
    sys.exit(1)

for line in sys.stdin:
    try:
        request = json.loads(line)
        if request.get('quit'):
            break
        with Image.open(request['source']) as opened:
            image = ImageOps.exif_transpose(opened).convert('RGB')
        small = image.resize((size, size), Image.Resampling.LANCZOS)
        pixels = np.asarray(small, dtype=np.float32)
        # Match rembg's channel normalization and each model's mask handling.
        tensor = pixels / max(float(pixels.max()), 1e-6)
        tensor = (tensor - np.array([0.485, 0.456, 0.406], dtype=np.float32)) / np.array([0.229, 0.224, 0.225], dtype=np.float32)
        tensor = np.transpose(tensor, (2, 0, 1))[None, ...].astype(np.float32)
        pred = session.run(None, {input_name: tensor})[0][:, 0, :, :]
        if model_type == 'birefnet-general':
            pred = 1.0 / (1.0 + np.exp(-np.clip(pred, -80, 80)))
        if model_type in ('birefnet-general', 'bria-rmbg'):
            low, high = float(np.min(pred)), float(np.max(pred))
            if not np.isfinite(low) or not np.isfinite(high) or high - low < 1e-8:
                raise ValueError('피사체를 구분하지 못했습니다. 다른 모델로 다시 시도하세요.')
            pred = (pred - low) / (high - low)
        pred = np.squeeze(np.clip(pred, 0, 1))
        if pred.ndim != 2:
            raise ValueError('모델이 올바른 이미지 마스크를 반환하지 않았습니다.')
        mask = Image.fromarray((pred * 255).astype(np.uint8)).resize(image.size, Image.Resampling.LANCZOS)
        image = image.convert('RGBA')
        image.putalpha(mask)
        image.save(request['target'], format='PNG')
        print(json.dumps({'ok': True}), flush=True)
    except Exception as error:
        print(json.dumps({'ok': False, 'error': str(error)}, ensure_ascii=False), flush=True)
