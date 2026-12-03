#!/usr/bin/env python3
import argparse
import struct
import sys
import time
import zlib

try:
    import serial
except ImportError:
    sys.exit("pyserial is missing: pip install pyserial (Arch: sudo pacman -S python-pyserial)")


def read_image(path):
    if path.endswith(".hex"):
        with open(path) as f:
            words = [int(line, 16) for line in f if line.strip()]
        return b"".join(struct.pack("<I", w) for w in words)
    with open(path, "rb") as f:
        data = f.read()
    return data + b"\0" * ((-len(data)) % 4)


def wait_banner(port, timeout):
    buf = b""
    end = time.time() + timeout if timeout else None
    while b"wren boot" not in buf:
        if end and time.time() > end:
            sys.exit("no 'wren boot' banner (is the board reset? right port? same baud?)")
        buf = (buf + port.read(64))[-64:]


def read_line(port, timeout):
    buf = b""
    end = time.time() + timeout
    while b"\n" not in buf and time.time() < end:
        buf += port.read(64)
    line, _, rest = buf.partition(b"\n")
    return line.strip(), rest


def main():
    ap = argparse.ArgumentParser(description="Load a program into wren RAM through the boot ROM (UART)")
    ap.add_argument("port", help="serial port, e.g. /dev/ttyACM0")
    ap.add_argument("image", help="program image: .bin or .hex (one 32-bit word per line)")
    ap.add_argument("-b", "--baud", type=int, default=115200)
    ap.add_argument("--max", type=int, default=3584, help="largest image the loader accepts (RAM - 512 bytes)")
    ap.add_argument("--no-wait", action="store_true", help="send at once instead of waiting for the banner")
    ap.add_argument("-t", "--terminal", action="store_true", help="stay connected and print the program output")
    args = ap.parse_args()

    img = read_image(args.image)
    if not img:
        sys.exit("empty image")
    if len(img) > args.max:
        sys.exit(f"image is {len(img)} bytes, the loader accepts at most {args.max}")

    port = serial.Serial(args.port, args.baud, timeout=0.05)
    port.reset_input_buffer()
    if not args.no_wait:
        print("press KEY0 on the board...", flush=True)
        wait_banner(port, 0)

    packet = b"WREN" + struct.pack("<I", len(img)) + img + struct.pack("<I", zlib.crc32(img) & 0xFFFFFFFF)
    t0 = time.time()
    port.write(packet)
    port.flush()
    line, rest = read_line(port, 2.0 + 12 * len(packet) / args.baud)
    if line != b"OK":
        sys.exit(f"loader replied {line!r} instead of b'OK'")
    print(f"OK: {len(img)} bytes in {time.time() - t0:.2f} s, program started", flush=True)

    if args.terminal:
        sys.stdout.write(rest.decode(errors="replace"))
        sys.stdout.flush()
        try:
            while True:
                data = port.read(256)
                if data:
                    sys.stdout.write(data.decode(errors="replace"))
                    sys.stdout.flush()
        except KeyboardInterrupt:
            pass


if __name__ == "__main__":
    main()