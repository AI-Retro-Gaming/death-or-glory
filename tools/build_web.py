"""Builds the web version of the game into build/web, its 3D view into build/web/3d, its new music and the texts read
aloud into build/web/music and build/web/speech and, with --studio, Morgan Studio into build/web/studio; on request it
uploads them to a bucket.

    python tools/build_web.py [--studio]
    python tools/build_web.py --studio --upload s3://BUCKET/PREFIX --endpoint https://ACCOUNT.r2.cloudflarestorage.com

The result is static files only and needs no special response headers. Godot comes from --godot or the
environment variable GODOT, with the web export templates of its version installed; Flutter from --flutter or
FLUTTER. Morgan Studio reads the game's data and pictures from studio/game/, a copy of the parts it needs, and
hands campaigns to the game through the browser's database, so both must be served from the same address.

The figures, buildings and pictures of the 3D view (hundreds of megabytes) are not in the repository: they lie in the
bucket under 3d/assets. --view-assets FOLDER takes them from a folder, for a local build or to upload new ones; without
it the upload leaves those in the bucket as they are. The upload
uses the AWS command line tool with its usual credentials (AWS_ACCESS_KEY_ID, AWS_SECRET_ACCESS_KEY); --skip-build
uploads the build that is there. Try a build locally with `python -m http.server -d build/web`.
"""
import argparse
import gzip
import json
import os
import shutil
import subprocess
import sys
import tempfile
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
OUT = ROOT / "build" / "web"
STUDIO = OUT / "studio"
GAME = ROOT / "morgan_godot"
VIEW = ROOT / "morgan_3d"
## What Morgan Studio reads of the game (morgan_editor/lib/services/studio_storage_web.dart).
STUDIO_DATA = ["campaign_schema.json", "campaign_words.json", "equipment_values.json", "templates/*.json", "dog_extracted/*.json"]
STUDIO_ASSETS = ["tiles/*.png", "dos/portraits/*.png", "dos/screens/*.png", "dos/battle/*.png", "dos/sprites/*.png",
                 "dos/ui/*.png", "dos/font/*", "audio/*.wav", "dos/audio/*.wav"]
## Content type by ending, and whether the file is stored compressed (a bucket does not compress what it serves).
CONTENT_TYPES = {
    ".html": ("text/html; charset=utf-8", True),
    ".js": ("text/javascript; charset=utf-8", True),
    ".mjs": ("text/javascript; charset=utf-8", True),
    ".json": ("application/json", True),
    ".wasm": ("application/wasm", True),
    ".pck": ("application/octet-stream", True),
    ".bin": ("application/octet-stream", True),
    ".frag": ("application/octet-stream", True),
    ".otf": ("font/otf", True),
    ".ttf": ("font/ttf", True),
    # Media elements ask for parts of a file, which does not work with a compressed one.
    ".wav": ("audio/wav", False),
    ".ogg": ("audio/ogg", False),
    ".glb": ("model/gltf-binary", True),
    ".webp": ("image/webp", False),
    ".jpg": ("image/jpeg", False),
    ".ktx2": ("image/ktx2", False),
    ".woff2": ("font/woff2", False),
    ".css": ("text/css; charset=utf-8", True),
    ".svg": ("image/svg+xml", True),
    ".txt": ("text/plain; charset=utf-8", True),
    ".png": ("image/png", False),
    ".ico": ("image/x-icon", False),
    "": ("text/plain; charset=utf-8", True),
}


def build(godot: str) -> None:
    shutil.rmtree(OUT, ignore_errors=True)
    OUT.mkdir(parents=True)
    project = ["--headless", "--path", str(GAME)]
    subprocess.run([godot, *project, "--import"], check=True, stdout=subprocess.DEVNULL)
    subprocess.run([godot, *project, "--export-release", "Web", str(OUT / "index.html")], check=True, stdout=subprocess.DEVNULL)


def build_agent() -> None:
    """What the page offers to scripts and to an assistant in the browser."""
    shutil.copyfile(GAME / "web" / "agent.js", OUT / "agent.js")


def build_view(assets: str | None) -> None:
    """The 3D view: plain files, and its figures, buildings and pictures when their folder is given."""
    shutil.copytree(VIEW, OUT / "3d", ignore=shutil.ignore_patterns("assets", "test", ".*"))
    if assets:
        shutil.copytree(assets, OUT / "3d" / "assets", ignore=shutil.ignore_patterns("*.md"))


def build_recordings() -> None:
    """The music and the texts read aloud, which the page plays itself: they are not in the game's package."""
    for name in "music", "speech":
        shutil.copytree(GAME / "assets" / "modern" / name, OUT / name, ignore=shutil.ignore_patterns("*.import", "*.json", "*.md", ".*"))
        shutil.copyfile(GAME / "web" / f"{name}.js", OUT / name / f"{name}.js")


def build_studio(flutter: str) -> None:
    """Morgan Studio for the web, with the parts of the game it reads."""
    editor = ROOT / "morgan_editor"
    subprocess.run([flutter, "build", "web", "--release", "--no-web-resources-cdn"],
                   cwd=editor, check=True, stdout=subprocess.DEVNULL, shell=os.name == "nt")
    shutil.rmtree(STUDIO, ignore_errors=True)
    # Debug symbols and Flutter's own notes are not served.
    shutil.copytree(editor / "build" / "web", STUDIO, ignore=shutil.ignore_patterns("*.symbols", ".last_build_id"))
    for folder, patterns in (("data", STUDIO_DATA), ("assets", STUDIO_ASSETS)):
        for pattern in patterns:
            found = sorted(p for p in (GAME / folder).glob(pattern) if p.is_file() and p.suffix != ".import")
            if not found:
                sys.exit(f"nothing for studio: {folder}/{pattern}")
            for path in found:
                target = STUDIO / "game" / folder / path.relative_to(GAME / folder)
                target.parent.mkdir(parents=True, exist_ok=True)
                shutil.copyfile(path, target)
    portraits = sorted(p.stem for p in (GAME / "assets" / "dos" / "portraits").glob("*.png"))
    (STUDIO / "game" / "manifest.json").write_text(json.dumps({"portraits": portraits}), encoding="utf-8")


def check(studio: bool) -> None:
    names = ["index.html", "index.js", "index.wasm", "index.pck", "agent.js", "3d/js/boot.js", "3d/js/app.js", "3d/gallery.html", "music/music.js", "music/music_0.ogg", "speech/speech.js"]
    if studio:
        names += ["studio/index.html", "studio/main.dart.js", "studio/game/manifest.json", "studio/game/data/campaign_words.json"]
    missing = [name for name in names if not (OUT / name).is_file()]
    if missing:
        sys.exit(f"{OUT} has no {', '.join(missing)}")


def upload(target: str, endpoint: str) -> None:
    """Stores the files compressed where that helps, one call per kind of file. The names stay the same from build
    to build, so browsers have to ask whether a file has changed; the pages go last."""
    files = [path for path in OUT.rglob("*") if path.is_file()]
    unknown = sorted({path.suffix for path in files} - CONTENT_TYPES.keys())
    if unknown:
        sys.exit(f"no content type for {', '.join(unknown)}")
    with tempfile.TemporaryDirectory() as tmp:
        for path in files:
            staged = Path(tmp) / path.relative_to(OUT)
            staged.parent.mkdir(parents=True, exist_ok=True)
            if CONTENT_TYPES[path.suffix][1]:
                staged.write_bytes(gzip.compress(path.read_bytes(), 9, mtime=0))
            else:
                shutil.copyfile(path, staged)
        for suffix in sorted({path.suffix for path in files}, key=lambda s: (s == ".html", s)):
            content_type, packed = CONTENT_TYPES[suffix]
            pattern = f"*{suffix}" if suffix else "*/NOTICES"
            if not suffix and any(path.name != "NOTICES" for path in files if not path.suffix):
                sys.exit("files without an ending other than NOTICES")
            headers = ["--content-type", content_type, "--cache-control", "no-cache"]
            if packed:
                headers += ["--content-encoding", "gzip"]
            subprocess.run(["aws", "s3", "cp", tmp, target.rstrip("/"), "--recursive", "--exclude", "*", "--include", pattern,
                            "--endpoint-url", endpoint, "--region", "auto", "--no-progress", "--only-show-errors", *headers],
                           check=True)


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("--godot", default=os.environ.get("GODOT", "godot"), help="Godot executable")
    parser.add_argument("--flutter", default=os.environ.get("FLUTTER", "flutter"), help="Flutter executable")
    parser.add_argument("--studio", action="store_true", help="build Morgan Studio as well, into build/web/studio")
    parser.add_argument("--view-assets", metavar="FOLDER", help="figures, buildings and pictures of the 3D view")
    parser.add_argument("--upload", metavar="s3://BUCKET/PREFIX", help="upload the build to this place")
    parser.add_argument("--endpoint", help="S3 address of the storage provider")
    parser.add_argument("--skip-build", action="store_true", help="take the build that is in build/web")
    args = parser.parse_args()
    if args.upload and not args.endpoint:
        parser.error("--upload needs --endpoint")
    if not args.skip_build:
        build(args.godot)
        build_agent()
        build_view(args.view_assets)
        build_recordings()
        if args.studio:
            build_studio(args.flutter)
    check(args.studio or STUDIO.is_dir())
    for path in sorted(OUT.iterdir()):
        if path.is_file():
            print(f"{path.stat().st_size:>12,}  {path.name}")
    for folder in filter(Path.is_dir, (OUT / "3d", STUDIO)):
        inside = [path for path in folder.rglob("*") if path.is_file()]
        print(f"{sum(path.stat().st_size for path in inside):>12,}  {folder.name}/ ({len(inside)} files)")
    if args.upload:
        upload(args.upload, args.endpoint)


if __name__ == "__main__":
    main()
