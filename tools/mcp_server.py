"""Lets the player's assistant program play the game: a server for the Model Context Protocol (MCP) with one tool, "play".

    python tools/mcp_server.py [--port 7778] [--wait 45]

It needs Python 3.9 or newer and nothing else. The assistant starts it itself and talks to it over standard input and
output. In most of them an entry like this is enough:

    {"mcpServers": {"death-or-glory": {"command": "python", "args": ["C:/death-or-glory/tools/mcp_server.py"]}}}

The game has to run on the same computer: the desktop version, started with --agent-api (port 7778), or the web version
through tools/play_server.py (port 7780). Without --port the server takes the one that is there. A call waits up to --wait
seconds for the next question of the game; an assistant that gives its tools less time needs a smaller number.

It speaks the protocol of 2026-07-28, in which every request stands for itself, and the older ones, which begin with
"initialize". What the tool does is told by the game (src/app/AgentPlay.gd), its description lies in play_tool.json.
"""

import argparse
import json
import socket
import sys
import threading
import urllib.error
import urllib.request
from pathlib import Path

HOST = "127.0.0.1"
# The desktop version (AgentAPI.gd) and play_server.py.
PORTS = (7778, 7780)
TOOL = Path(__file__).resolve().parent.parent / "morgan_godot" / "data" / "play_tool.json"
# So much longer than it has been told to wait the game may take, seconds.
GRACE = 30

SERVER = {"name": "death-or-glory", "title": "Death or Glory", "version": "1.0.0"}
ABOUT = 'The tool "play" plays the fantasy tactics game "Death or Glory" that is running on this computer. Call it without parameters to begin.'
# Protocols in which every request carries its version, and those with a handshake; the newest first.
STATELESS = ["2026-07-28"]
WITH_HANDSHAKE = ["2025-11-25", "2025-06-18", "2024-11-05"]
META = "io.modelcontextprotocol/"
# So long an assistant may keep the description of the tool, milliseconds.
KEPT = 3600000

PARSE_ERROR = -32700
NO_SUCH_METHOD = -32601
WRONG_PARAMETERS = -32602
WRONG_VERSION = -32022

NO_GAME = (
    "The game is not there. It has to run on this computer: the desktop version started with --agent-api, or the web version "
    "through tools/play_server.py, open in a browser at http://127.0.0.1:7780/index.html?agent. Ask the person to start it."
)


class Refusal(Exception):
    """A request that cannot be answered: the error of the protocol."""

    def __init__(self, code, message, **data):
        super().__init__(message)
        self.error = {"code": code, "message": message, **({"data": data} if data else {})}


class Game:
    """The running game, called over its agent API."""

    def __init__(self, ports, wait):
        self._ports = ports
        self._wait = wait
        # The game is on this computer: no proxy in between.
        self._net = urllib.request.build_opener(urllib.request.ProxyHandler({}))

    def play(self, answer):
        """One call of the tool: (text, whether something went wrong)."""
        port = next(filter(self._listens, self._ports), None)
        if port is None:
            return NO_GAME, True
        request = urllib.request.Request(
            f"http://{HOST}:{port}/api/play",
            data=json.dumps({"wait": self._wait, **answer}).encode(),
            headers={"Content-Type": "application/json"},
        )
        try:
            with self._net.open(request, timeout=self._wait + GRACE) as reply:
                said = json.load(reply)
        except urllib.error.HTTPError as error:
            return f"The game answers {error.code}: {error.read().decode('utf-8', 'replace')}", True
        except (OSError, ValueError) as error:
            return f"The game does not answer ({error}). In a browser its page has to be in sight.", True
        return (said["text"], False) if said["ok"] else (said["error"], True)

    @staticmethod
    def _listens(port):
        try:
            socket.create_connection((HOST, port), timeout=1).close()
            return True
        except OSError:
            return False


class Server:
    """Answers the requests of the protocol."""

    def __init__(self, game, tool):
        self._game = game
        self._tool = tool

    def reply(self, request):
        """The reply to a request, ready to be sent."""
        params = request.get("params") or {}
        try:
            version = (params.get("_meta") or {}).get(META + "protocolVersion")
            if version is not None and version not in STATELESS:
                raise Refusal(WRONG_VERSION, "Unsupported protocol version", supported=STATELESS + WITH_HANDSHAKE, requested=version)
            result = self._answer(request.get("method"), params)
            if version is not None or request["method"] == "server/discover":
                result = {"resultType": "complete", **result, "_meta": {META + "serverInfo": SERVER}}
            return {"jsonrpc": "2.0", "id": request["id"], "result": result}
        except Refusal as refusal:
            return {"jsonrpc": "2.0", "id": request["id"], "error": refusal.error}

    def _answer(self, method, params):
        if method == "server/discover":
            return {"supportedVersions": STATELESS, "capabilities": {"tools": {}}, "instructions": ABOUT, "ttlMs": KEPT, "cacheScope": "public"}
        if method == "initialize":
            wanted = params.get("protocolVersion")
            return {
                "protocolVersion": wanted if wanted in WITH_HANDSHAKE else WITH_HANDSHAKE[0],
                "capabilities": {"tools": {}},
                "serverInfo": SERVER,
                "instructions": ABOUT,
            }
        if method == "ping":
            return {}
        if method == "tools/list":
            return {"tools": [self._tool], "ttlMs": KEPT, "cacheScope": "public"}
        if method == "tools/call":
            return self._call(params)
        raise Refusal(NO_SUCH_METHOD, f"Unknown method: {method}")

    def _call(self, params):
        if params.get("name") != self._tool["name"]:
            raise Refusal(WRONG_PARAMETERS, f"Unknown tool: {params.get('name')}")
        text, went_wrong = self._game.play(params.get("arguments") or {})
        return {"content": [{"type": "text", "text": text}], "isError": went_wrong}


class Line:
    """The messages from and to the assistant, one in a line. A call of the tool takes long: others are answered meanwhile."""

    def __init__(self, server, incoming, outgoing):
        self._server = server
        self._incoming = incoming
        self._outgoing = outgoing
        self._lock = threading.Lock()
        # Requests that are being answered and that nobody waits for any more.
        self._cancelled = set()

    def serve(self):
        """Until the assistant closes the line."""
        for text in self._incoming:
            if not text.strip():
                continue
            try:
                message = json.loads(text)
                method = message.get("method")
            except (ValueError, AttributeError):
                self._send({"jsonrpc": "2.0", "id": None, "error": {"code": PARSE_ERROR, "message": "Not a message"}})
                continue
            if method == "notifications/cancelled":
                self._cancelled.add((message.get("params") or {}).get("requestId"))
            elif method and message.get("id") is not None:
                threading.Thread(target=self._answer, args=(message,), daemon=True).start()

    def _answer(self, request):
        reply = self._server.reply(request)
        if request["id"] in self._cancelled:
            self._cancelled.discard(request["id"])
        else:
            self._send(reply)

    def _send(self, message):
        with self._lock:
            self._outgoing.write(json.dumps(message, ensure_ascii=False).encode() + b"\n")
            self._outgoing.flush()


def main():
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    parser.add_argument("--port", type=int, action="append", help="the port of the game (default: %s)" % " or ".join(map(str, PORTS)))
    parser.add_argument("--wait", type=float, default=45, help="seconds a call waits for the next question of the game")
    options = parser.parse_args()
    server = Server(Game(options.port or PORTS, options.wait), json.loads(TOOL.read_text(encoding="utf-8")))
    Line(server, sys.stdin.buffer, sys.stdout.buffer).serve()


if __name__ == "__main__":
    main()
