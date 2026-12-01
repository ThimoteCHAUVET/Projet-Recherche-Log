#!/usr/bin/env python3
"""Minimal Wazuh 4.x manager (remoted) simulator for agent tests.

Implements the secure message format from src/os_crypto/shared/msgs.c and
keys.c (4.14.11): AES-256-CBC, IV "FEDCBA0987654321", key derived from
MD5(MD5(MD5(name)+MD5(id))[:15]) ..., zlib, MD5 checksum, counters.

Modes (read from file <state>/mode every 0.2 s):
  normal   : decrypt, record events, ACK control messages
  blackhole: (handled with iptables outside)
  sink     : keep TCP open, ACK keep-alives, silently DISCARD events
             (manager alive at network level, but its pipeline is stuck)
  stall    : stop reading the socket completely (process hung, port open)
Events are appended to <state>/events.tsv : recv_epoch \t payload
"""
import asyncio, hashlib, os, sys, time, zlib, struct, random
from cryptography.hazmat.primitives.ciphers import Cipher, algorithms, modes
from cryptography.hazmat.primitives import padding

AGENT_ID, AGENT_NAME = "001", "agent1"
AGENT_KEY = "0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef"
IV = b"FEDCBA0987654321"

def md5(s: bytes) -> str:
    return hashlib.md5(s).hexdigest()

def derive_key():
    f1 = md5(AGENT_NAME.encode()); f2 = md5(AGENT_ID.encode())
    f1 = md5((f1 + f2).encode())[:15]
    f2 = md5(AGENT_KEY.encode())
    return (f2 + f1).encode()[:32]

KEY = derive_key()

def aes(data: bytes, enc: bool) -> bytes:
    c = Cipher(algorithms.AES(KEY), modes.CBC(IV))
    if enc:
        p = padding.PKCS7(128).padder(); data = p.update(data) + p.finalize()
        e = c.encryptor(); return e.update(data) + e.finalize()
    d = c.decryptor(); out = d.update(data) + d.finalize()
    u = padding.PKCS7(128).unpadder(); return u.update(out) + u.finalize()

def decode(frame: bytes) -> bytes:
    if frame.startswith(b"!"):
        frame = frame[frame.index(b"!", 1) + 1:]
    assert frame.startswith(b"#AES:"), frame[:20]
    clear = aes(frame[5:], False).lstrip(b"!")
    raw = zlib.decompress(clear)
    body = raw[32:]
    assert md5(body) == raw[:32].decode(), "bad md5"
    return body[5 + 10 + 1 + 4 + 1:]

g_global, g_local = int(time.time()) % 100000, 0
def encode(msg: bytes) -> bytes:
    global g_global, g_local
    g_local += 1
    if g_local >= 9997:
        g_local = 0; g_global += 1
    tmp = b"%05d%010d:%04d:" % (random.randint(0, 65535), g_global, g_local) + msg
    fin = md5(tmp).encode() + tmp
    comp = zlib.compress(fin)
    cmp_size = len(comp) + 1
    bf = (8 - cmp_size % 8) % 8
    plain = b"!" * (bf + 1) + comp
    return b"#AES:" + aes(plain, True)

STATE = sys.argv[2] if len(sys.argv) > 2 else "/tmp/fm"
PORT = int(sys.argv[1]) if len(sys.argv) > 1 else 1514
os.makedirs(STATE, exist_ok=True)
EVF = open(os.path.join(STATE, "events.tsv"), "a", buffering=1)
CTL = open(os.path.join(STATE, "control.tsv"), "a", buffering=1)

def mode():
    try:
        return open(os.path.join(STATE, "mode")).read().strip() or "normal"
    except FileNotFoundError:
        return "normal"

async def handle(reader, writer):
    peer = writer.get_extra_info("peername")
    CTL.write(f"{time.time():.3f}\tCONNECT\t{peer}\n")
    try:
        while True:
            while mode() == "stall":
                await asyncio.sleep(0.2)
            hdr = await reader.readexactly(4)
            (n,) = struct.unpack("<I", hdr)
            frame = await reader.readexactly(n)
            try:
                msg = decode(frame)
            except Exception as e:
                CTL.write(f"{time.time():.3f}\tBADFRAME\t{e}\n"); continue
            now = time.time()
            if msg.startswith(b"#!-"):
                CTL.write(f"{now:.3f}\tCTRL\t{msg[:60]!r}\n")
                if b"agent shutdown" in msg:
                    continue
                out = encode(b"#!-agent ack ")
                writer.write(struct.pack("<I", len(out)) + out)
                await writer.drain()
            else:
                if mode() == "sink":
                    CTL.write(f"{now:.3f}\tSUNK\t{msg[:80]!r}\n")
                    continue
                EVF.write(f"{now:.3f}\t{msg.decode(errors='replace')}\n")
    except (asyncio.IncompleteReadError, ConnectionError) as e:
        CTL.write(f"{time.time():.3f}\tDISCONNECT\t{type(e).__name__}\n")
    finally:
        try:
            writer.close()
        except Exception:
            pass

async def main():
    srv = await asyncio.start_server(handle, "127.0.0.1", PORT)
    CTL.write(f"{time.time():.3f}\tLISTEN\t{PORT}\n")
    async with srv:
        await srv.serve_forever()

asyncio.run(main())
