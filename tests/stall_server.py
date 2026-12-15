# a video server whose first two requests (the picture and the sound) stall, like a slow first connection
import http.server, sys, time, threading
count = 0
lock = threading.Lock()
class H(http.server.SimpleHTTPRequestHandler):
    def do_GET(self):
        global count
        with lock:
            count += 1
            n = count
            with open(sys.argv[2] if len(sys.argv) > 2 else "/dev/null", "a") as f:
                f.write(self.headers.get("User-Agent", "") + "\n")
        if n <= 2:
            time.sleep(120)
            return
        return super().do_GET()
    def log_message(self, *a):
        pass
http.server.ThreadingHTTPServer(("127.0.0.1", int(sys.argv[1])), H).serve_forever()
