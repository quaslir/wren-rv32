/*
 * bitops.c - bit manipulation built from RV32I shifts and logic:
 * popcount, count leading/trailing zeros, bit reversal, byte swap, rotates,
 * sign extension of narrow fields, variable shifts and C bit-fields.
 */
#include "wren_test.h"

NOINLINE static uint32_t popcount(uint32_t x)
{
    uint32_t n = 0;
    while (x) {
        x &= x - 1u;
        n++;
    }
    return n;
}

NOINLINE static uint32_t popcount_swar(uint32_t x)
{
    x = x - ((x >> 1) & 0x55555555u);
    x = (x & 0x33333333u) + ((x >> 2) & 0x33333333u);
    x = (x + (x >> 4)) & 0x0F0F0F0Fu;
    x += x >> 8;
    x += x >> 16;
    return x & 0x3Fu;
}

NOINLINE static uint32_t clz(uint32_t x)
{
    if (x == 0u) {
        return 32u;
    }
    uint32_t n = 0;
    if (!(x & 0xFFFF0000u)) { n += 16u; x <<= 16; }
    if (!(x & 0xFF000000u)) { n += 8u;  x <<= 8; }
    if (!(x & 0xF0000000u)) { n += 4u;  x <<= 4; }
    if (!(x & 0xC0000000u)) { n += 2u;  x <<= 2; }
    if (!(x & 0x80000000u)) { n += 1u; }
    return n;
}

NOINLINE static uint32_t ctz(uint32_t x)
{
    if (x == 0u) {
        return 32u;
    }
    uint32_t n = 0;
    while (!(x & 1u)) {
        x >>= 1;
        n++;
    }
    return n;
}

NOINLINE static uint32_t bitrev(uint32_t x)
{
    x = ((x >> 1) & 0x55555555u) | ((x & 0x55555555u) << 1);
    x = ((x >> 2) & 0x33333333u) | ((x & 0x33333333u) << 2);
    x = ((x >> 4) & 0x0F0F0F0Fu) | ((x & 0x0F0F0F0Fu) << 4);
    x = ((x >> 8) & 0x00FF00FFu) | ((x & 0x00FF00FFu) << 8);
    return (x >> 16) | (x << 16);
}

NOINLINE static uint32_t bswap(uint32_t x)
{
    return (x >> 24) | ((x >> 8) & 0xFF00u) | ((x << 8) & 0xFF0000u) | (x << 24);
}

static uint32_t rotl(uint32_t x, uint32_t k) { k &= 31u; return k ? (x << k) | (x >> (32u - k)) : x; }
static uint32_t rotr(uint32_t x, uint32_t k) { k &= 31u; return k ? (x >> k) | (x << (32u - k)) : x; }

/* sign-extend the low `bits` bits of x */
NOINLINE static int32_t sext(uint32_t x, uint32_t bits)
{
    uint32_t m = 1u << (bits - 1u);
    x &= (bits == 32u) ? 0xFFFFFFFFu : (1u << bits) - 1u;
    return (int32_t)((x ^ m) - m);
}

struct fields {
    uint32_t a : 3;
    int32_t  b : 5;
    uint32_t c : 24;
};

int main(void)
{
    uint32_t v = 0x12345678u;
    OPAQUE(v);
    CHECK_EQ(popcount(v), 13u);
    CHECK_EQ(popcount(0u), 0u);
    CHECK_EQ(popcount(0xFFFFFFFFu), 32u);
    CHECK_EQ(clz(v), 3u);
    CHECK_EQ(clz(1u), 31u);
    CHECK_EQ(clz(0u), 32u);
    CHECK_EQ(ctz(v), 3u);
    CHECK_EQ(ctz(0x80000000u), 31u);
    CHECK_EQ(bitrev(v), 0x1E6A2C48u);
    CHECK_EQ(bitrev(1u), 0x80000000u);
    CHECK_EQ(bswap(0x11223344u), 0x44332211u);
    CHECK_EQ(rotl(0x80000001u, 1u), 0x00000003u);
    CHECK_EQ(rotr(0x00000001u, 1u), 0x80000000u);
    CHECK_EQ(sext(0x800u, 12u), -2048);
    CHECK_EQ(sext(0x7FFu, 12u), 2047);
    CHECK_EQ(sext(0xFFu, 8u), -1);
    CHECK_EQ(sext(0x1234FFFFu, 16u), -1);
    CHECK_EQ(sext(0x80000000u, 32u), INT32_MIN);

    /* properties over pseudo-random values */
    rng_seed(31337);
    for (int i = 0; i < 200; i++) {
        uint32_t x = rng_next();
        uint32_t k = rng_next() & 31u;
        CHECK_EQ(popcount(x), popcount_swar(x));
        CHECK_EQ(popcount(x) + popcount(~x), 32u);
        CHECK_EQ(bitrev(bitrev(x)), x);
        CHECK_EQ(bswap(bswap(x)), x);
        CHECK_EQ(rotl(rotr(x, k), k), x);
        CHECK_EQ(clz(x), ctz(bitrev(x)));
        CHECK_EQ(popcount(rotl(x, k)), popcount(x));
        CHECK_EQ((uint32_t)((int32_t)x >> 31), (x & 0x80000000u) ? 0xFFFFFFFFu : 0u);
        CHECK_EQ((x << k) >> k, x & (0xFFFFFFFFu >> k));
        CHECK_EQ((uint32_t)((int32_t)(x << k) >> k), (uint32_t)sext(x, 32u - k));
    }

    struct fields f = {0, 0, 0};
    uint32_t seven = 7u;
    OPAQUE(seven);
    f.a = seven + 1u;          /* wraps to 0 in 3 bits */
    f.b = -16;
    f.c = 0xABCDEFu;
    CHECK_EQ(f.a, 0u);
    CHECK_EQ(f.b, -16);
    CHECK_EQ(f.c, 0xABCDEFu);
    f.a = seven;
    f.b += 31;                 /* -16 + 31 = 15 */
    CHECK_EQ(f.a, 7u);
    CHECK_EQ(f.b, 15);
    CHECK_EQ(f.c, 0xABCDEFu);
    CHECK_EQ(sizeof f, 4u);
    TEST_PASS();
}
