#!/usr/bin/env python3
"""Fake IRC server that misbehaves, for manually testing LimeChat's limits.

    python3 Tests/manual/fake_hostile_irc.py --mode flood

Then add a non-SSL server "localhost" port 6667 in LimeChat and connect.

Modes:

  flood      After registration, send data forever without ever ending a line.
             Expected: LimeChat disconnects shortly after the first 64 KiB with
             "The server sent more data than allowed without ending the line.",
             and its memory use stays flat (check Activity Monitor).
  longline   Send one 100,000 byte line that does end. Expected: the same
             disconnect, because the limit is on the length of a line.
  normal     Send a 8,000 byte line (an IRCv3-sized message) and then a PING.
             Expected: no disconnect (a limit that is too tight would break this).
"""
import argparse
import socket
import sys
import time


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--mode", choices=["flood", "longline", "normal"], required=True)
    ap.add_argument("--port", type=int, default=6667)
    ap.add_argument("--bind", default="127.0.0.1")
    args = ap.parse_args()

    srv = socket.socket()
    srv.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
    srv.bind((args.bind, args.port))
    srv.listen(1)
    print(f"[irc] waiting for LimeChat on {args.bind}:{args.port} ...")
    conn, addr = srv.accept()
    print(f"[irc] client connected from {addr}")
    f = conn.makefile("rwb", buffering=0)

    nick, got_user = None, False
    while not (nick and got_user):
        line = f.readline()
        if not line:
            sys.exit("client disconnected before registering")
        text = line.decode("utf-8", "replace").strip()
        if text.upper().startswith("NICK "):
            nick = text.split(" ", 1)[1].strip().lstrip(":")
        elif text.upper().startswith("USER "):
            got_user = True

    conn.sendall(f":fake.server 001 {nick} :Welcome\r\n:fake.server 376 {nick} :End of MOTD\r\n".encode())
    time.sleep(0.5)

    try:
        if args.mode == "flood":
            chunk = b"A" * 4096
            sent = 0
            print("[irc] flooding without a line ending ...")
            while True:
                conn.sendall(chunk)
                sent += len(chunk)
                if sent % (1024 * 1024) == 0:
                    print(f"[irc] sent {sent // (1024 * 1024)} MiB")
        elif args.mode == "longline":
            conn.sendall(b":fake.server NOTICE " + nick.encode() + b" :" + b"B" * 100000 + b"\r\n")
            print("[irc] sent one 100,000 byte line")
        else:
            conn.sendall(b":fake.server NOTICE " + nick.encode() + b" :" + b"C" * 8000 + b"\r\n")
            conn.sendall(b"PING :still-alive\r\n")
            print("[irc] sent an 8,000 byte line and a PING; waiting for the PONG")
            conn.settimeout(10)
            data = b""
            while b"PONG" not in data:
                chunk = conn.recv(4096)
                if not chunk:
                    sys.exit("FAIL: client disconnected on a legitimate 8 KB line")
                data += chunk
            print("OK: client answered the PING, so the 8 KB line was accepted")
            return
        # Wait to see whether the client closes the connection
        conn.settimeout(10)
        try:
            while conn.recv(4096):
                pass
            print("[irc] client closed the connection (expected)")
        except socket.timeout:
            print("[irc] client is still connected after 10 s (NOT expected in this mode)")
    except (BrokenPipeError, ConnectionResetError):
        print("[irc] client closed the connection (expected)")


if __name__ == "__main__":
    main()
