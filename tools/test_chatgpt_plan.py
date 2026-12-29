"""Tests of chatgpt_plan.py and of what play_server.py makes of it: python tools/test_chatgpt_plan.py. OpenAI is a small
server that is made up here."""

import base64
import concurrent.futures
import hashlib
import json
import secrets
import tempfile
import threading
import time
import unittest
import urllib.error
import urllib.parse
import urllib.request
from functools import partial
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path

import chatgpt_plan
import play_server


def _prime(bits):
    """A number that is prime for all a test can tell (Miller and Rabin)."""
    while True:
        n = secrets.randbits(bits) | 3 << (bits - 2) | 1
        if all(n % small for small in (3, 5, 7, 11, 13)) and n % 65537 != 1 and all(_passes(n, secrets.randbelow(n - 3) + 2) for _ in range(20)):
            return n


def _passes(n, base):
    twos = ((n - 1) & -(n - 1)).bit_length() - 1
    x = pow(base, (n - 1) >> twos, n)
    if x in (1, n - 1):
        return True
    for _ in range(twos - 1):
        x = x * x % n
        if x == n - 1:
            return True
    return False


class Key:
    def __init__(self):
        p, q = _prime(512), _prime(512)
        self.n = p * q
        self._d = pow(65537, -1, (p - 1) * (q - 1))

    def public(self):
        return {"kty": "RSA", "kid": "k1", "n": _b64(self.n.to_bytes(128, "big")), "e": "AQAB"}

    def sign(self, claims):
        text = f"{_b64(json.dumps({'alg': 'RS256', 'kid': 'k1'}).encode())}.{_b64(json.dumps(claims).encode())}"
        end = chatgpt_plan.SHA256 + hashlib.sha256(text.encode()).digest()
        padded = b"\0\1" + b"\xff" * (128 - len(end) - 3) + b"\0" + end
        signature = pow(int.from_bytes(padded, "big"), self._d, self.n).to_bytes(128, "big")
        return f"{text}.{_b64(signature)}"


def _b64(data):
    return base64.urlsafe_b64encode(data).rstrip(b"=").decode()


KEY, OTHER_KEY = Key(), Key()


class MadeUpOpenAI(BaseHTTPRequestHandler):
    """Keeps in `server` what it is asked, and answers as the test has set it."""

    def do_GET(self):
        world = self.server
        if self.path == "/.well-known/openid-configuration":
            self.reply(200, {"jwks_uri": f"{world.address}/keys", "revocation_endpoint": f"{world.address}/revoke"})
        elif self.path == "/keys":
            self.reply(200, {"keys": [KEY.public()]})
        elif self.path == "/v1/models" and self.is_allowed():
            self.reply(200, {"models": [{"slug": "big", "visibility": "list"}, {"slug": "secret", "visibility": "hide"}, {"slug": "able", "visibility": "list"}]})

    def do_POST(self):
        world = self.server
        body = self.rfile.read(int(self.headers["Content-Length"]))
        if self.path == "/v1/responses":
            if self.is_allowed():
                world.questions.append(json.loads(body))
                self.reply(world.status, world.stream)
            return
        form = dict(urllib.parse.parse_qsl(body.decode()))
        world.forms.append((self.path, form))
        if self.path == "/revoke":
            self.reply(world.status, {})
        elif form.get("refresh_token", world.refresh) != world.refresh:
            self.reply(400, {"error": "invalid_grant", "error_description": "spent"})
        else:
            world.count += 1
            world.refresh = f"refresh-{world.count}"
            world.access = f"access-{world.count}"
            got = {"access_token": world.access, "refresh_token": world.refresh, "expires_in": world.lasts, "scope": world.scope}
            self.reply(200, got if "refresh_token" in form else {**got, "id_token": world.key.sign(world.claims)})

    def is_allowed(self):
        if self.headers["Authorization"] == f"Bearer {self.server.access}":
            return True
        self.reply(401, {"detail": "who is that?"})
        return False

    def reply(self, status, what):
        body = what.encode() if isinstance(what, str) else json.dumps(what).encode()
        self.send_response(status)
        self.send_header("Content-Length", str(len(body)))
        self.end_headers()
        self.wfile.write(body)

    def log_message(self, *_):
        pass


def stream(*events):
    return "".join(f"event: {event['type']}\ndata: {json.dumps(event)}\n\n" for event in events)


HELLO = (
    {"type": "response.created", "response": {}},
    {"type": "response.output_text.delta", "delta": "Nach "},
    {"type": "response.output_text.delta", "delta": "Süden"},
    {"type": "response.completed", "response": {"usage": {"input_tokens": 12, "output_tokens": 3}}},
)
QUESTION = {"model": "big", "messages": [{"role": "system", "content": "Rules"}, {"role": "user", "content": "Where to?"}]}


class ChatGptPlanTest(unittest.TestCase):
    def setUp(self):
        self.world = self.serve(ThreadingHTTPServer(("127.0.0.1", 0), MadeUpOpenAI))
        self.world.address = "http://127.0.0.1:%d" % self.world.server_address[1]
        self.world.forms, self.world.questions = [], []
        self.world.count, self.world.lasts, self.world.status, self.world.stream = 0, 3600, 200, stream(*HELLO)
        self.world.refresh = self.world.access = ""
        self.world.scope, self.world.key = chatgpt_plan.SCOPES, KEY
        folder = tempfile.TemporaryDirectory()
        self.addCleanup(folder.cleanup)
        self.file = Path(folder.name) / "new" / "chatgpt.json"
        plan = chatgpt_plan.Plan(self.file, self.world.address, f"{self.world.address}/v1")
        handler = partial(play_server.Handler, exchange=play_server.Exchange(), plan=plan, site=folder.name)
        self.server = self.serve(play_server.Server(("127.0.0.1", 0), handler))
        self.home = "http://127.0.0.1:%d" % self.server.server_address[1]

    def serve(self, server):
        threading.Thread(target=server.serve_forever, args=(0.05,), daemon=True).start()
        self.addCleanup(server.server_close)
        self.addCleanup(server.shutdown)
        return server

    def call(self, path, body=None, **headers):
        """(status, text or JSON, headers) of an answer; redirects are not followed."""
        headers = {name.replace("_", "-"): value for name, value in headers.items()}
        request = urllib.request.Request(self.home + path, None if body is None else json.dumps(body).encode(), {"Content-Type": "application/json", **headers})
        try:
            reply = urllib.request.build_opener(chatgpt_plan.Net._Stay).open(request, timeout=10)
        except urllib.error.HTTPError as error:
            reply = error
        with reply:
            text = reply.read().decode()
            return reply.status, json.loads(text) if "json" in reply.headers.get("Content-Type", "") else text, reply.headers

    def begin(self, path="/plan/sign_in"):
        """What OpenAI's page is asked for."""
        status, _, headers = self.call(path)
        self.assertEqual(status, 303)
        address = urllib.parse.urlsplit(headers["Location"])
        self.assertEqual(address.path, "/api/accounts/authorize")
        return dict(urllib.parse.parse_qsl(address.query))

    def come_back(self, asked, client="oaiapp_1", claims=None, **query):
        self.world.claims = {"iss": self.world.address, "aud": client, "exp": time.time() + 600, "nonce": asked["nonce"], "sub": "s1", "email": "a@example.com", **(claims or {})}
        query = {"code": "c1", "state": asked["state"], "client_id": client, **query}
        # The browser says that the way led over another site.
        return self.call("/auth/callback?" + urllib.parse.urlencode(query), Sec_Fetch_Site="cross-site")

    def sign_in(self):
        status, page, _ = self.come_back(self.begin())
        self.assertEqual(status, 200)
        return page

    def ask(self):
        return self.call("/plan/v1/chat/completions", QUESTION)

    def test_the_first_sign_in(self):
        self.assertEqual(self.call("/plan/state")[1], {"signed_in": False, "known": False, "account": ""})
        self.assertEqual(self.ask()[0], 401)
        asked = self.begin()
        self.assertEqual((asked["client_id"], asked["agent_name_hint"]), ("dynamic_agent_client", "Death or Glory"))
        self.assertTrue(asked["ext_agent_host_id"].startswith("urn:uuid:"))
        self.assertEqual(asked["redirect_uri"], f"{self.home}/auth/callback")
        self.assertIn("chatgpt.tokens.use.direct", asked["scope"].split())
        _, page, _ = self.come_back(asked)
        self.assertIn("You're using your ChatGPT plan", page)
        self.assertIn("Got it", page)
        form = self.world.forms[0][1]
        self.assertEqual((form["client_id"], form["code"], form["resource"]), ("oaiapp_1", "c1", "https://api.openai.com/v1"))
        self.assertEqual(_b64(hashlib.sha256(form["code_verifier"].encode()).digest()), asked["code_challenge"])
        self.assertEqual(self.call("/plan/state")[1], {"signed_in": True, "known": True, "account": "a@example.com"})

    def test_models_and_answers(self):
        self.sign_in()
        self.assertEqual(self.call("/plan/v1/models")[1], {"data": [{"id": "big"}, {"id": "able"}]})
        status, answer, _ = self.ask()
        self.assertEqual((status, answer["choices"][0]["message"]["content"]), (200, "Nach Süden"))
        self.assertEqual(answer["usage"], {"prompt_tokens": 12, "completion_tokens": 3})
        self.assertEqual(self.world.questions[0], {"model": "big", "instructions": "Rules", "input": [{"role": "user", "content": "Where to?"}], "store": False, "stream": True})

    def test_the_permission_is_renewed(self):
        self.world.lasts = 60
        self.sign_in()
        self.world.lasts = 3600
        with concurrent.futures.ThreadPoolExecutor() as pool:
            self.assertEqual([got[0] for got in pool.map(lambda _: self.ask(), range(4))], [200] * 4)
        self.assertEqual([form["grant_type"] for _, form in self.world.forms], ["authorization_code", "refresh_token"])
        self.assertIn("refresh-2", self.file.read_text())

    def test_the_sign_in_has_ended(self):
        self.world.lasts = 0
        self.sign_in()
        self.world.refresh = "another"
        self.assertEqual(self.ask()[0], 401)
        self.assertEqual(self.call("/plan/state")[1], {"signed_in": False, "known": True, "account": "a@example.com"})

    def test_the_file(self):
        self.sign_in()
        self.assertTrue(chatgpt_plan.Plan(self.file).state()["signed_in"], "after a new start")
        self.assertEqual([file.name for file in self.file.parent.iterdir()], ["chatgpt.json"])
        self.file.write_text("{half")
        self.assertFalse(chatgpt_plan.Plan(self.file).state()["known"])

    def test_what_goes_wrong_with_an_answer(self):
        self.sign_in()
        limit = {"code": "subscription_sharing_usage_limit_exceeded", "message": "limit"}
        for status, told, wanted, words in (
            (429, json.dumps({"error": limit}), 402, "chatgpt.com/settings/usage"),
            (200, stream(HELLO[1], {"type": "response.failed", "response": {"error": limit}}), 402, "chatgpt.com/settings/usage"),
            (503, json.dumps({"detail": "later"}), 503, "later"),
            (200, stream(HELLO[1], {"type": "response.incomplete", "response": {"incomplete_details": {"reason": "too long"}}}), 502, "too long"),
            (200, stream(HELLO[1]), 502, "broken off"),
            (200, "data: {nonsense\n\n", 502, "Not understood"),
            (302, "", 502, "somewhere else"),
        ):
            self.world.status, self.world.stream = status, told
            got, answer, _ = self.ask()
            self.assertEqual(got, wanted)
            self.assertIn(words, answer["error"]["message"])

    def test_signing_out_and_in_again(self):
        self.assertIn("Got it", self.sign_in())
        self.assertEqual(self.call("/plan/sign_out", {})[1], {"confirmed": True})
        self.assertEqual(self.world.forms[-1], ("/revoke", {"token": "refresh-1", "token_type_hint": "refresh_token", "client_id": "oaiapp_1"}))
        self.assertNotRegex(self.file.read_text(), "refresh-|access-")
        asked = self.begin("/plan/sign_in?lang=de")
        self.assertEqual((asked["client_id"], asked["login_hint"]), ("oaiapp_1", "a@example.com"))
        self.assertNotIn("agent_name_hint", asked)
        self.assertIn("Angemeldet", self.come_back(asked)[1])
        self.world.status = 503
        self.assertEqual(self.call("/plan/sign_out", {})[1], {"confirmed": False})
        self.assertFalse(self.call("/plan/state")[1]["signed_in"])
        other = self.begin("/plan/sign_in?other=1")
        self.assertEqual((other["client_id"], other["ext_agent_host_id"]), ("dynamic_agent_client", asked["ext_agent_host_id"]))
        self.assertIn("Got it", self.come_back(other, "oaiapp_2", {"sub": "s2", "email": "b@example.com"})[1])
        self.assertEqual(self.call("/plan/state")[1]["account"], "b@example.com")

    def test_answers_that_are_not_trusted(self):
        for wrong in (
            {"claims": {"nonce": "old"}}, {"claims": {"aud": "someone"}}, {"claims": {"iss": "https://example.com"}}, {"claims": {"exp": 1}},
            {"state": "guessed"}, {"iss": "https://example.com"}, {"error": "access_denied"}, {"client": "dynamic_agent_client"},
        ):
            self.assertGreaterEqual(self.come_back(self.begin(), **wrong)[0], 400, wrong)
        self.world.key = OTHER_KEY
        self.assertEqual(self.come_back(self.begin())[0], 502)
        self.world.key, self.world.scope = KEY, "openid email"
        self.assertEqual(self.come_back(self.begin())[0], 403)
        self.assertFalse(self.call("/plan/state")[1]["signed_in"])
        self.world.scope = chatgpt_plan.SCOPES
        asked = self.begin()
        self.assertEqual(self.come_back(asked)[0], 200)
        self.assertEqual(self.come_back(asked)[0], 400, "a second time")
        self.assertEqual(self.come_back(self.begin(), claims={"sub": "s2"})[0], 403, "another account")
        self.assertEqual(self.come_back(self.begin(), client="oaiapp_2")[0], 400, "another client")
        self.assertEqual(self.call("/plan/state")[1]["account"], "a@example.com")

    def test_pages_of_other_sites(self):
        self.sign_in()
        for headers in {"Origin": "https://example.com"}, {"Origin": "null"}, {"Sec_Fetch_Site": "cross-site"}, {"Sec_Fetch_Site": "same-site"}, {"Host": "example.com"}:
            for path, body in ("/plan/state", None), ("/plan/sign_in", None), ("/plan/v1/chat/completions", QUESTION), ("/plan/sign_out", {}), ("/agent/answer?id=1&code=200", {}):
                self.assertEqual(self.call(path, body, **headers)[0], 403, (path, headers))
        self.assertEqual(self.call("/plan/state", Sec_Fetch_Site="same-origin", Origin=self.home)[0], 200)
        self.assertEqual(self.world.questions, [])


if __name__ == "__main__":
    unittest.main()
