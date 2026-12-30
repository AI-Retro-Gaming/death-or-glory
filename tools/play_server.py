"""Serves the web version of the game to the browser of this computer, for what a page on the internet cannot do.

    python tools/play_server.py --open [--port 7780] [--site FOLDER or ADDRESS]

The game is the one in build/web when tools/build_web.py has made it, otherwise the public one, whose files are fetched
when the page asks for them. The server answers this computer only.

A language model can play on the ChatGPT plan of the player, who signs in on OpenAI's page: in the game "Your model",
service "ChatGPT plan" (chatgpt_plan.py). For this Python 3.9 is enough, and nothing has to be installed.

A program can play while a person watches: open http://127.0.0.1:7780/index.html?agent in the browser. The program finds
the agent API of the game at the same address (GET http://127.0.0.1:7780/api/schema describes it): a request waits here
until the page fetches it, and is answered with what the page brings back. {"action": "watch"} makes the page show every
action at a pace a person can follow.
"""

import argparse
import html
import http.client
import itertools
import json
import os
import queue
import urllib.parse
import webbrowser
from functools import partial
from http.server import SimpleHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path

from chatgpt_plan import Plan, Refused

HOST = "127.0.0.1"
PUBLIC = "https://pub-8f298a83c5c54cf889ff524304f61b83.r2.dev"
BUILD = Path(__file__).resolve().parent.parent / "build" / "web"
# What Windows believes about these endings can be anything; a browser runs no script that is called a text.
TYPES = {".js": "text/javascript", ".mjs": "text/javascript", ".wasm": "application/wasm", ".json": "application/json", ".css": "text/css",
         ".html": "text/html", ".svg": "image/svg+xml", ".webp": "image/webp", ".ogg": "audio/ogg", ".wav": "audio/wav"}
# So long a page waits for the next request before it asks again, and a program for its answer; seconds.
NEXT_WAIT = 20
ANSWER_WAIT = 960
# So long the public game may take for a piece of a file; seconds.
FILE_WAIT = 60
# What is passed on between the browser and the public game: the browser keeps files and asks whether they have changed.
PASSED_TO = ("Accept-Encoding", "If-Modified-Since", "If-None-Match", "If-Range", "Range")
PASSED_BACK = ("Accept-Ranges", "Content-Encoding", "Content-Length", "Content-Range", "Content-Type", "ETag", "Last-Modified")
MAX_BODY = 1 << 24
# Where OpenAI sends the player back to.
CALLBACK = "/auth/callback"
# Addresses only the game and programs use, never a page of another site.
CLOSED = ("/api/", "/agent/", "/plan/")
# What the player reads after the sign-in: title, text, button. NEW is seen once.
NEW = {
    "en": ("You're using your ChatGPT plan", "The language model in Death or Glory now answers with the usage included in your ChatGPT plan. You can manage it in the settings of ChatGPT.", "Got it"),
    "de": ("Ihr nutzt Euren ChatGPT-Tarif", "Das Sprachmodell in Death or Glory antwortet jetzt mit der Nutzung, die in Eurem ChatGPT-Tarif enthalten ist. Ihr verwaltet sie in den Einstellungen von ChatGPT.", "Verstanden"),
}
BACK = {
    "en": ("Signed in", "The language model in Death or Glory uses your ChatGPT plan.", "Back to the game"),
    "de": ("Angemeldet", "Das Sprachmodell in Death or Glory nutzt Euren ChatGPT-Tarif.", "Zurück zum Spiel"),
}
FAILED = {"en": ("Not signed in", "Back to the game"), "de": ("Nicht angemeldet", "Zurück zum Spiel")}
USAGE = {"en": "Manage usage", "de": "Nutzung verwalten"}
PAGE = """<!doctype html><html lang="{language}"><meta charset="utf-8"><title>{title}</title>
<style>body{{font:20px/1.5 Georgia,serif;background:#17130c;color:#f3e6c4;max-width:34em;margin:18vh auto;padding:0 1em}}
a{{color:inherit}}button{{font:inherit;padding:.3em 1.2em;margin-right:1em}}</style>
<h1>{title}</h1><p>{text}</p><p><button onclick="window.close()">{button}</button>
<a href="https://chatgpt.com/settings/usage" target="_blank" rel="noreferrer">{usage}</a></p></html>"""


class Exchange:
    """Requests on their way to the page and answers on their way back."""

    def __init__(self):
        self._ids = itertools.count(1)
        self._requests = queue.Queue()
        self._answers = {}

    def ask(self, method, target, kind, body):
        """Hands a request to the page and waits for (status, content type, body); None when no answer comes."""
        request = {"id": next(self._ids), "method": method, "target": target, "type": kind, "body": body}
        answer = self._answers[request["id"]] = queue.Queue()
        self._requests.put(request)
        try:
            return answer.get(timeout=ANSWER_WAIT)
        except queue.Empty:
            return None
        finally:
            del self._answers[request["id"]]

    def next(self):
        try:
            return self._requests.get(timeout=NEXT_WAIT)
        except queue.Empty:
            return None

    def answer(self, request_id, answer):
        if request_id in self._answers:
            self._answers[request_id].put(answer)


class Remote:
    """The files of the game at an address, over a connection that stays open."""

    def __init__(self, address):
        parts = urllib.parse.urlsplit(address)
        kind = http.client.HTTPSConnection if parts.scheme == "https" else http.client.HTTPConnection
        self._connection = kind(parts.netloc, timeout=FILE_WAIT)
        self._folder = parts.path.rstrip("/")

    def get(self, path, headers):
        """The answer for a file. A connection the other side has closed in the meantime is opened again."""
        for is_last in (False, True):
            try:
                self._connection.request("GET", self._folder + path, headers=headers)
                return self._connection.getresponse()
            except (http.client.HTTPException, ConnectionError):
                self._connection.close()
                if is_last:
                    raise

    def close(self):
        self._connection.close()


class Handler(SimpleHTTPRequestHandler):
    protocol_version = "HTTP/1.1"
    extensions_map = {**SimpleHTTPRequestHandler.extensions_map, **TYPES}

    def __init__(self, *args, exchange, plan, site, **kwargs):
        self._exchange = exchange
        self._plan = plan
        self._remote = Remote(site) if is_address(site) else None
        try:
            super().__init__(*args, directory=None if self._remote else site, **kwargs)
        finally:
            if self._remote:
                self._remote.close()

    def do_GET(self):
        if self._is_foreign():
            return
        path = urllib.parse.urlsplit(self.path).path
        if path.startswith("/api/"):
            self._ask("")
        elif path == "/agent/next":
            request = self._exchange.next()
            self._reply(204 if request is None else 200, "application/json", json.dumps(request).encode() if request else b"")
        elif path == CALLBACK:
            self._welcome(self._query())
        elif path == "/plan/sign_in":
            self._send_to_sign_in(self._query())
        elif path == "/plan/state":
            self._tell(self._plan.state)
        elif path == "/plan/v1/models":
            self._tell(self._plan.models)
        elif self._remote:
            self._pass_on("/index.html" if path == "/" else path)
        else:
            super().do_GET()

    def do_HEAD(self):
        if self._remote:
            self._refuse(405, "GET only")
        else:
            super().do_HEAD()

    def do_POST(self):
        if self._is_foreign():
            return
        size = int(self.headers.get("Content-Length", 0))
        if size > MAX_BODY:
            self.close_connection = True
            self._refuse(413, "The body is too large")
            return
        body = self.rfile.read(size)
        path = urllib.parse.urlsplit(self.path).path
        if path == "/agent/answer":
            query = self._query()
            self._exchange.answer(int(query["id"]), (int(query["code"]), self.headers.get("Content-Type", ""), body))
            self._reply(204, "text/plain", b"")
        elif path.startswith("/api/"):
            self._ask(body.decode("utf-8", "replace"))
        elif path == "/plan/sign_out":
            self._tell(lambda: {"confirmed": self._plan.sign_out()})
        elif path == "/plan/v1/chat/completions":
            self._tell(lambda: self._plan.answer(json.loads(body)))
        else:
            self._refuse(404, "Unknown address")

    def _ask(self, body):
        answer = self._exchange.ask(self.command, self.path, self.headers.get("Content-Type", ""), body)
        if answer is None:
            self._refuse(504, "No answer: is the game open in a browser, at /index.html?agent?")
        else:
            self._reply(*answer)

    def _pass_on(self, path):
        """Answers with a file of the public game."""
        try:
            answer = self._remote.get(path, {name: self.headers[name] for name in PASSED_TO if name in self.headers})
        except (http.client.HTTPException, OSError) as error:
            self._refuse(502, f"The game cannot be fetched: {error}")
            return
        self.send_response(answer.status)
        for name in PASSED_BACK:
            if name in answer.headers:
                self.send_header(name, answer.headers[name])
        if answer.length is None:
            self.send_header("Connection", "close")
        self.end_headers()
        while piece := answer.read(1 << 16):
            self.wfile.write(piece)

    def _query(self):
        return dict(urllib.parse.parse_qsl(urllib.parse.urlsplit(self.path).query))

    def _tell(self, ask):
        """Answers with what the ChatGPT plan says."""
        try:
            self._reply(200, "application/json", json.dumps(ask()).encode())
        except Refused as refused:
            self._reply(refused.status, "application/json", json.dumps({"error": {"message": str(refused), "code": refused.code}}).encode())
        except (ValueError, KeyError, TypeError) as error:
            self._reply(502, "application/json", json.dumps({"error": {"message": f"Not understood: {error!r}"}}).encode())

    def _send_to_sign_in(self, query):
        self.server.language = "de" if query.get("lang") == "de" else "en"
        callback = f"http://{HOST}:{self.server.server_address[1]}{CALLBACK}"
        self.send_response(303)
        self.send_header("Location", self._plan.sign_in(callback, query.get("other") == "1"))
        self.send_header("Content-Length", "0")
        self.end_headers()

    def _welcome(self, query):
        """The player comes back from OpenAI's page."""
        language = self.server.language
        status = 200
        try:
            title, text, button = (NEW if self._plan.finish(query) else BACK)[language]
        except Refused as refused:
            status = refused.status
            title, button = FAILED[language]
            text = str(refused)
        page = PAGE.format(language=language, title=title, text=html.escape(text), button=button, usage=USAGE[language])
        self._reply(status, "text/html; charset=utf-8", page.encode())

    def _is_foreign(self):
        """Pages of other sites that a browser on this computer has open cannot use the server."""
        port = self.server.server_address[1]
        hosts = f"{HOST}:{port}", f"localhost:{port}"
        is_ours = self.headers.get("Host", "").lower() in hosts
        is_from_us = self.headers.get("Origin") in (None, *(f"http://{host}" for host in hosts))
        is_let_in = self.headers.get("Sec-Fetch-Site") in (None, "same-origin", "none") or not self.path.startswith(CLOSED)
        if is_ours and is_from_us and is_let_in:
            return False
        self.close_connection = True
        self._refuse(403, f"Only for http://{HOST}:{port} and programs on this computer")
        return True

    def _refuse(self, status, reason):
        self._reply(status, "application/json", json.dumps({"ok": False, "error": reason}).encode())

    def _reply(self, status, kind, body):
        self.send_response(status)
        if status != 204:
            self.send_header("Content-Type", kind)
            self.send_header("Content-Length", str(len(body)))
        self.end_headers()
        if status != 204:
            self.wfile.write(body)

    def end_headers(self):
        self.send_header("Cache-Control", "no-cache")
        super().end_headers()

    def log_message(self, *_):
        pass


class Server(ThreadingHTTPServer):
    daemon_threads = True
    # Elsewhere this only frees the port of a server that has just ended; on Windows two could share it.
    allow_reuse_address = os.name != "nt"
    # Of the page after the sign-in: the one of the game that has begun it.
    language = "en"


def is_address(site):
    return site.startswith(("http://", "https://"))


def open_server(port, site):
    """The server of the game in a folder or at an address; OSError when something else has the port."""
    return Server((HOST, port), partial(Handler, exchange=Exchange(), plan=Plan(), site=site))


def main():
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    parser.add_argument("--port", type=int, default=7780)
    parser.add_argument("--site", default=str(BUILD) if (BUILD / "index.html").exists() else PUBLIC, help="folder or address of the web version")
    parser.add_argument("--open", action="store_true", help="open the game in the browser")
    options = parser.parse_args()
    if not is_address(options.site) and not (Path(options.site) / "index.html").exists():
        parser.error(f"{options.site} holds no web version; tools/build_web.py makes it")
    try:
        server = open_server(options.port, options.site)
    except OSError as error:
        parser.error(f"port {options.port} cannot be used ({error}); is the game running already?")
    home = f"http://{HOST}:{options.port}"
    print(f"The game: {home}/index.html (from {options.site})\nFor a program that plays: {home}/index.html?agent, its API {home}/api/schema\nCtrl+C ends it.", flush=True)
    if options.open:
        webbrowser.open(f"{home}/index.html")
    try:
        server.serve_forever()
    except KeyboardInterrupt:
        pass


if __name__ == "__main__":
    main()
