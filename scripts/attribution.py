"""Collect notices and metadata for dependencies in the local Cargo graph."""
import json, pathlib, subprocess, sys
from collections import defaultdict
root = pathlib.Path(__file__).resolve().parents[1]
platform = next(line.split()[-1] for line in subprocess.check_output(["rustc", "-vV"], text=True).splitlines() if line.startswith("host:"))
graph = json.loads(subprocess.check_output(["cargo", "metadata", "--locked", "--offline", "--format-version", "1", "--filter-platform", platform], cwd=root))
license_texts = defaultdict(list)
manifest = ["Open-source components used by RustScreenshot, including build and test dependencies.", ""]
for package in graph["packages"]:
    if package["source"] is None:
        continue
    directory = pathlib.Path(package["manifest_path"]).parent
    name = package["name"]
    title = f"{name} {package['version']}"
    manifest.append("  ".join([title, package["license"] or "", package["repository"] or ""]))
    files = [p for p in directory.iterdir() if p.is_file() and p.name.lower().startswith(("license", "licence", "copying", "notice", "copyright", "unlicense"))]
    if not files:
        alias = name
        if name.startswith("nsh-"):
            alias = "nsh"
        elif name.startswith("objc2") or name in ("block2","dispatch2"):
            alias = "objc2"
        elif name.startswith("rust-i18n"):
            alias = "rust-i18n"
        files = list((root/"docs/licenses").glob(alias + ".*"))
    if not files:
        print(f"{title}  {package['license']}  {package['repository']}",file=sys.stderr)
    for path in sorted(files):
        content = path.read_text(errors="replace").strip()
        if content and title not in license_texts[content]:
            license_texts[content].append(title)
for text, components in license_texts.items():
    manifest.extend(["", "----------", ", ".join(components), "", text])
pathlib.Path(sys.argv[1]).write_text("\n".join(manifest)+"\n")
