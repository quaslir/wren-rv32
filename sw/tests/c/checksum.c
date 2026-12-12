/*
 * checksum.c - CRC-32 (bitwise and table-driven), CRC-16/CCITT-FALSE,
 * Adler-32 and FNV-1a against published check values.
 */
#include "wren_test.h"

static uint32_t crc_table[256];

static const char *hide(const char *p)
{
    OPAQUE(p);
    return p;
}

static size_t length(const char *s)
{
    size_t n = 0;
    while (s[n]) {
        n++;
    }
    return n;
}

NOINLINE static uint32_t crc32_bitwise(const uint8_t *p, size_t n)
{
    uint32_t crc = 0xFFFFFFFFu;
    while (n--) {
        crc ^= *p++;
        for (int k = 0; k < 8; k++) {
            crc = (crc >> 1) ^ (0xEDB88320u & (0u - (crc & 1u)));
        }
    }
    return ~crc;
}

static void crc32_init(void)
{
    for (uint32_t i = 0; i < 256; i++) {
        uint32_t c = i;
        for (int k = 0; k < 8; k++) {
            c = (c & 1u) ? (c >> 1) ^ 0xEDB88320u : c >> 1;
        }
        crc_table[i] = c;
    }
}

NOINLINE static uint32_t crc32_table(const uint8_t *p, size_t n)
{
    uint32_t crc = 0xFFFFFFFFu;
    while (n--) {
        crc = crc_table[(crc ^ *p++) & 0xFFu] ^ (crc >> 8);
    }
    return ~crc;
}

NOINLINE static uint16_t crc16_ccitt(const uint8_t *p, size_t n)
{
    uint16_t crc = 0xFFFFu;
    while (n--) {
        crc ^= (uint16_t)(*p++ << 8);
        for (int k = 0; k < 8; k++) {
            crc = (crc & 0x8000u) ? (uint16_t)((crc << 1) ^ 0x1021u) : (uint16_t)(crc << 1);
        }
    }
    return crc;
}

NOINLINE static uint32_t adler32(const uint8_t *p, size_t n)
{
    uint32_t a = 1, b = 0;
    while (n--) {
        a = (a + *p++) % 65521u;
        b = (b + a) % 65521u;
    }
    return (b << 16) | a;
}

NOINLINE static uint32_t fnv1a(const uint8_t *p, size_t n)
{
    uint32_t h = 2166136261u;
    while (n--) {
        h ^= *p++;
        h *= 16777619u;
    }
    return h;
}

int main(void)
{
    const uint8_t *check = (const uint8_t *)hide("123456789");
    size_t n = length((const char *)check);
    CHECK_EQ(n, 9u);

    CHECK_EQ(crc32_bitwise(check, n), 0xCBF43926u);
    crc32_init();
    CHECK_EQ(crc_table[1], 0x77073096u);
    CHECK_EQ(crc_table[255], 0x2D02EF8Du);
    CHECK_EQ(crc32_table(check, n), 0xCBF43926u);
    CHECK_EQ(crc16_ccitt(check, n), 0x29B1u);

    const uint8_t *wiki = (const uint8_t *)hide("Wikipedia");
    CHECK_EQ(adler32(wiki, length((const char *)wiki)), 0x11E60398u);

    const uint8_t *empty = (const uint8_t *)hide("");
    CHECK_EQ(crc32_table(empty, 0), 0u);
    CHECK_EQ(fnv1a(empty, 0), 0x811C9DC5u);
    CHECK_EQ(fnv1a((const uint8_t *)hide("a"), 1), 0xE40C292Cu);

    /* both CRC implementations agree on longer pseudo-random data */
    static uint8_t blob[300];
    rng_seed(99);
    for (size_t i = 0; i < sizeof blob; i++) {
        blob[i] = (uint8_t)(rng_next() >> 24);
    }
    CHECK_EQ(crc32_bitwise(blob, sizeof blob), crc32_table(blob, sizeof blob));
    TEST_PASS();
}
