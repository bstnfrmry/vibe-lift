#!/usr/bin/python3
"""Syncs with the Vibe Lift iPhone app: takes the results, gives back the plans and the history.

    mac/receiver.py

Listens on this Mac's Tailscale address only. Data and key: ~/Library/Application Support/VibeLift
"""
import argparse, hmac, json, os, secrets, sqlite3, subprocess, sys, threading, uuid
from datetime import datetime, timezone
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path

DATA = Path.home() / "Library/Application Support/VibeLift"
PORT = 8790
MAX_BODY = 64 * 1024 * 1024

SCHEMA = """
CREATE TABLE IF NOT EXISTS info (name TEXT PRIMARY KEY, value TEXT NOT NULL);
CREATE TABLE IF NOT EXISTS weeks (      -- the plans. Only Claude writes them
    monday  TEXT PRIMARY KEY,
    plan    TEXT NOT NULL,              -- JSON
    updated TEXT NOT NULL
);
CREATE TABLE IF NOT EXISTS logs (       -- the results. The iPhone writes them, or an import from before the app
    session TEXT PRIMARY KEY,
    date    TEXT NOT NULL,
    kind    TEXT NOT NULL,              -- lift, run, ride, rest or other
    title   TEXT NOT NULL,
    origin  TEXT NOT NULL,              -- phone or import
    log     TEXT NOT NULL,              -- JSON
    updated TEXT NOT NULL
);
CREATE INDEX IF NOT EXISTS logs_date ON logs (date);
CREATE TABLE IF NOT EXISTS weights (date TEXT PRIMARY KEY, kg REAL NOT NULL);
CREATE VIEW IF NOT EXISTS sets AS
    SELECT l.date, l.session, l.title, e.value->>'$.name' AS exercise, e.value->>'$.load' AS load,
           coalesce(e.value->>'$.bodyweight', 0) AS bodyweight, s.key + 1 AS set_number, s.value AS reps, e.value->>'$.note' AS note
    FROM logs l, json_each(l.log, '$.exercises') e, json_each(e.value, '$.sets') s WHERE s.value IS NOT NULL;
"""


def now():
    return datetime.now(timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ")


def is_empty(log):
    return not (log.get("done") or log.get("workout") or log.get("note")
                or log.get("added") or log.get("order") or log.get("moved")
                or any(e.get("skipped") or e.get("note") or any(r is not None for r in e["sets"]) for e in log["exercises"]))


class Store:
    def __init__(self, path):
        self.lock = threading.Lock()
        self.db = sqlite3.connect(str(path), check_same_thread=False, timeout=10)
        self.db.executescript("PRAGMA journal_mode = WAL;" + SCHEMA)
        with self.db:
            self.db.execute("INSERT OR IGNORE INTO info VALUES ('id', ?)", (str(uuid.uuid4()),))
        # The phone sends everything again when it meets a new database.
        self.id = self.db.execute("SELECT value FROM info WHERE name = 'id'").fetchone()[0]

    def sync(self, upload):
        """Saves what the phone did, all or nothing, and gives back everything."""
        logs = [(l["session"], l["date"], l["kind"], l["title"], "phone", json.dumps(l, ensure_ascii=False), now()) for l in upload["logs"] if not is_empty(l)]
        empty = [(l["session"],) for l in upload["logs"] if is_empty(l)]
        weights = [(d, float(kg)) for d, kg in upload["weights"].items()]
        with self.lock, self.db:
            self.db.executemany("INSERT OR REPLACE INTO logs VALUES (?, ?, ?, ?, ?, ?, ?)", logs)
            self.db.executemany("DELETE FROM logs WHERE session = ?", empty)
            self.db.executemany("INSERT OR REPLACE INTO weights VALUES (?, ?)", weights)
            return {"database": self.id, "weeks": [json.loads(p) for p, in self.db.execute("SELECT plan FROM weeks ORDER BY monday")],
                    "logs": [json.loads(p) for p, in self.db.execute("SELECT log FROM logs ORDER BY date")]}


def tailscale(*args):
    for exe in ("/opt/homebrew/bin/tailscale", "/usr/local/bin/tailscale", "/Applications/Tailscale.app/Contents/MacOS/Tailscale"):
        if os.path.exists(exe):
            return subprocess.run([exe, *args], check=True, capture_output=True, text=True, timeout=10).stdout
    sys.exit("Tailscale isn't installed.")


def phone_id(status, ip):
    """The Tailscale id of the iPhone or iPad at this address, if it's signed in as this Mac's owner."""
    for p in (status.get("Peer") or {}).values():
        if ip in (p.get("TailscaleIPs") or []):
            mine = p.get("UserID") == status["Self"]["UserID"] and not p.get("Tags")
            return p["ID"] if mine and p.get("OS") == "iOS" else None
    return None


class Gate:
    """Lets in one phone: the first of yours to arrive with the key. Delete the `phone` file to change it."""
    def __init__(self, folder, status=lambda: json.loads(tailscale("status", "--json"))):
        self.file, self.status, self.lock = folder / "phone", status, threading.Lock()

    def allows(self, ip):
        found = phone_id(self.status(), ip)
        if not found:
            return False
        with self.lock:
            if not self.file.exists():
                write_private(self.file, found)
            return self.file.read_text().strip() == found


def write_private(path, text):
    with os.fdopen(os.open(path, os.O_WRONLY | os.O_CREAT | os.O_TRUNC, 0o600), "w") as f:
        f.write(text)


def load_key(folder):
    path = folder / "key"
    if not path.exists():
        write_private(path, secrets.token_urlsafe(32))
    return path.read_text().strip()


def make_handler(store, key, allows):
    class Handler(BaseHTTPRequestHandler):
        timeout = 30

        def reply(self, code, body):
            data = json.dumps(body).encode()
            self.send_response(code)
            self.send_header("Content-Type", "application/json")
            self.send_header("Content-Length", str(len(data)))
            self.end_headers()
            self.wfile.write(data)

        def refused(self):
            given = self.headers.get("Authorization", "").encode("latin-1", "replace")
            if not hmac.compare_digest(given, f"Bearer {key}".encode()):
                self.reply(401, {"error": "Wrong key."})
                return True
            try:
                ok = allows(self.client_address[0])
            except Exception as e:
                self.log_message("Tailscale check failed: %s", type(e).__name__)
                self.reply(503, {"error": "The Mac couldn't ask Tailscale who is calling."})
                return True
            if not ok:
                self.reply(403, {"error": "This device isn't allowed."})
            return not ok

        def do_POST(self):
            if self.refused():
                return
            if self.path != "/sync":
                return self.reply(404, {"error": "Not found."})
            try:
                size = int(self.headers.get("Content-Length", ""))
            except ValueError:
                return self.reply(411, {"error": "No length."})
            if not 0 <= size <= MAX_BODY:
                return self.reply(413, {"error": "Too large."})
            try:
                upload = json.loads(self.rfile.read(size))
                answer = store.sync(upload)
            except (ValueError, KeyError, TypeError, AttributeError, sqlite3.IntegrityError, sqlite3.InterfaceError,
                    sqlite3.ProgrammingError) as e:
                self.log_message("bad upload: %s", type(e).__name__)
                return self.reply(400, {"error": "The Mac couldn't read this."})
            except sqlite3.Error as e:
                self.log_message("database: %s", e)
                return self.reply(500, {"error": "The Mac couldn't save this."})
            # Counts only: no results in the log.
            self.log_message("%d results in, %d weeks and %d results out", len(upload["logs"]), len(answer["weeks"]), len(answer["logs"]))
            self.reply(200, answer)

    return Handler


def main():
    p = argparse.ArgumentParser(description="Syncs with Vibe Lift on your iPhone.")
    p.add_argument("--data", type=Path, default=DATA, help="folder for the database and key")
    p.add_argument("--port", type=int, default=PORT)
    p.add_argument("--simulator", action="store_true", help="testing: listen on 127.0.0.1 and skip the Tailscale check")
    a = p.parse_args()
    if a.simulator and a.data.expanduser().resolve() == DATA.resolve():
        p.error("--simulator needs its own --data folder, so test data never mixes with yours")
    a.data.mkdir(parents=True, exist_ok=True)
    os.chmod(a.data, 0o700)
    os.umask(0o077)
    host = "127.0.0.1" if a.simulator else tailscale("ip", "-4").strip()
    if not host:
        sys.exit("Tailscale isn't connected.")
    allows = (lambda ip: True) if a.simulator else Gate(a.data).allows
    server = ThreadingHTTPServer((host, a.port), make_handler(Store(a.data / "lift.db"), load_key(a.data), allows))
    print(f"Listening on {host}:{a.port}. Database: {a.data / 'lift.db'}", flush=True)
    try:
        server.serve_forever()
    except KeyboardInterrupt:
        pass


if __name__ == "__main__":
    main()
