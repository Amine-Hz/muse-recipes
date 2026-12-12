#!/usr/bin/env python3
"""Bridge /tmp/.X11-unix/X<N> (filesystem) to Xvnc abstract socket @/tmp/.X11-unix/X<N>.
Parameterized version of x99-proxy.py: usage `xproxy.py <display-number>`.
TigerVNC Xvnc only creates the abstract socket, which snap-confined Firefox cannot reach.
"""
import os, socket, threading, sys

N = sys.argv[1]
FS_PATH = f"/tmp/.X11-unix/X{N}"
ABSTRACT = f"\0/tmp/.X11-unix/X{N}"

def pump(src, dst):
    try:
        while True:
            data = src.recv(65536)
            if not data:
                break
            dst.sendall(data)
    except OSError:
        pass
    finally:
        for s in (src, dst):
            try: s.shutdown(socket.SHUT_RDWR)
            except OSError: pass
            try: s.close()
            except OSError: pass

def handle(client):
    try:
        upstream = socket.socket(socket.AF_UNIX, socket.SOCK_STREAM)
        upstream.connect(ABSTRACT)
    except OSError:
        client.close()
        return
    threading.Thread(target=pump, args=(client, upstream), daemon=True).start()
    threading.Thread(target=pump, args=(upstream, client), daemon=True).start()

def main():
    try: os.unlink(FS_PATH)
    except FileNotFoundError: pass
    srv = socket.socket(socket.AF_UNIX, socket.SOCK_STREAM)
    srv.bind(FS_PATH)
    os.chmod(FS_PATH, 0o777)
    srv.listen(64)
    print(f"xproxy listening on {FS_PATH}", flush=True)
    while True:
        client, _ = srv.accept()
        threading.Thread(target=handle, args=(client,), daemon=True).start()

if __name__ == "__main__":
    main()
