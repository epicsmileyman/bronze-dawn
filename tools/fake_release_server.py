#!/usr/bin/env python3
"""A stand-in for GitHub's release API, for testing the in-game updater offline.

    python3 tools/fake_release_server.py PORT DIR TAG [KB_PER_SECOND]

GET /repos/<owner>/<name>/releases/latest  -> a release with tag TAG and every .zip in DIR as an asset
                                             (404 for the owner "nobody")
GET /dl/<file>                             -> that file from DIR, sent at KB_PER_SECOND (0 = full speed)
"""
import json, os, sys, time
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer

PORT, DIR, TAG = int(sys.argv[1]), sys.argv[2], sys.argv[3]
RATE = int(sys.argv[4]) if len(sys.argv) > 4 else 0


class H(BaseHTTPRequestHandler):
    def log_message(self, *a):
        pass

    def do_GET(self):
        p = self.path.split("?")[0]
        if p.startswith("/repos/") and p.endswith("/releases/latest"):
            if p.startswith("/repos/nobody/"):
                return self._send(404, b'{"message": "Not Found"}', "application/json")
            assets = [{"name": f, "size": os.path.getsize(os.path.join(DIR, f)),
                       "browser_download_url": "http://127.0.0.1:%d/dl/%s" % (PORT, f)}
                      for f in sorted(os.listdir(DIR)) if f.endswith(".zip")]
            body = json.dumps({"tag_name": TAG, "name": "Bronze Dawn " + TAG,
                               "body": "- Two-wide rivers\n- Bigger hills and short mountain runs",
                               "assets": assets}).encode()
            return self._send(200, body, "application/json")
        if p.startswith("/dl/"):
            f = os.path.join(DIR, os.path.basename(p))
            if not os.path.isfile(f):
                return self._send(404, b"", "text/plain")
            data = open(f, "rb").read()
            self.send_response(200)
            self.send_header("Content-Type", "application/octet-stream")
            self.send_header("Content-Length", str(len(data)))
            self.end_headers()
            step = 64 * 1024
            for i in range(0, len(data), step):
                self.wfile.write(data[i:i + step])
                if RATE:
                    time.sleep(step / 1024 / RATE)
            return
        self._send(404, b"", "text/plain")

    def _send(self, code, body, ctype):
        self.send_response(code)
        self.send_header("Content-Type", ctype)
        self.send_header("Content-Length", str(len(body)))
        self.end_headers()
        self.wfile.write(body)


ThreadingHTTPServer(("127.0.0.1", PORT), H).serve_forever()
