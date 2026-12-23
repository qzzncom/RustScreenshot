"""Run on the matching native runner after tests. Only include allowlisted files."""
import os
import plistlib
import shutil
import struct
import subprocess
import sys
from pathlib import Path
from tempfile import TemporaryDirectory

ROOT = Path(__file__).resolve().parents[1]
os.chdir(ROOT)
VERSION = plistlib.loads(Path("mac/Info.plist").read_bytes())["CFBundleShortVersionString"]
OUT = ROOT / "dist"
OUT.mkdir(exist_ok=True)
BASE = OUT / f"RustScreenshot-{VERSION}"
ICON = Path("docs/preview/icon.png")


def run(*args, **kwargs):
    subprocess.run(args, check=True, **kwargs)


def notices(dest):
    shutil.copy2("LICENSE", dest/"LICENSE")
    run(sys.executable, "scripts/attribution.py", dest/"ThirdPartyNotices.txt")


def mac(stage):
    assert os.uname().machine == "arm64"
    app = stage / "截屏pro.app"
    run("ditto", "--noextattr", "--noqtn", "target/stage.noindex/截屏pro.app", app)
    run("codesign", "--verify", "--strict", "--deep", app)
    (stage/"Applications").symlink_to("/Applications")
    dmg = f"{BASE}-macOS-arm64.dmg"
    run("hdiutil", "create", "-quiet", "-srcfolder", stage, "-fs", "HFS+", "-volname",
        f"截屏pro {VERSION}", "-format", "UDZO", dmg)
    run("hdiutil", "verify", dmg)


def windows(stage):
    notices(stage)
    shutil.copy2("target/release/rust-screenshot.exe", stage/"RustScreenshot.exe")
    data = ICON.read_bytes()
    (stage/"app.ico").write_bytes(struct.pack("<HHHBBBBHHII",0,1,1,0,0,0,0,1,32,len(data),22)+data)
    iscc = Path(os.environ["ProgramFiles(x86)"])/"Inno Setup 6/ISCC.exe"
    run(iscc, "/Qp", f"/DVersion={VERSION}", f"/DStage={stage}", f"/O{OUT}", "scripts/windows.iss")
    installer = Path(f"{BASE}-Windows-x64-Setup.exe")
    if installer.read_bytes()[:2] != b"MZ":
        raise ValueError("Expected a Windows installer")
    if os.environ.get("GITHUB_ACTIONS") == "true":
        with TemporaryDirectory() as tmp:
            run(installer, "/VERYSILENT", "/SUPPRESSMSGBOXES", "/NORESTART", f"/DIR={tmp}")
            run(Path(tmp)/"RustScreenshot.exe", "--self-test")
            run(Path(tmp)/"unins000.exe", "/VERYSILENT", "/NORESTART")


def linux(stage):
    def directory(s):
        path = stage/s
        path.mkdir(parents=True, exist_ok=True)
        return path
    binary = directory("usr/bin")/"rust-screenshot"
    shutil.copy2("target/release/rust-screenshot", binary)
    binary.chmod(0o755)
    directory("usr/share/applications").joinpath("com.qzzn.RustScreenshot.desktop").write_text(
        "[Desktop Entry]\nType=Application\nName=RustScreenshot\nName[zh_CN]=截屏pro\n"
        "Exec=rust-screenshot\nIcon=com.qzzn.RustScreenshot\nCategories=Graphics;Utility;\n"
        "Terminal=false\nStartupWMClass=com.qzzn.RustScreenshot\n", encoding="utf-8")
    shutil.copy2(ICON,directory("usr/share/icons/hicolor/256x256/apps")/"com.qzzn.RustScreenshot.png")
    notices(directory("usr/share/doc/rust-screenshot"))
    directory("DEBIAN").joinpath("control").write_text(
        f"Package: rust-screenshot\nVersion: {VERSION}\nArchitecture: amd64\n"
        "Maintainer: qzzncom <qzzncom@users.noreply.github.com>\nSection: graphics\nPriority: optional\n"
        "Depends: libc6 (>= 2.39), libgtk-4-1 (>= 4.14), libgcc-s1, libfontconfig1, libpango-1.0-0, libpangocairo-1.0-0, libglib2.0-0t64, libcairo2\n"
        "Recommends: xdg-desktop-portal, fonts-noto-cjk\n"
        "Description: RustScreenshot desktop capture and journal annotation tool\n",encoding="utf-8")
    stage.chmod(0o755)
    deb = f"{BASE}-Linux-amd64.deb"
    run("dpkg-deb", "--root-owner-group", "--build", stage, deb)
    run("dpkg-deb", "--info", deb)
    run(binary, "--self-test")


if __name__ == "__main__":
    with TemporaryDirectory() as tmp:
        {"win32": windows, "linux": linux, "darwin": mac}[sys.platform](Path(tmp))
