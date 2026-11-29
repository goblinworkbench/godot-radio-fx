# SPDX-License-Identifier: MIT
"""Fetch only pinned public tool packages, verify hashes, extract inside container."""
import hashlib
import io
from pathlib import Path
import tarfile
from urllib.request import urlopen
import zipfile

DEPENDENCIES = {
    "godot.zip": (
        "https://github.com/godotengine/godot-builds/releases/download/4.5.1-stable/Godot_v4.5.1-stable_linux.x86_64.zip",
        "02ec53d1cc7dbb9cc6355393c61b9ab43d1244751a124f10248a4802830788cd",
    ),
    "gut.tar.gz": (
        "https://codeload.github.com/bitwes/Gut/tar.gz/refs/tags/v9.5.0",
        "b4513c1886bd77460a683ad3dbbb2756a8f80fa8bc1d8a6223be81afc3d8e273",
    ),
}
for name, (url, expected) in DEPENDENCIES.items():
    cached = Path("/opt/downloads", name)
    print(f"{'CACHE' if cached.exists() else 'FETCH'} {name}", flush=True)
    data = cached.read_bytes() if cached.exists() else urlopen(url, timeout=120).read()
    actual = hashlib.sha256(data).hexdigest()
    if actual != expected:
        raise ValueError(f"{name} checksum mismatch: {actual}")
    print(f"VERIFIED {name} sha256={actual}", flush=True)
    if name.endswith(".zip"):
        binary = zipfile.ZipFile(io.BytesIO(data)).read("Godot_v4.5.1-stable_linux.x86_64")
        target = Path("/usr/local/bin/godot")
        target.write_bytes(binary)
        target.chmod(0o755)
    else:
        with tarfile.open(fileobj=io.BytesIO(data)) as archive:
            archive.extractall("/opt/radio-fx-gut", filter="data")
