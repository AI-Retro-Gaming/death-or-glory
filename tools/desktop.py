"""The game as a program for Windows: the web version in a window of its own. tools/build_windows.py makes the program.

    python tools/desktop.py

play_server.py serves the game from the folder "game" beside the program, or from build/web. So the ChatGPT plan of the
player and programs that play work as they do in the browser. The window is WebView2, the part of Edge that Windows
brings; where it is missing the browser of the player opens the game. Saved games lie in the player's own folder, not
beside the program.
"""

import ctypes
import os
import sys
import threading
import webbrowser
import winreg
from pathlib import Path

import play_server

NAME = "Death or Glory"
TITLE = "Death or Glory: Das Erbe von Morgan"
# Browsers keep saved games by address: always the same one.
PORT = 7780
SITE = Path(sys.executable).parent / "game" if getattr(sys, "frozen", False) else play_server.BUILD
STORE = Path(os.environ["LOCALAPPDATA"]) / NAME
# Where the installation of WebView2 leaves its version.
WEBVIEW2 = r"Microsoft\EdgeUpdate\Clients\{F3017226-FE2A-4295-8BDF-00C3A9A7E4C5}"
# F11 is a key of the browser, and here there is none around the page.
FULL_SCREEN = """addEventListener('keydown', (event) => {
  if (event.key !== 'F11') return;
  event.preventDefault();
  event.stopImmediatePropagation();
  if (!event.repeat) pywebview.api.full_screen();
}, true);"""
TEXTS = {
    "en": {"taken": "The game cannot start: port {port} of this computer is in use. Is it running already?",
           "missing": "The folder \"game\" is missing. Unpack the whole archive and start the program from the folder it makes.",
           "browser": "The game runs in your browser now. When you have finished playing, close this message.",
           "quit": "Do you want to leave the game? What you have not saved is lost."},
    "de": {"taken": "Das Spiel kann nicht starten: Port {port} dieses Rechners ist belegt. Läuft es schon?",
           "missing": "Der Ordner \"game\" fehlt. Entpackt das ganze Archiv und startet das Programm aus dem Ordner, der dabei entsteht.",
           "browser": "Das Spiel läuft jetzt in Eurem Browser. Schließt diese Meldung, wenn Ihr fertig gespielt habt.",
           "quit": "Wollt Ihr das Spiel verlassen? Was nicht gespeichert ist, geht verloren."},
}
GERMAN = 0x07


class Page:
    """What the page can ask of its window."""

    def full_screen(self):
        import webview

        webview.windows[0].toggle_fullscreen()


def texts():
    language = ctypes.windll.kernel32.GetUserDefaultUILanguage() & 0x3FF
    return TEXTS["de" if language == GERMAN else "en"]


def say(text):
    """Shows a message and waits until it is closed."""
    ctypes.windll.user32.MessageBoxW(None, text, TITLE, 0x40)


def has_webview2():
    for root, folder in ((winreg.HKEY_LOCAL_MACHINE, r"SOFTWARE\WOW6432Node"), (winreg.HKEY_LOCAL_MACHINE, "SOFTWARE"), (winreg.HKEY_CURRENT_USER, "SOFTWARE")):
        try:
            with winreg.OpenKey(root, rf"{folder}\{WEBVIEW2}") as key:
                if winreg.QueryValueEx(key, "pv")[0] not in ("", "0.0.0.0"):
                    return True
        except OSError:
            pass
    return False


def show(address):
    """The window of the game; comes back when it is closed."""
    import webview

    webview.settings["ALLOW_DOWNLOADS"] = True
    window = webview.create_window(TITLE, address, js_api=Page(), width=1280, height=960, min_size=(640, 480),
                                   background_color="#200800", confirm_close=True, localization={"global.quitConfirmation": texts()["quit"]})
    window.events.shown += window.maximize
    window.events.loaded += lambda: window.evaluate_js(FULL_SCREEN)
    webview.start(gui="edgechromium", private_mode=False, storage_path=str(STORE))


def main():
    if not (SITE / "index.html").is_file():
        return say(texts()["missing"])
    try:
        server = play_server.open_server(PORT, str(SITE))
    except OSError:
        return say(texts()["taken"].format(port=PORT))
    threading.Thread(target=server.serve_forever, daemon=True).start()
    address = f"http://{play_server.HOST}:{PORT}/index.html"
    if has_webview2():
        show(address)
    else:
        webbrowser.open(address)
        say(texts()["browser"])


if __name__ == "__main__":
    main()
