"""Check the bundled local server with an empty catalog and no inference requests."""
import selectors
import socket
import subprocess
import sys
import tempfile
import time
import uuid


def check(executable):
    with tempfile.TemporaryDirectory() as models:
        args = [executable, models, "--workspace-local", "--port", "0"]
        with subprocess.Popen(args, stdin=subprocess.PIPE, stdout=subprocess.PIPE,
                              stderr=subprocess.PIPE, bufsize=0) as proc:
            try:
                proc.stdin.write((str(uuid.uuid4()) + "\n").encode())
                end = time.monotonic() + 60
                with selectors.DefaultSelector() as selector:
                    selector.register(proc.stdout, selectors.EVENT_READ)
                    while selector.select(max(0, end - time.monotonic())):
                        line = proc.stdout.readline()
                        if not line:
                            raise RuntimeError(proc.stderr.read(600).decode(errors="replace"))
                        if line.startswith(b"WORKSPACE_READY "):
                            port = int(line.split()[1])
                            break
                    else:
                        raise TimeoutError("No authenticated Echo")
                assert 0 < port <= 65535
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
        print("Local gRPC TLS Echo and shutdown on parent EOF OK")


if __name__ == "__main__":
    check(sys.argv[1])
