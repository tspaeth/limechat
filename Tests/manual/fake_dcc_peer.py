#!/usr/bin/env python3
"""Minimal fake IRC server + malicious DCC peer for manually testing LimeChat.

It accepts one IRC client, completes registration, then sends that client a
CTCP "DCC SEND" whose file name is chosen with --name, and serves the file
contents over a DCC data connection.

    python3 Tests/manual/fake_dcc_peer.py --name '../../../lc-traversal-test.txt'

Then in LimeChat add a non-SSL server "localhost" port 6667 and connect.
Accept the transfer in the DCC window (or set Preferences > DCC to auto-accept)
and follow the checks printed by this script.

LimeChat refuses DCC transfers to loopback addresses, so to test against this
script on one machine allow them first:

    defaults write net.limechat.LimeChat DCCAllowLocalPeers -bool YES

Other cases:

    --offer-host 169.254.169.254   offer a link-local address (must be refused)
    --offer-host 127.0.0.1         must be refused unless DCCAllowLocalPeers is set
    --announce-size 9999999999     announce more than the 4 GiB limit (must be refused)
    --oversend 100000              send more data than announced (the saved file
                                   must not be larger than the announced size)
"""
import argparse
import socket
import sys
import threading

PAYLOAD = b"LIMECHAT-DCC-TRAVERSAL-TEST\n"


def serve_dcc(listener, size):
    conn, addr = listener.accept()
    print(f"[dcc] peer connected from {addr}, sending {size} bytes")
    data = (PAYLOAD * (size // len(PAYLOAD) + 1))[:size]
    conn.sendall(data)
    conn.settimeout(5)
    try:
        while conn.recv(4096):
            pass
    except OSError:
        pass
    conn.close()
    print("[dcc] transfer finished")


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--name", required=True, help="file name to offer (the malicious part)")
    ap.add_argument("--irc-port", type=int, default=6667)
    ap.add_argument("--dcc-port", type=int, default=1099)
    ap.add_argument("--size", type=int, default=1024)
    ap.add_argument("--bind", default="127.0.0.1")
    ap.add_argument("--offer-host", help="address put in the DCC offer (default: --bind)")
    ap.add_argument("--announce-size", type=int, help="size put in the DCC offer (default: --size)")
    ap.add_argument("--oversend", type=int, default=0, help="extra bytes sent beyond the announced size")
    args = ap.parse_args()
    offer_host = args.offer_host or args.bind
    announce_size = args.announce_size if args.announce_size is not None else args.size

    dcc = socket.socket()
    dcc.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
    dcc.bind((args.bind, args.dcc_port))
    dcc.listen(1)
    threading.Thread(target=serve_dcc, args=(dcc, args.size + args.oversend), daemon=True).start()

    irc = socket.socket()
    irc.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
    irc.bind((args.bind, args.irc_port))
    irc.listen(1)
    print(f"[irc] waiting for LimeChat on {args.bind}:{args.irc_port} ...")
    conn, addr = irc.accept()
    print(f"[irc] client connected from {addr}")
    f = conn.makefile("rwb", buffering=0)

    nick = None
    got_user = False
    while not (nick and got_user):
        line = f.readline()
        if not line:
            sys.exit("client disconnected before registering")
        text = line.decode("utf-8", "replace").strip()
        print(f"[irc] <- {text}")
        if text.upper().startswith("NICK "):
            nick = text.split(" ", 1)[1].strip().lstrip(":")
        elif text.upper().startswith("USER "):
            got_user = True

    def send(s):
        print(f"[irc] -> {s}")
        f.write((s + "\r\n").encode("utf-8"))

    send(f":fake.server 001 {nick} :Welcome to the fake network")
    send(f":fake.server 376 {nick} :End of MOTD")

    try:
        address = str(int.from_bytes(socket.inet_aton(offer_host), "big"))
    except OSError:
        address = offer_host  # not a dotted IPv4 address: offer it as given
    ctcp = f'\x01DCC SEND "{args.name}" {address} {args.dcc_port} {announce_size}\x01'
    send(f":evil!evil@evil.example PRIVMSG {nick} :{ctcp}")

    print()
    print("Offered DCC file name:", repr(args.name))
    print("Now accept the transfer in LimeChat, then run the checks from the test plan.")

    # Keep the IRC link open and answer PINGs until the client leaves.
    while True:
        line = f.readline()
        if not line:
            break
        text = line.decode("utf-8", "replace").strip()
        if text.upper().startswith("PING"):
            send("PONG " + text[5:])
        elif text.upper().startswith("QUIT"):
            break


if __name__ == "__main__":
    main()
