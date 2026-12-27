# A minimal client for Lunacy's developer socket, forwarded over adb.
import socket, struct, sys

def connect(line):
    s = socket.create_connection(("127.0.0.1", 6969), timeout=90)
    s.sendall((line + "\n").encode())
    reply = b""
    while not reply.endswith((b"\n", b"\0")):
        c = s.recv(1)
        if not c:
            break
        reply += c
    if reply != b"ok 0\n":
        sys.exit("refused: %r" % reply)
    return s

def send(s, kind, data):
    s.sendall(struct.pack("<IIII", 0xDECAFBAD, 1, len(data), kind) + data)

def drain(s):
    f = s.makefile("rb")
    while True:
        head = f.read(16)
        if len(head) < 16:
            return
        _, _, size, kind = struct.unpack("<IIII", head)
        data = f.read(size)
        if kind in (0, 1):
            sys.stdout.write(data.decode(errors="replace"))
        elif struct.unpack("<I", data[:4])[0] == 2:
            print("return code", struct.unpack("<I", data[4:8])[0])
            return

if sys.argv[1] == "put":
    s = connect("put file://" + sys.argv[3])
    with open(sys.argv[2], "rb") as f:
        while chunk := f.read(16384):
            send(s, 0, chunk)
    send(s, 2, struct.pack("<II", 0, 0) + bytes(12))
else:
    s = connect("run file://" + " ".join(a.replace("\\", "\\\\").replace(" ", "\\ ") for a in sys.argv[2:]))
drain(s)
