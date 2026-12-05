import sys

def main():
    if len(sys.argv) != 4:
        sys.exit("usage: rom_pkg.py <in.hex> <out.vhd> <words>")
    src, dst, words = sys.argv[1], sys.argv[2], int(sys.argv[3])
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

main()