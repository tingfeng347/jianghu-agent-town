"""Build a Windows x64 portable ZIP from a tested native server and Godot templates."""
import argparse
import hashlib
import json
import os
from pathlib import Path
import shutil
import subprocess
import sys
import tempfile
import zipfile

ROOT = Path(__file__).resolve().parents[1]
IGNORE = shutil.ignore_patterns("__pycache__", "*.pyc", ".godot", "site-packages")


def copy_runtime(destination):
    base = Path(sys.base_prefix)
    destination.mkdir()
    for name in ("python.exe", "python3.dll", "vcruntime140.dll", "vcruntime140_1.dll", "LICENSE.txt"):
        shutil.copy2(base / name, destination)
    shutil.copy2(base / f"python{sys.version_info.major}{sys.version_info.minor}.dll", destination)
    shutil.copytree(base / "DLLs", destination / "DLLs", ignore=IGNORE)
    shutil.copytree(base / "Lib", destination / "Lib", ignore=shutil.ignore_patterns(
        "__pycache__", "*.pyc", "site-packages", "test", "tests", "ensurepip", "idlelib", "tkinter",
        "turtledemo"))
    packages = Path(sys.prefix) / "Lib/site-packages"
    site = destination / "Lib/site-packages"
    site.mkdir()
    for name in ("grpc", "google"):
        shutil.copytree(packages / name, site / name, ignore=IGNORE)
    shutil.copy2(packages / "typing_extensions.py", site)
    for name in ("grpcio", "protobuf", "typing_extensions"):
        distribution = next(packages.glob(name + "-*.dist-info"))
        shutil.copytree(distribution, site / distribution.name, ignore=IGNORE)


def export_client(args, temporary, game, env):
    template = temporary / "windows_release_x86_64.exe"
    if args.templates.suffix.lower() == ".exe":
        shutil.copy2(args.templates, template)
    else:
        with zipfile.ZipFile(args.templates) as templates:
            member = next(path for path in templates.namelist() if path.endswith("/" + template.name))
            with templates.open(member) as source, template.open("wb") as output:
                shutil.copyfileobj(source, output)
    project = temporary / "client"
    shutil.copytree(ROOT / "client", project, ignore=IGNORE)
    shutil.copy2(args.font, project / "art/portable-font.ttf")
    preset = project / "export_presets.cfg"
    original = preset.read_text(encoding="utf-8-sig")
    preset.write_text(original.replace('custom_template/release=""',
                      "custom_template/release=" + json.dumps(template.as_posix())), encoding="utf-8")
    command = [args.godot, "--headless", "--path", project]
    subprocess.run(command + ["--editor", "--import"], check=True, env=env, timeout=180)
    subprocess.run(command + ["--export-release", "Windows Desktop", game / "JianghuGame.exe"],
                   check=True, env=env, timeout=180)
    for name in ("JianghuGame.exe", "JianghuGame.pck"):
        if not (game / name).is_file():
            raise RuntimeError(f"Godot export missing {name}")


def write_bundle(args, destination, temporary):
    env = os.environ | {key: str(temporary) for key in ("TEMP", "TMP", "TMPDIR")}
    env.update(APPDATA=str(temporary / "godot-user"), LOCALAPPDATA=str(temporary / "godot-user"))
    (temporary / "godot-user").mkdir()
    game = destination / "game"
    game.mkdir(parents=True)
    export_client(args, temporary, game, env)
    backend = destination / "server"
    backend.mkdir()
    shutil.copy2(args.server / "zhongnan_server.exe", backend)
    for dll in args.server.glob("*.dll"):
        shutil.copy2(dll, backend)
    shutil.copytree(args.server / "rpc-python", backend / "rpc-python", ignore=IGNORE)
    copy_runtime(destination / "runtime")
    for module in ("jianghu", "agent"):
        shutil.copytree(ROOT / module, destination / module, ignore=shutil.ignore_patterns(
            "__pycache__", "*.pyc", "tests", "requirements*.txt"))
    helper = destination / "scripts"
    helper.mkdir()
    for name in ("__init__.py", "smoke.py"):
        shutil.copy2(ROOT / "scripts" / name, helper)
    notices = destination / "third-party"
    notices.mkdir()
    shutil.copytree(args.licenses, notices / "msys2", ignore=IGNORE)
    shutil.copy2(args.godot_license, notices / "Godot-LICENSE.txt")
    shutil.copy2(args.godot_copyright, notices / "Godot-COPYRIGHT.txt")
    shutil.copy2(args.font_license, notices / "NotoSansSC-OFL.txt")
    shutil.copy2(ROOT / "packaging/windows/PLAY.txt", destination)
    subprocess.run([args.compiler, "-std=c++17", "-O2", "-static", "-municode",
                    str(ROOT / "packaging/windows/launcher.cpp"), "-o", str(destination / "Play.exe"),
                    "-luser32"], check=True, env=env)


def main():
    if os.name != "nt" or sys.maxsize < 2**32:
        raise SystemExit("Build this package with Windows x64 Python and the portable requirements installed.")
    parser = argparse.ArgumentParser(description=__doc__)
    for name in ("godot", "templates", "compiler", "server", "licenses", "godot-license", "godot-copyright",
                 "font", "font-license", "output"):
        parser.add_argument("--" + name, type=lambda value: Path(value).resolve(), required=True)
    args = parser.parse_args()
    args.output.parent.mkdir(parents=True, exist_ok=True)
    if args.output.exists():
        raise SystemExit("Choose a new ZIP path.")
    with tempfile.TemporaryDirectory(dir=args.output.parent) as scratch:
        temp = Path(scratch)
        payload = temp / "Jianghu"
        write_bundle(args, payload, temp)
        archive = temp / "Jianghu.zip"
        with zipfile.ZipFile(archive, "w", compression=zipfile.ZIP_DEFLATED, compresslevel=6) as result:
            for file in sorted(payload.rglob("*")):
                if file.is_file():
                    result.write(file, file.relative_to(temp).as_posix())
        with archive.open("rb") as source:
            digest = hashlib.sha256()
            for chunk in iter(lambda: source.read(1024 * 1024), b""):
                digest.update(chunk)
            checksum = digest.hexdigest()
        shutil.move(archive, args.output)
        args.output.with_suffix(".sha256").write_text(
            f"{checksum}  {args.output.name}\n", encoding="ascii")
    print(args.output.name, checksum)


if __name__ == "__main__":
    main()
