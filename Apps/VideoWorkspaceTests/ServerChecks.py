"""Check the bundled local server with an empty catalog and no inference requests."""
import http.client
import json
import selectors
import socket
import subprocess
import sys
import tempfile
import time
import uuid


def check_http(port, key):
    def request(path, method="GET", body=None):
        conn = http.client.HTTPConnection("127.0.0.1", port, timeout=5)
        try:
            conn.request(method, path, body, {"Authorization": "Bearer " + key,
                                              "Content-Type": "application/json"})
            response = conn.getresponse()
            assert response.getheader("Cache-Control") == "no-store"
            return response.status, json.loads(response.read())
        finally:
            conn.close()

    for path in ["/", "/sdapi/v1/options"]:
        status, values = request(path)
        assert status == 200 and values["models"] == []
        assert (values["width"], values["height"], values["steps"]) == (512, 512, 20)
        assert not {"prompt", "negative_prompt", "image", "audio", "video"} & values.keys()
    for route in ["txt2img", "img2img"]:
        status, values = request("/sdapi/v1/" + route, "POST", "{}")
        assert status == 422 and values["error"] == "HTTPException"
    print("Local HTTP options and validation without inference OK")


def check(executable, use_http=False):
    with tempfile.TemporaryDirectory() as models:
        args = [executable, models, "--workspace-local", "--port", "0"]
        if use_http:
            args = [executable, "--workspace-http", models, "0"]
        with subprocess.Popen(args, stdin=subprocess.PIPE, stdout=subprocess.PIPE,
                              stderr=subprocess.PIPE, bufsize=0) as proc:
            try:
                key = str(uuid.uuid4())
                proc.stdin.write((key + "\n").encode())
                if use_http:
                    proc.stdin.write(b'{"width":512,"height":512,"steps":20}\n')
                end = time.monotonic() + 60
                port = None
                metrics = None
                with selectors.DefaultSelector() as selector:
                    selector.register(proc.stdout, selectors.EVENT_READ)
                    while selector.select(max(0, end - time.monotonic())):
                        line = proc.stdout.readline()
                        if not line:
                            raise RuntimeError(proc.stderr.read(600).decode(errors="replace"))
                        if line.startswith(b"WORKSPACE_READY "):
                            port = int(line.split()[1])
                        if line.startswith(b"WORKSPACE_METRICS "):
                            metrics = json.loads(line.split(b" ", 1)[1])
                        if metrics and port:
                            break
                    else:
                        raise TimeoutError("Missing readiness or memory sample")
                assert 0 < port <= 65535
                assert metrics["rss"] > 0 and metrics["footprint"] > 0
                assert metrics["active"] is False and metrics["intervals"] == []
                print("Helper memory and idle state OK")
                if use_http:
                    check_http(port, key)
                with socket.create_connection(("127.0.0.1", port), timeout=2):
                    pass
                proc.stdin.close()
                assert proc.wait(timeout=15) == 0
                with socket.socket() as sock:
                    sock.settimeout(2)
                    assert sock.connect_ex(("127.0.0.1", port)) != 0
            finally:
                if proc.poll() is None:
                    proc.kill()
        print(("HTTP" if use_http else "Local gRPC TLS Echo") + " and shutdown on parent EOF OK")


if __name__ == "__main__":
    check(sys.argv[1], "--http" in sys.argv)
