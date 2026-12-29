"""Lets the language model in the game answer on the ChatGPT plan of the player ("Sign in with ChatGPT"). play_server.py
offers it to the game under /plan/.

The player signs in on OpenAI's own page. What that brings is kept on this computer, in a file only its owner can read;
neither the game nor its page ever gets it. OpenAI allows this to programs with open sources that run on the player's
own computer: https://developers.openai.com/siwc/token-sharing-open-source
"""

import base64
import hashlib
import hmac
import json
import os
import secrets
import tempfile
import threading
import time
import urllib.error
import urllib.parse
import urllib.request
import uuid
from pathlib import Path

AUTH = "https://auth.openai.com"
API = "https://api.openai.com/v1"
# The name under which the player finds the game in the settings of ChatGPT.
APP = "Death or Glory"
# Stands for a game OpenAI does not know yet; the first sign-in gives it an id of its own.
UNKNOWN_CLIENT = "dynamic_agent_client"
PLAN_SCOPE = "chatgpt.tokens.use.direct"
SCOPES = f"openid profile email offline_access resource.invoke {PLAN_SCOPE}"
# What has to go when the player signs out, or when it is no longer valid.
TOKENS = ("access_token", "refresh_token")
# After these errors only a new sign-in helps.
SPENT = ("invalid_grant", "invalid_refresh_token", "token_expired", "refresh_token_expired", "refresh_token_invalidated", "refresh_token_reused")
LIMIT_REACHED = "subscription_sharing_usage_limit_exceeded"
# So long before its end a permission is renewed, and clocks may differ so much; seconds.
MARGIN = 120
# So long OpenAI may take for a short answer, and a model may think without a word; seconds.
SHORT = 30
PATIENCE = 290
# The beginning of an SHA-256 hash in a signature (RFC 8017, 9.2).
SHA256 = bytes.fromhex("3031300d060960864801650304020105000420")


class Refused(Exception):
    """Something OpenAI or the player does not allow: status and message for the game."""

    def __init__(self, status, message, code=""):
        super().__init__(message)
        self.status = status
        self.code = code


def default_file():
    home = Path(os.environ["APPDATA"]) if os.name == "nt" else Path(os.environ.get("XDG_CONFIG_HOME") or Path.home() / ".config")
    return home / "death-or-glory" / "chatgpt.json"


class Record:
    """What is known of the player's account, in a file of its own."""

    def __init__(self, file):
        self._file = file
        try:
            self.values = json.loads(file.read_text(encoding="utf-8"))
        except (OSError, ValueError):
            self.values = {}

    def write(self, **values):
        self.values = {**self.values, **values}
        self._file.parent.mkdir(parents=True, exist_ok=True)
        # mkstemp makes a file nobody else can read; it takes the place of the old one in one step.
        handle, name = tempfile.mkstemp(dir=self._file.parent)
        with os.fdopen(handle, "w", encoding="utf-8") as file:
            json.dump(self.values, file, indent=2)
        os.replace(name, self._file)

    def drop_tokens(self):
        self.write(**dict.fromkeys(TOKENS))


class Net:
    """Requests to OpenAI. No redirects: a permission goes to the address it is meant for and nowhere else."""

    class _Stay(urllib.request.HTTPRedirectHandler):
        def redirect_request(self, *_):
            return None

    def __init__(self):
        self._opener = urllib.request.build_opener(self._Stay)

    def open(self, url, data=None, wait=SHORT, **headers):
        headers = {"User-Agent": "Mozilla/5.0", **{name.replace("_", "-"): value for name, value in headers.items()}}
        try:
            return self._opener.open(urllib.request.Request(url, data, headers), timeout=wait)
        except urllib.error.HTTPError as error:
            raise self._refusal(error) from None
        except OSError as error:
            raise Refused(502, f"OpenAI cannot be reached: {error}") from None

    def json(self, url, form=None, **headers):
        data = None if form is None else urllib.parse.urlencode(form).encode()
        with self.open(url, data, **headers) as reply:
            return json.loads(reply.read() or b"{}")

    @staticmethod
    def _refusal(error):
        """The forms of an error: {"error": {"code", "message"}}, {"error": code, "error_description"}, {"detail"}."""
        if error.code < 400:
            return Refused(502, "OpenAI leads somewhere else.")
        try:
            said = json.loads(error.read())
        except (OSError, ValueError):
            said = {}
        said = said if isinstance(said, dict) else {}
        what = said.get("error")
        if isinstance(what, dict):
            return refusal(error.code, what)
        return Refused(error.code, str(said.get("error_description") or said.get("detail") or what or error.reason), str(what or ""))


def refusal(status, error):
    """An error of the models. That a limit is reached does not pass in a moment: not 429, after which the game asks again."""
    code = str(error.get("code") or "")
    if code == LIMIT_REACHED:
        return Refused(402, "Usage limit reached. See and change it at chatgpt.com/settings/usage", code)
    return Refused(status, str(error.get("message") or code or "OpenAI gives no reason"), code)


def _decoded(part):
    return base64.urlsafe_b64decode(part + "=" * (-len(part) % 4))


def _encoded(data):
    return base64.urlsafe_b64encode(data).rstrip(b"=").decode()


def claims_of(token, keys):
    """What a token says when it is signed (RS256) with one of the keys."""
    head, body, signature = token.split(".")
    header = json.loads(_decoded(head))
    key = next((key for key in keys if key.get("kid") == header.get("kid") and key.get("kty") == "RSA"), None)
    if header.get("alg") != "RS256" or key is None:
        raise ValueError("unknown signature")
    modulus, exponent = (int.from_bytes(_decoded(key[part]), "big") for part in ("n", "e"))
    size = (modulus.bit_length() + 7) // 8
    said = pow(int.from_bytes(_decoded(signature), "big"), exponent, modulus).to_bytes(size, "big")
    end = SHA256 + hashlib.sha256(f"{head}.{body}".encode()).digest()
    if not hmac.compare_digest(said, b"\0\1" + b"\xff" * (size - len(end) - 3) + b"\0" + end):
        raise ValueError("wrong signature")
    return json.loads(_decoded(body))


class Plan:
    """The account of the player: sign-in, sign-out, and the models of the plan."""

    def __init__(self, file=None, auth=AUTH, api=API):
        self._record = Record(file or default_file())
        self._auth = auth
        self._api = api
        self._net = Net()
        # The sign-in the player is in the middle of. Only the last one counts.
        self._attempt = None
        # A refresh token is good for one use: never two at a time.
        self._lock = threading.Lock()

    def state(self):
        known = self._record.values
        return {"signed_in": bool(known.get("refresh_token")), "known": bool(known.get("client_id")), "account": known.get("email", "")}

    # -------------------------------------------------------------- sign-in

    def sign_in(self, callback, other=False):
        """Begins a sign-in: the address of OpenAI's page. `other`: with another account than the last time."""
        known = {} if other else self._record.values
        if "host" not in self._record.values:
            self._record.write(host=f"urn:uuid:{uuid.uuid4()}")
        self._attempt = {
            "client_id": known.get("client_id"),
            "subject": known.get("subject"),
            "callback": callback,
            "state": secrets.token_urlsafe(32),
            "nonce": secrets.token_urlsafe(32),
            "verifier": secrets.token_urlsafe(64),
        }
        query = {
            "client_id": known.get("client_id") or UNKNOWN_CLIENT,
            "ext_agent_host_id": self._record.values["host"],
            "response_type": "code",
            "redirect_uri": callback,
            "scope": SCOPES,
            "resource": API,
            "state": self._attempt["state"],
            "nonce": self._attempt["nonce"],
            "code_challenge_method": "S256",
            "code_challenge": _encoded(hashlib.sha256(self._attempt["verifier"].encode()).digest()),
        }
        if not known.get("client_id"):
            query["agent_name_hint"] = APP
        elif known.get("email"):
            query["login_hint"] = known["email"]
        return f"{self._auth}/api/accounts/authorize?{urllib.parse.urlencode(query)}"

    def finish(self, query):
        """The player comes back from OpenAI's page. Returns whether the game is new to the account."""
        attempt = self._attempt
        if attempt is None or not hmac.compare_digest(query.get("state", "").encode(), attempt["state"].encode()):
            raise Refused(400, "This sign-in is not the one the game has begun. Please begin it again in the game.")
        self._attempt = None
        if query.get("iss", self._auth) != self._auth:
            raise Refused(400, "The answer does not come from OpenAI.")
        if "error" in query:
            raise Refused(403, "The game may not use the plan." if query["error"] == "access_denied" else query.get("error_description", query["error"]))
        client = query.get("client_id", attempt["client_id"])
        if client in (None, UNKNOWN_CLIENT) or attempt["client_id"] not in (None, client):
            raise Refused(400, "OpenAI has not named the game. Please begin the sign-in again.")
        got = self._token(
            grant_type="authorization_code", client_id=client, code=query.get("code", ""),
            code_verifier=attempt["verifier"], redirect_uri=attempt["callback"],
        )
        claims = self._claims(got.get("id_token", ""), client, attempt["nonce"])
        if attempt["subject"] not in (None, claims["sub"]):
            raise Refused(403, "That is another account than the last time. Choose \"Another account\" in the game.")
        if PLAN_SCOPE not in got.get("scope", "").split():
            raise Refused(403, "The game may not use the plan of this account. Allow it on OpenAI's page.")
        with self._lock:
            self._record.write(client_id=client, subject=claims["sub"], email=claims.get("email", ""), **self._kept(got))
        return attempt["client_id"] is None

    def sign_out(self):
        """Returns whether OpenAI has confirmed it. The game stays known to the account, for the next time."""
        with self._lock:
            known = self._record.values
            token = known.get("refresh_token")
            self._record.drop_tokens()
        if not token:
            return True
        try:
            self._net.json(self._places()["revocation_endpoint"], {"token": token, "token_type_hint": "refresh_token", "client_id": known["client_id"]})
            return True
        except (Refused, ValueError):
            return False

    def _places(self):
        return self._net.json(f"{self._auth}/.well-known/openid-configuration")

    def _claims(self, token, client, nonce):
        """What the ID token says about the player, after all that has to be checked."""
        try:
            claims = claims_of(token, self._net.json(self._places()["jwks_uri"])["keys"])
        except (ValueError, KeyError, OverflowError) as error:
            raise Refused(502, f"OpenAI's answer cannot be trusted: {error}") from None
        audience = claims.get("aud")
        is_right = (
            claims.get("iss") == self._auth
            and client in (audience if isinstance(audience, list) else [audience])
            and claims.get("exp", 0) > time.time() - MARGIN
            and claims.get("nonce") == nonce
            and bool(claims.get("sub"))
        )
        if not is_right:
            raise Refused(502, "OpenAI's answer belongs to another sign-in.")
        return claims

    # ----------------------------------------------------------- permission

    def _token(self, **form):
        return self._net.json(f"{self._auth}/api/accounts/oauth/token", {**form, "resource": API})

    @staticmethod
    def _kept(got):
        return {**{name: got[name] for name in TOKENS if got.get(name)}, "until": time.time() + float(got.get("expires_in", 0))}

    def _permission(self):
        """A valid access token, renewed when it is about to end."""
        with self._lock:
            known = self._record.values
            if not known.get("refresh_token"):
                raise Refused(401, "Nobody is signed in. Go to the title screen and choose \"Continue with ChatGPT\".")
            if known.get("access_token") and known["until"] - MARGIN > time.time():
                return known["access_token"]
            try:
                got = self._token(grant_type="refresh_token", client_id=known["client_id"], refresh_token=known["refresh_token"])
            except Refused as refused:
                if refused.code not in SPENT:
                    raise
                self._record.drop_tokens()
                raise Refused(401, "The sign-in has ended. Please sign in with ChatGPT again.") from None
            self._record.write(**self._kept(got))
            return got["access_token"]

    # --------------------------------------------------------------- models

    def models(self):
        """The models of the plan in the common form of such services, in OpenAI's order."""
        got = self._net.json(f"{self._api}/models", Authorization=f"Bearer {self._permission()}")
        return {"data": [{"id": model["slug"]} for model in got.get("models", []) if model.get("visibility") == "list"]}

    def answer(self, question):
        """One question and its answer in the common form of such services (chat/completions)."""
        told = question["messages"]
        body = {
            "model": question["model"],
            "instructions": "\n\n".join(message["content"] for message in told if message["role"] == "system"),
            "input": [message for message in told if message["role"] != "system"],
            "store": False,
            "stream": True,
        }
        headers = {"Authorization": f"Bearer {self._permission()}", "Content_Type": "application/json"}
        try:
            with self._net.open(f"{self._api}/responses", json.dumps(body).encode(), PATIENCE, **headers) as reply:
                text, usage = self._read(reply)
        except OSError as error:
            raise Refused(504, f"The connection to OpenAI has ended: {error}") from None
        return {
            "choices": [{"message": {"role": "assistant", "content": text}, "finish_reason": "stop"}],
            "usage": {"prompt_tokens": usage.get("input_tokens", 0), "completion_tokens": usage.get("output_tokens", 0)},
        }

    @staticmethod
    def _read(reply):
        """The events of an answer until it is complete: (text, usage)."""
        text = ""
        for line in reply:
            if not line.startswith(b"data:") or line[5:].strip() == b"[DONE]":
                continue
            event = json.loads(line[5:])
            kind = event.get("type")
            if kind == "response.output_text.delta":
                text += event["delta"]
            elif kind == "response.completed":
                return text, event["response"].get("usage") or {}
            elif kind == "response.failed":
                raise refusal(502, event["response"].get("error") or {})
            elif kind == "response.incomplete":
                raise Refused(502, f"Unfinished answer ({(event['response'].get('incomplete_details') or {}).get('reason', '')})")
            elif kind == "error":
                raise refusal(502, event.get("error") or event)
        raise Refused(502, "The answer has broken off.")
