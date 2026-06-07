#!/usr/bin/env python3
"""
askdiff-cc sidecar:
  - 维护一个 CC 会话的 diff 历史归档 (FIFO 50 份)
  - 提供 REST API 给浏览器侧 sidebar JS
  - 端口由 launcher 决定 (askdiff CLI 端口 + 100, e.g. 7937)

环境变量 (由 launcher 注入):
  SIDECAR_PORT          监听端口
  SIDECAR_SID           CC session UUID (用于 /tmp 路径隔离)
  SIDECAR_ACTIVE_FILE   askdiff CLI 正在读的 diff 文件
  SIDECAR_CURRENT_FILE  最新 fire 写入的 current diff
  SIDECAR_HISTORY_DIR   归档目录
  SIDECAR_INDEX_FILE    归档元数据 (JSON 数组)
"""
import json, os, sys, shutil, socket, time
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from urllib.parse import urlparse, parse_qs


class DualStackServer(ThreadingHTTPServer):
    """绑 IPv6 + IPV6_V6ONLY=0 实现双栈监听 — macOS 浏览器解析 localhost 可能优先 ::1, 单 IPv4 会连不上."""
    address_family = socket.AF_INET6

    def server_bind(self):
        try:
            self.socket.setsockopt(socket.IPPROTO_IPV6, socket.IPV6_V6ONLY, 0)
        except (AttributeError, OSError):
            pass
        return super().server_bind()

PORT          = int(os.environ.get("SIDECAR_PORT", "7937"))
SID           = os.environ["SIDECAR_SID"]
ACTIVE_FILE   = os.environ["SIDECAR_ACTIVE_FILE"]
CURRENT_FILE  = os.environ["SIDECAR_CURRENT_FILE"]
HISTORY_DIR   = os.environ["SIDECAR_HISTORY_DIR"]
INDEX_FILE    = os.environ["SIDECAR_INDEX_FILE"]

os.makedirs(HISTORY_DIR, exist_ok=True)

def load_index():
    if not os.path.exists(INDEX_FILE):
        return []
    try:
        with open(INDEX_FILE) as f:
            return json.load(f)
    except Exception:
        return []

def save_index(idx):
    tmp = INDEX_FILE + ".tmp"
    with open(tmp, "w") as f:
        json.dump(idx, f, ensure_ascii=False)
    os.replace(tmp, INDEX_FILE)

def touch(path):
    try:
        os.utime(path, None)
    except Exception:
        pass

class H(BaseHTTPRequestHandler):
    def log_message(self, fmt, *args):
        # 写到 stderr 用 print 自带 flush; print to stderr 进 sidecar log
        print(f"[req] {fmt % args}", file=sys.stderr, flush=True)

    def _cors(self):
        self.send_header("Access-Control-Allow-Origin", "*")
        self.send_header("Access-Control-Allow-Methods", "GET, POST, DELETE, OPTIONS")
        self.send_header("Access-Control-Allow-Headers", "Content-Type")
        # Chrome 109+ PNA: 允许 loopback 之间跨地址 (localhost ↔ 127.0.0.1) 的请求
        self.send_header("Access-Control-Allow-Private-Network", "true")

    def _json(self, code, payload):
        body = json.dumps(payload, ensure_ascii=False).encode()
        self.send_response(code)
        self._cors()
        self.send_header("Content-Type", "application/json; charset=utf-8")
        self.send_header("Content-Length", str(len(body)))
        self.end_headers()
        self.wfile.write(body)

    def do_OPTIONS(self):
        self.send_response(204); self._cors(); self.end_headers()

    def do_GET(self):
        u = urlparse(self.path)
        if u.path == "/api/history":
            return self._json(200, {"items": load_index()})
        return self._json(404, {"error": "not found"})

    def do_POST(self):
        u = urlparse(self.path)
        q = parse_qs(u.query)
        if u.path == "/api/swap":
            seq = q.get("seq", [""])[0]
            if seq == "current":
                src = CURRENT_FILE
            else:
                try:
                    seq_i = int(seq)
                except ValueError:
                    return self._json(400, {"error": "bad seq"})
                src = os.path.join(HISTORY_DIR, f"{seq_i:04d}.diff")
            if not os.path.isfile(src):
                return self._json(404, {"error": "snapshot missing"})
            shutil.copy(src, ACTIVE_FILE)
            touch(ACTIVE_FILE)
            return self._json(200, {"ok": True, "seq": seq})
        return self._json(404, {"error": "not found"})

    def do_DELETE(self):
        u = urlparse(self.path)
        # /api/history/<seq>
        parts = u.path.strip("/").split("/")
        if len(parts) == 3 and parts[0] == "api" and parts[1] == "history":
            try:
                seq_i = int(parts[2])
            except ValueError:
                return self._json(400, {"error": "bad seq"})
            idx = load_index()
            kept = [e for e in idx if e["seq"] != seq_i]
            if len(kept) == len(idx):
                return self._json(404, {"error": "no such entry"})
            save_index(kept)
            try:
                os.remove(os.path.join(HISTORY_DIR, f"{seq_i:04d}.diff"))
            except FileNotFoundError:
                pass
            return self._json(200, {"ok": True, "remaining": len(kept)})
        return self._json(404, {"error": "not found"})

def main():
    srv = DualStackServer(("::", PORT), H)
    print(f"askdiff-cc-sidecar listening on :{PORT} (dual stack) sid={SID}", flush=True)
    srv.serve_forever()

if __name__ == "__main__":
    main()
