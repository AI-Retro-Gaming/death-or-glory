"""Tests of the files play_server.py serves: python tools/test_play_server.py. The public game is a small server that is
made up here."""

import http.client
import tempfile
import threading
import unittest
from functools import partial
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path

import play_server

PAGE = b"<title>Game</title>"


class MadeUpGame(BaseHTTPRequestHandler):
    """Keeps in `server.asked` what it is asked for: (path, headers)."""

    protocol_version = "HTTP/1.1"

    def do_GET(self):
        self.server.asked.append((self.path, dict(self.headers)))
        if self.path == "/game/chunks.bin":
            self.send_response(200)
            self.send_header("Transfer-Encoding", "chunked")
            self.end_headers()
            self.wfile.write(b"3\r\nabc\r\n2\r\nde\r\n0\r\n\r\n")
            return
        status = 304 if self.headers.get("If-None-Match") == '"1"' else 200 if self.path == "/game/index.html" else 404
        body = PAGE if status == 200 else b""
        self.send_response(status)
        self.send_header("Content-Type", "text/html")
        self.send_header("ETag", '"1"')
        self.send_header("X-Other", "stays here")
        self.send_header("Content-Length", str(len(body)))
        self.end_headers()
        self.wfile.write(body)

    def log_message(self, *_):
        pass


class PlayServerTest(unittest.TestCase):
    def serve(self, server):
        threading.Thread(target=server.serve_forever, args=(0.05,), daemon=True).start()
        self.addCleanup(server.server_close)
        self.addCleanup(server.shutdown)
        return server

    def connect(self, site):
        handler = partial(play_server.Handler, exchange=play_server.Exchange(), plan=None, site=site)
        server = self.serve(play_server.Server(("127.0.0.1", 0), handler))
        connection = http.client.HTTPConnection("127.0.0.1", server.server_address[1], timeout=10)
        self.addCleanup(connection.close)
        return connection

    def get(self, connection, path, **headers):
        """(status, headers, body) of an answer."""
        connection.request("GET", path, headers={name.replace("_", "-"): value for name, value in headers.items()})
        answer = connection.getresponse()
        return answer.status, answer.headers, answer.read()

    def remote(self):
        game = self.serve(ThreadingHTTPServer(("127.0.0.1", 0), MadeUpGame))
        game.asked = []
        return game, "http://127.0.0.1:%d/game" % game.server_address[1]

    def test_the_game_of_an_address(self):
        game, address = self.remote()
        connection = self.connect(address)
        status, headers, body = self.get(connection, "/?agent", Cookie="secret", Accept_Encoding="gzip")
        self.assertEqual((status, body, headers["ETag"], headers["X-Other"]), (200, PAGE, '"1"', None))
        self.assertEqual(headers["Cache-Control"], "no-cache")
        path, asked = game.asked[0]
        self.assertEqual((path, asked.get("Accept-Encoding"), asked.get("Cookie")), ("/game/index.html", "gzip", None))
        self.assertEqual(self.get(connection, "/index.html", If_None_Match='"1"')[0], 304)
        self.assertEqual(self.get(connection, "/missing.js")[0], 404)
        self.assertEqual(self.get(connection, "/chunks.bin")[2], b"abcde")

    def test_an_address_nobody_answers_at(self):
        with ThreadingHTTPServer(("127.0.0.1", 0), MadeUpGame) as gone:
            port = gone.server_address[1]
        self.assertEqual(self.get(self.connect(f"http://127.0.0.1:{port}"), "/index.html")[0], 502)

    def test_pages_of_other_sites(self):
        game, address = self.remote()
        self.assertEqual(self.get(self.connect(address), "/index.html", Host="example.com")[0], 403)
        self.assertEqual(game.asked, [])

    def test_the_game_of_a_folder(self):
        folder = tempfile.TemporaryDirectory()
        self.addCleanup(folder.cleanup)
        (Path(folder.name) / "index.html").write_bytes(PAGE)
        (Path(folder.name) / "app.js").write_bytes(b"")
        connection = self.connect(folder.name)
        status, _, body = self.get(connection, "/")
        self.assertEqual((status, body), (200, PAGE))
        self.assertEqual(self.get(connection, "/app.js")[1]["Content-Type"], "text/javascript")

    def test_a_port_is_never_shared(self):
        first = self.serve(play_server.open_server(0, "http://127.0.0.1"))
        with self.assertRaises(OSError):
            play_server.open_server(first.server_address[1], "http://127.0.0.1")


if __name__ == "__main__":
    unittest.main()
