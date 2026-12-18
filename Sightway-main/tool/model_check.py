"""Run from project root with onnxruntime, numpy and opencv-python installed."""
from pathlib import Path
import hashlib

import cv2
import numpy as np
import onnxruntime as ort

path = Path("assets/models/yolo26n-320.onnx")
print("model", hashlib.sha256(path.read_bytes()).hexdigest())
session = ort.InferenceSession(str(path), providers=["CPUExecutionProvider"])
assert session.get_inputs()[0].name == "images"
assert session.get_outputs()[0].name == "output0"

def detect(src):
    h, w = src.shape[:2]
    scale = 320 / max(h, w)
    w, h = int(w * scale + .5), int(h * scale + .5)
    y, x = (320 - h) // 2, (320 - w) // 2
    pixels = np.full((320,320,3), 114, dtype=np.uint8)
    pixels[y:y+h,x:x+w] = cv2.resize(src, (w, h))[:,:,::-1]
    image = pixels.transpose(2, 0, 1)[None].astype(np.float32) / 255
    out, = session.run(["output0"], {"images":image})
    assert out.shape == (1,300,6)
    return [(int(c), round(float(score),3), round(float((l+r-2*x)/(2*w)),3))
            for l, _, r, _, score, c in out[0] if score >= .45]

bus = detect(cv2.imread("assets/test_images/bus.jpg"))
blank = detect(np.zeros((240,320,3), np.uint8))
print("class, confidence, center X")
print("bus", bus)
print("blank", blank)
assert {0, 5} <= {c for c, _, _ in bus}
assert not blank
