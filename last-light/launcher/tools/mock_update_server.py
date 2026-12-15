#!/usr/bin/env python3
"""Last Light launcher, step 2 tests: a local mock update server (never production).
Serves files from a folder on 127.0.0.1:<port>:
  /files/<name>     normally
  /flaky/<name>     the first request per name breaks off halfway (after sending the
                    full Content-Length), later ones succeed: an interrupted download
  /cut/<name>       always breaks off halfway
  /slow/<name>      about 400 KB/s (for cancelling and progress screenshots)
  /redirect/<name>  a 302 to /files/<name> (the launcher must refuse redirects)
usage: mock_update_server.py <folder> <port>"""
import os, sys, time, threading
from http.server import ThreadingHTTPServer, BaseHTTPRequestHandler

ROOT, PORT = sys.argv[1], int(sys.argv[2])
flaky_seen = set()
lock = threading.Lock()


class H(BaseHTTPRequestHandler):
    def log_message(self, *a):
        pass

    def do_GET(self):
        parts = self.path.split('?')[0].strip('/').split('/', 1)
        if len(parts) != 2 or '/' in parts[1] or parts[1].startswith('.'):
            return self.send_error(404)
        mode, name = parts
        path = os.path.join(ROOT, name)
        if mode == 'redirect':
            self.send_response(302)
            self.send_header('Location', '/files/' + name)
            self.send_header('Content-Length', '0')
            self.end_headers()
            return
        if not os.path.isfile(path):
            return self.send_error(404)
        data = open(path, 'rb').read()
        cut = False
        if mode == 'cut':
            cut = True
        elif mode == 'flaky':
            with lock:
                cut = name not in flaky_seen
                flaky_seen.add(name)
        elif mode not in ('files', 'slow'):
            return self.send_error(404)
        self.send_response(200)
        self.send_header('Content-Type', 'application/octet-stream')
        self.send_header('Content-Length', str(len(data)))
        self.end_headers()
        if cut:
            self.wfile.write(data[: len(data) // 2])
            self.wfile.flush()
            self.close_connection = True
            return
        if mode == 'slow':
            step = 40 * 1024
            for i in range(0, len(data), step):
                try:
                    self.wfile.write(data[i:i + step])
                    self.wfile.flush()
                except (BrokenPipeError, ConnectionResetError):
                    return
                time.sleep(0.1)
            return
        self.wfile.write(data)


ThreadingHTTPServer(('127.0.0.1', PORT), H).serve_forever()
