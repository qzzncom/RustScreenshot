"""Refuse to publish packages with conflicting platform versions."""
from pathlib import Path
import os, plistlib, re
version = plistlib.loads(Path("mac/Info.plist").read_bytes())["CFBundleShortVersionString"]
if not re.fullmatch(r"[0-9]+\.[0-9]+\.[0-9]+", version):
    raise ValueError(version)
for manifest in Path('crates').glob('*/Cargo.toml'):
    if not re.search(r'^version\s*=\s*"'+re.escape(version)+r'"\s*$',manifest.read_text(),re.M):
        raise ValueError(f"Version mismatch: {manifest}")
ref = os.getenv("GITHUB_REF", "")
if ref.startswith("refs/tags/") and ref != f"refs/tags/v{version}":
    raise ValueError(f"Expected tag v{version}")
if __name__ == "__main__":
    print(version)
