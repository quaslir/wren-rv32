/*
 * recursion.c - calls and the stack: recursive and mutually recursive
 * functions, Ackermann, Towers of Hanoi, many arguments (some on the stack),
 * function-pointer tables, variadic functions and returning structs.
 */
#include "wren_test.h"

#include <stdarg.h>

NOINLINE static uint32_t fib(uint32_t n)
{
    return n < 2u ? n : fib(n - 1u) + fib(n - 2u);
}

NOINLINE static uint32_t ackermann(uint32_t m, uint32_t n)
{
    if (m == 0u) {
        return n + 1u;
    }
    if (n == 0u) {
        return ackermann(m - 1u, 1u);
    }
    return ackermann(m - 1u, ackermann(m, n - 1u));
}

static uint32_t hanoi_moves;

NOINLINE static void hanoi(uint32_t n, int from, int to, int via)
{
    if (n == 0u) {
        return;
    }
    hanoi(n - 1u, from, via, to);
    hanoi_moves++;
    hanoi(n - 1u, via, to, from);
}

NOINLINE static int is_odd(uint32_t n);

NOINLINE static int is_even(uint32_t n)
{
    return n == 0u ? 1 : is_odd(n - 1u);
}

NOINLINE static int is_odd(uint32_t n)
{
    return n == 0u ? 0 : is_even(n - 1u);
}

NOINLINE static uint32_t gcd(uint32_t a, uint32_t b)
{
    return b == 0u ? a : gcd(b, a % b);
}

/* ten arguments: a0-a7 in registers, the last two on the stack */
NOINLINE static int32_t weighted(int32_t a, int32_t b, int32_t c, int32_t d, int32_t e,
                                 int32_t f, int32_t g, int32_t h, int32_t i, int32_t j)
{
    return a * 1 + b * 2 + c * 3 + d * 4 + e * 5 + f * 6 + g * 7 + h * 8 + i * 9 + j * 10;
}

NOINLINE static int64_t wide(int64_t a, int32_t b, int64_t c, int32_t d, int64_t e)
{
    return a - (int64_t)b + c - (int64_t)d + e;
}

static int32_t op_add(int32_t a, int32_t b) { return a + b; }
static int32_t op_sub(int32_t a, int32_t b) { return a - b; }
static int32_t op_mul(int32_t a, int32_t b) { return a * b; }
static int32_t op_max(int32_t a, int32_t b) { return a > b ? a : b; }

static int32_t (*const ops[])(int32_t, int32_t) = {op_add, op_sub, op_mul, op_max};

NOINLINE static int32_t sum_va(int count, ...)
{
    va_list ap;
    va_start(ap, count);
    int32_t s = 0;
    for (int i = 0; i < count; i++) {
        s += va_arg(ap, int32_t);
    }
    va_end(ap);
    return s;
}

struct pair {
    uint32_t q, r;
    uint32_t pad[3];          /* large enough to be returned through memory */
};

NOINLINE static struct pair divmod(uint32_t a, uint32_t b)
{
    struct pair p = {a / b, a % b, {1u, 2u, 3u}};
    return p;
}

int main(void)
{
    uint32_t n = 15u;
    OPAQUE(n);
    CHECK_EQ(fib(n), 610u);
    CHECK_EQ(fib(1u), 1u);

    CHECK_EQ(ackermann(2u, 3u), 9u);
    CHECK_EQ(ackermann(3u, 3u), 61u);

    hanoi(10u, 0, 2, 1);
    CHECK_EQ(hanoi_moves, 1023u);

    CHECK(is_even(100u));
    CHECK(is_odd(77u));
    CHECK(!is_odd(64u));

    CHECK_EQ(gcd(1071u, 462u), 21u);
    CHECK_EQ(gcd(17u, 5u), 1u);

    CHECK_EQ(weighted(1, 2, 3, 4, 5, 6, 7, 8, 9, 10), 385);
    CHECK_EQ(weighted(-1, 0, 0, 0, 0, 0, 0, 0, 0, -1), -11);
    CHECK_EQ(wide(0x100000000ll, 1, -0x80000000ll, -2, 5), 0x80000006ll);

    int32_t x = 12, y = -5;
    OPAQUE(x);
    OPAQUE(y);
    uint32_t sel = 0;
    OPAQUE(sel);
    CHECK_EQ(ops[sel](x, y), 7);
    CHECK_EQ(ops[sel + 1u](x, y), 17);
    CHECK_EQ(ops[sel + 2u](x, y), -60);
    CHECK_EQ(ops[sel + 3u](x, y), 12);

    CHECK_EQ(sum_va(4, 1, 2, 3, 4), 10);
    CHECK_EQ(sum_va(9, 1, 1, 1, 1, 1, 1, 1, 1, -8), 0);
    CHECK_EQ(sum_va(0), 0);

    struct pair p = divmod(1000u, 7u);
    CHECK_EQ(p.q, 142u);
    CHECK_EQ(p.r, 6u);
    CHECK_EQ(p.pad[2], 3u);
    TEST_PASS();
}
