import hashlib
import sys

SOURCES = ["sw/boot/boot.c", "sw/boot/start.S", "sw/boot/rom.ld", "sw/include/wren.h", "scripts/boot.sh"]


def src_hash(ram_words, rom_words):
    h = hashlib.sha256()
    for p in SOURCES:
        h.update(p.encode() + b"\0")
        h.update(open(p, "rb").read().replace(b"\r\n", b"\n"))
        h.update(b"\0")
    h.update(f"RAM_WORDS={ram_words};ROM_WORDS={rom_words}".encode())
    return h.hexdigest()


def pkg_hash(path):
    for line in open(path):
        if "BOOT_ROM_SRC" in line and '"' in line:
            return line.split('"')[1]
    return None


def write(src, dst, words, ram_words):
    data = [l.strip() for l in open(src) if l.strip()]
    if len(data) > words:
        sys.exit(f"{src}: {len(data)} words do not fit into {words}")
    for w in data:
        int(w, 16)
        if len(w) != 8:
            sys.exit(f"{src}: bad word {w!r}")
    out = [
        "library ieee;",
        "use ieee.std_logic_1164.all;",
        "",
        "package boot_rom_pkg is",
        f"    constant BOOT_ROM_WORDS : positive := {words};",
        f'    constant BOOT_ROM_SRC : string := "{src_hash(ram_words, words) if ram_words is not None else "none"}";',
        "    type boot_rom_t is array (0 to BOOT_ROM_WORDS - 1) of std_logic_vector(31 downto 0);",
        "    constant BOOT_ROM : boot_rom_t := (",
    ]
    for i, w in enumerate(data):
        out.append(f'        {i} => x"{w.upper()}",')
    out.append('        others => x"00000000"')
    out.append("    );")
    out.append("end package boot_rom_pkg;")
    open(dst, "w").write("\n".join(out) + "\n")
    print(f"{dst}: {len(data)} of {words} words")


def check(pkg, words, ram_words):
    want = src_hash(ram_words, words)
    got = pkg_hash(pkg)
    if got != want:
        print(f"FAIL {pkg} was generated from other sources than {', '.join(SOURCES)} "
              f"(RAM_WORDS={ram_words}): run scripts/boot_rom.sh and commit it")
        sys.exit(1)
    print(f"OK {pkg} matches the bootloader sources (RAM_WORDS={ram_words})")


def main():
    a = sys.argv[1:]
    if len(a) == 4 and a[0] == "--check":
        check(a[1], int(a[2]), int(a[3]))
    elif len(a) in (3, 4):
        write(a[0], a[1], int(a[2]), int(a[3]) if len(a) == 4 else None)
    else:
        sys.exit("usage: rom_pkg.py <in.hex> <out.vhd> <rom_words> [<ram_words>]\n"
                 "       rom_pkg.py --check <pkg.vhd> <rom_words> <ram_words>")


main()