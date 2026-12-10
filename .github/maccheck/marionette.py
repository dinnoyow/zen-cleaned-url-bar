"""Minimal Marionette client (chrome context) for the macOS check."""
import json
import socket
import time


class Marionette:
    def __init__(self, port=2828, wait=120):
        deadline = time.time() + wait
        while True:
            try:
                self.sock = socket.create_connection(("127.0.0.1", port), timeout=600)
                break
            except OSError:
                if time.time() > deadline:
                    raise
                time.sleep(1)
        self.buf = b""
        self.msg_id = 0
        self._read()  # handshake
        self.cmd("WebDriver:NewSession", {"capabilities": {}})
        self.cmd("Marionette:SetContext", {"value": "chrome"})
        self.cmd("WebDriver:SetTimeouts", {"script": 600000})
        handles = self.cmd("WebDriver:GetWindowHandles")
        self.cmd("WebDriver:SwitchToWindow", {"handle": handles[0]})

    def _read(self):
        while b":" not in self.buf:
            self.buf += self.sock.recv(65536)
        n, rest = self.buf.split(b":", 1)
        n = int(n)
        while len(rest) < n:
            rest += self.sock.recv(65536)
        self.buf = rest[n:]
        return json.loads(rest[:n])

    def cmd(self, name, params=None):
        self.msg_id += 1
        data = json.dumps([0, self.msg_id, name, params or {}]).encode()
        self.sock.sendall(str(len(data)).encode() + b":" + data)
        while True:
            r = self._read()
            if isinstance(r, list) and r[1] == self.msg_id:
                break
        if r[2]:
            raise RuntimeError(f"{name}: {r[2]}")
        res = r[3]
        return res.get("value", res) if isinstance(res, dict) else res

    def run(self, body):
        """Runs an async chrome-context function body; `return` gives the result."""
        script = (
            "const done = arguments[arguments.length - 1];"
            "(async () => {" + body + "})().then(done, e => done({error: String(e), stack: e.stack}));"
        )
        return self.cmd("WebDriver:ExecuteAsyncScript", {"script": script, "args": []})

    def quit(self):
        try:
            self.cmd("Marionette:Quit", {"flags": ["eAttemptQuit"]})
        except Exception as e:  # the socket may close first
            print("quit:", e)
