"""Builds the game as a program for Windows: build/windows/death-or-glory-windows.zip, a folder to unpack anywhere with
"Death or Glory.exe" (tools/desktop.py), the web version it shows and the licences of its parts.

    python -m pip install -r tools/windows_requirements.txt
    python tools/build_web.py --view-assets FOLDER
    python tools/build_windows.py

Runs on Windows and takes the web version that is in build/web. The program is not signed.
"""
import shutil
import subprocess
import sys
import sysconfig
import zipfile
from importlib import metadata
from pathlib import Path

import desktop
from build_web import GAME, OUT, ROOT

TARGET = ROOT / "build" / "windows"
PROGRAM = TARGET / desktop.NAME
ARCHIVE = TARGET / "death-or-glory-windows.zip"
# Without this .NET refuses parts of the window that lie in an archive from the internet.
TRUST = """<?xml version="1.0" encoding="utf-8"?>
<configuration><runtime><loadFromRemoteSources enabled="true"/></runtime></configuration>
"""
VERSION = """VSVersionInfo(ffi=FixedFileInfo(), kids=[
  StringFileInfo([StringTable("040904B0", [StringStruct("FileDescription", "{name}"), StringStruct("ProductName", "{title}")])]),
  VarFileInfo([VarStruct("Translation", [1033, 1200])])])
"""
READ_ME = """{title}
{line}

Start "{name}.exe". Windows may say that it protected your PC, because the program is not signed:
choose "More info" and then "Run anyway".

- F11 switches full screen on and off, G the look: "Original" or "Modern (3D)".
- Nothing is installed. Your saved games are in {store}.
- The game needs Windows 10 or 11 and no connection to the internet.
- A language model can play on your ChatGPT plan: press L on the title screen.

Deutsch: "{name}.exe" starten. Meldet Windows, der PC sei geschützt worden, weil das Programm nicht signiert ist:
"Weitere Informationen" und dann "Trotzdem ausführen" wählen. F11 schaltet das Vollbild um, G die Grafik.

The sources, the editor for campaigns of your own and new versions: https://github.com/AI-Retro-Gaming/death-or-glory
"""
# What is packed into the program beside our own files.
PARTS = ["pywebview", "pythonnet", "clr_loader", "cffi", "bottle", "proxy_tools", "typing_extensions", "pyinstaller"]
# Already compressed.
STORED = {".glb", ".webp", ".jpg", ".png", ".ogg", ".woff2", ".ktx2"}


def build_program() -> None:
    work = TARGET / "work"
    shutil.rmtree(TARGET, ignore_errors=True)
    work.mkdir(parents=True)
    (work / "version.txt").write_text(VERSION.format(name=desktop.NAME, title=desktop.TITLE), encoding="utf-8")
    subprocess.run([sys.executable, "-m", "PyInstaller", "--noconfirm", "--windowed", "--name", desktop.NAME, "--contents-directory", "program",
                    "--icon", GAME / "assets" / "icon.png", "--version-file", work / "version.txt", "--exclude-module", "PIL",
                    "--distpath", TARGET, "--workpath", work, "--specpath", work, "--log-level", "WARN", ROOT / "tools" / "desktop.py"], check=True)
    (PROGRAM / f"{desktop.NAME}.exe.config").write_text(TRUST, encoding="utf-8")


def add_files() -> None:
    shutil.copytree(OUT, PROGRAM / "game")
    shutil.copyfile(ROOT / "LICENSE", PROGRAM / "LICENSE.txt")
    store = f"%LOCALAPPDATA%\\{desktop.NAME}"
    text = READ_ME.format(name=desktop.NAME, title=desktop.TITLE, line="=" * len(desktop.TITLE), store=store)
    (PROGRAM / "READ ME.txt").write_text(text, encoding="utf-8-sig")
    (PROGRAM / "LICENSES of the parts.txt").write_text("\n\n".join(licences()), encoding="utf-8-sig")


def licences() -> list[str]:
    """The licence texts of Python and of the packages in the program."""
    python = Path(sysconfig.get_path("stdlib")).parent / "LICENSE.txt"
    texts = [f"Python {sys.version.split()[0]}\n\n{python.read_text(encoding='utf-8')}"]
    for name in PARTS:
        found = metadata.distribution(name)
        files = [file for file in found.files or [] if file.name.upper().startswith(("LICENSE", "COPYING"))]
        body = "\n\n".join(file.read_text(encoding="utf-8") for file in files) or f"Licence: {found.metadata.get('License', '')}"
        texts.append(f"{'=' * 100}\n{found.metadata['Name']} {found.version}, {found.metadata.get('Home-page', '')}\n\n{body}")
    return texts


def pack() -> None:
    with zipfile.ZipFile(ARCHIVE, "w", zipfile.ZIP_DEFLATED) as archive:
        for path in sorted(PROGRAM.rglob("*")):
            if path.is_file():
                archive.write(path, path.relative_to(TARGET), zipfile.ZIP_STORED if path.suffix in STORED else None)


def main() -> None:
    if not (OUT / "3d" / "assets").is_dir():
        sys.exit(f"{OUT} holds no web version with the models of the 3D view: tools/build_web.py --view-assets makes it")
    build_program()
    add_files()
    pack()
    print(f"{ARCHIVE.stat().st_size:>12,}  {ARCHIVE.relative_to(ROOT)}")


if __name__ == "__main__":
    main()
