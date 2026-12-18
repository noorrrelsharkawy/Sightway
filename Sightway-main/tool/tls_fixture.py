"""Generate test-only keys with firmware's provision_camera.py in a new temp folder."""
import json
from pathlib import Path
import re
import secrets
import sys
from tempfile import TemporaryDirectory
import subprocess

sys.path.insert(0, str(Path(sys.argv[1]).resolve() / "tools"))
from provision_camera import issue

with TemporaryDirectory() as directory:
    root = Path(directory) / "test"
    cfg = Path(directory) / "Camera.local.h"
    issue("192.168.22.16", "dummy", secrets.token_hex(8), root, cfg)
    for key in ("key", "certificate"):
        value = re.search(r"char " + key + r"\[\]=(.*);", cfg.read_text()).group(1)
        (root / (key + ".pem")).write_text(json.loads(value))
    subprocess.run(["dart", "run", "tool/camera_loopback.dart", str(root)], check=True)
