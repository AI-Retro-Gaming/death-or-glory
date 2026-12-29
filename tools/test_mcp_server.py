"""Tests of mcp_server.py: python tools/test_mcp_server.py. The game is a small server that is made up here."""

import json
import subprocess
import sys
import threading
import unittest
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path

SCRIPT = Path(__file__).resolve().parent / "mcp_server.py"
VERSION = "io.modelcontextprotocol/protocolVersion"


class MadeUpGame(BaseHTTPRequestHandler):
    """Answers with what it has been told; an order "slow" takes until `go_on` is set."""

    go_on = threading.Event()

    def do_POST(self):
        said = json.loads(self.rfile.read(int(self.headers["Content-Length"])))
        if said.get("orders") == ["slow"]:
            self.go_on.wait(10)
        wrong = "order" in said
        answer = {"ok": False, "error": "Unknown parameter: order"} if wrong else {"ok": True, "kind": "question", "text": f"Grüße, {self.path} {json.dumps(said)}"}
        body = json.dumps(answer).encode()
        self.send_response(200)
        self.send_header("Content-Length", str(len(body)))
        self.end_headers()
        self.wfile.write(body)

    def log_message(self, *_):
        pass


class McpServerTest(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.game = ThreadingHTTPServer(("127.0.0.1", 0), MadeUpGame)
        threading.Thread(target=cls.game.serve_forever, daemon=True).start()

    @classmethod
    def tearDownClass(cls):
        cls.game.shutdown()
        cls.game.server_close()

    def setUp(self):
        self.server = self.start(self.game.server_address[1])

    def start(self, port):
        server = subprocess.Popen([sys.executable, SCRIPT, "--port", str(port), "--wait", "7"], stdin=subprocess.PIPE, stdout=subprocess.PIPE)
        self.addCleanup(self.close, server)
        return server

    @staticmethod
    def close(server):
        server.stdin.close()
        server.wait(10)
        server.stdout.close()

    def send(self, message):
        self.server.stdin.write((message if isinstance(message, str) else json.dumps(message)).encode() + b"\n")
        self.server.stdin.flush()

    def read(self):
        return json.loads(self.server.stdout.readline())

    def ask(self, method, params=None, number=1):
        self.send({"jsonrpc": "2.0", "id": number, "method": method, "params": params or {}})
        reply = self.read()
        self.assertEqual((reply["jsonrpc"], reply["id"]), ("2.0", number))
        return reply

    def test_with_a_handshake(self):
        begun = self.ask("initialize", {"protocolVersion": "2025-06-18", "capabilities": {}, "clientInfo": {"name": "test", "version": "1"}})["result"]
        self.assertEqual((begun["protocolVersion"], begun["serverInfo"]["name"]), ("2025-06-18", "death-or-glory"))
        self.assertIn("tools", begun["capabilities"])
        self.send({"jsonrpc": "2.0", "method": "notifications/initialized"})
        self.assertEqual(self.ask("ping")["result"], {})
        tool, = self.ask("tools/list")["result"]["tools"]
        self.assertEqual((tool["name"], tool["inputSchema"]["type"]), ("play", "object"))
        called = self.ask("tools/call", {"name": "play", "arguments": {"orders": ["rest 9"]}}, "a")["result"]
        self.assertFalse(called["isError"])
        self.assertEqual(called["content"], [{"type": "text", "text": 'Grüße, /api/play {"wait": 7.0, "orders": ["rest 9"]}'}])
        self.assertEqual(self.ask("initialize", {"protocolVersion": "2020-01-01"})["result"]["protocolVersion"], "2025-11-25")

    def test_every_request_for_itself(self):
        meta = {"_meta": {VERSION: "2026-07-28", "io.modelcontextprotocol/clientCapabilities": {}}}
        for method in "server/discover", "tools/list", "tools/call":
            result = self.ask(method, {**meta, "name": "play"})["result"]
            self.assertEqual(result["resultType"], "complete")
            self.assertEqual(result["_meta"]["io.modelcontextprotocol/serverInfo"]["name"], "death-or-glory")
            if method != "tools/call":
                self.assertEqual((result["cacheScope"], result["ttlMs"] > 0), ("public", True))
        self.assertEqual(self.ask("server/discover", meta)["result"]["supportedVersions"], ["2026-07-28"])
        error = self.ask("tools/list", {"_meta": {VERSION: "1900-01-01"}})["error"]
        self.assertEqual((error["code"], error["data"]["requested"]), (-32022, "1900-01-01"))
        self.assertIn("2026-07-28", error["data"]["supported"])

    def test_mistakes(self):
        self.assertEqual(self.ask("prompts/list")["error"]["code"], -32601)
        self.assertEqual(self.ask("tools/call", {"name": "win"})["error"]["code"], -32602)
        wrong = self.ask("tools/call", {"name": "play", "arguments": {"order": []}})["result"]
        self.assertEqual((wrong["isError"], wrong["content"][0]["text"]), (True, "Unknown parameter: order"))
        self.send("{nonsense")
        self.assertEqual(self.read()["error"]["code"], -32700)
        self.send("7")
        self.assertEqual(self.read()["error"]["code"], -32700)

    def test_a_long_call(self):
        MadeUpGame.go_on.clear()
        for number in 1, 2:
            self.send({"jsonrpc": "2.0", "id": number, "method": "tools/call", "params": {"name": "play", "arguments": {"orders": ["slow"]}}})
        self.assertEqual(self.ask("ping", number=3)["result"], {})
        self.send({"jsonrpc": "2.0", "method": "notifications/cancelled", "params": {"requestId": 1}})
        self.assertEqual(self.ask("ping", number=4)["result"], {})
        MadeUpGame.go_on.set()
        self.assertEqual(self.read()["id"], 2)
        self.assertEqual(self.ask("ping", number=5)["result"], {})

    def test_no_game(self):
        self.server = self.start(1)
        told = self.ask("tools/call", {"name": "play"})["result"]
        self.assertTrue(told["isError"])
        self.assertIn("--agent-api", told["content"][0]["text"])


if __name__ == "__main__":
    unittest.main()
