/*
 * arith.c - integer arithmetic through libgcc on RV32I (no M extension):
 * 32-bit multiply, signed/unsigned division and remainder with C truncation
 * rules, and 64-bit add, multiply, shift and divide.
 */
#include "wren_test.h"


static int test_mul32(void)
{
    int32_t a = 1234, b = -5678;
    OPAQUE(a);
    OPAQUE(b);
    CHECK_EQ(a * b, -7006652);
    CHECK_EQ(b * b, 32239684);

    uint32_t x = 0xFFFFFFFFu, y = 0xFFFFFFFFu;
    OPAQUE(x);
    OPAQUE(y);
    CHECK_EQ(x * y, 1u);

    uint32_t p = 65537u, q = 65535u;
    OPAQUE(p);
    OPAQUE(q);
    CHECK_EQ(p * q, 0xFFFFFFFFu);

    uint32_t s = 0x10000u;
    OPAQUE(s);
    CHECK_EQ(s * s, 0u);

    int32_t z = 0;
    OPAQUE(z);
    CHECK_EQ(a * z, 0);
    return 0;
}

static int test_div32(void)
{
    int32_t a = -7, b = 2;
    OPAQUE(a);
    OPAQUE(b);
    CHECK_EQ(a / b, -3);
    CHECK_EQ(a % b, -1);
    CHECK_EQ(-a / b, 3);
    CHECK_EQ(-a % b, 1);
    CHECK_EQ(-a / -b, -3);
    CHECK_EQ(-a % -b, 1);
    CHECK_EQ(a / -b, 3);
    CHECK_EQ(a % -b, -1);

    uint32_t u = 0xFFFFFFFFu, v = 10u;
    OPAQUE(u);
    OPAQUE(v);
    CHECK_EQ(u / v, 429496729u);
    CHECK_EQ(u % v, 5u);

    uint32_t h = 0x80000000u, three = 3u;
    OPAQUE(h);
    OPAQUE(three);
    CHECK_EQ(h / three, 715827882u);
    CHECK_EQ(h % three, 2u);

    int32_t m = INT32_MIN, two = 2;
    OPAQUE(m);
    OPAQUE(two);
    CHECK_EQ(m / two, -1073741824);
    CHECK_EQ(m % two, 0);

    /* identity (n / d) * d + n % d == n for many operands */
    rng_seed(1);
    for (int i = 0; i < 300; i++) {
        int32_t n = (int32_t)rng_next();
        int32_t d = (int32_t)(rng_next() % 201u) - 100;
        if (d == 0 || (n == INT32_MIN && d == -1)) {
            continue;
        }
        int32_t qs = n / d, rs = n % d;
        CHECK_EQ(qs * d + rs, n);
        CHECK((rs == 0) || ((rs < 0) == (n < 0)));
        CHECK((rs < 0 ? -rs : rs) < (d < 0 ? -d : d));

        uint32_t un = (uint32_t)n, ud = rng_next() | 1u;
        uint32_t qu = un / ud, ru = un % ud;
        CHECK_EQ(qu * ud + ru, un);
        CHECK(ru < ud);
    }
    return 0;
}

static int test_64bit(void)
{
    uint32_t lo = 0xFFFFFFFFu, hi = 0u;
    OPAQUE(lo);
    OPAQUE(hi);
    uint64_t a = ((uint64_t)hi << 32) | lo;
    CHECK_EQ(a + 1u, 0x100000000ull);
    CHECK_EQ((uint32_t)((a + 1u) >> 32), 1u);
    CHECK_EQ(a * a, 0xFFFFFFFE00000001ull);

    int32_t minus1 = -1;
    OPAQUE(minus1);
    int64_t s = minus1;
    CHECK_EQ(s >> 40, -1);
    CHECK_EQ((uint64_t)s >> 40, 0xFFFFFFull);
    CHECK_EQ((uint64_t)s - 0xFFFFFFFFull, 0xFFFFFFFF00000000ull);

    for (uint32_t k = 0; k < 64; k++) {
        uint32_t kk = k;
        OPAQUE(kk);
        CHECK_EQ((1ull << kk) >> kk, 1ull);
        CHECK_EQ((uint64_t)(INT64_MIN >> kk) >> (63u - kk), ~0ull >> (63u - kk));
    }

    rng_seed(7);
    for (int i = 0; i < 100; i++) {
        uint64_t n = ((uint64_t)rng_next() << 32) | rng_next();
        uint64_t d = ((uint64_t)(rng_next() >> (i % 32)) << (i % 17)) | 1u;
        uint64_t q = n / d, r = n % d;
        CHECK_EQ(q * d + r, n);
        CHECK(r < d);

        int64_t sn = (int64_t)n >> 3, sd = -(int64_t)(d >> 1) - 1;
        int64_t sq = sn / sd, sr = sn % sd;
        CHECK_EQ(sq * sd + sr, sn);
    }
    return 0;
}

static int test_compare(void)
{
    int32_t neg = -1;
    uint32_t big = 0x80000000u;
    OPAQUE(neg);
    OPAQUE(big);
    CHECK(neg < 0);
    CHECK((uint32_t)neg > big);
    CHECK((int32_t)big < neg);
    CHECK(!((int32_t)big > 0));

    int64_t sa = -5, sb = 3;
    uint32_t t = 0;
    OPAQUE(t);
    sa += t;
    CHECK(sa < sb);
    CHECK((uint64_t)sa > (uint64_t)sb);
    return 0;
}

int main(void)
{
    RUN(test_mul32);
    RUN(test_div32);
    RUN(test_64bit);
    RUN(test_compare);
    TEST_PASS();
}
