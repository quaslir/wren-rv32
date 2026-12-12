/*
 * wren_test.h - helpers for self-checking C tests (sw/tests/c).
 *
 * Protocol: main() returns WREN_TEST_PASS (0x600D) when every check passes,
 * otherwise the source line of the first failing CHECK. crt0 copies the
 * return value into a0 and halts; tb_cpu_prog compares it with EXPECTED.
 *
 * The same file builds on the host (scripts/sw_tests.sh does this first),
 * so a broken test is told apart from a broken CPU.
 */
#ifndef WREN_TEST_H
#define WREN_TEST_H

#include <stdint.h>
#include <stddef.h>

#define WREN_TEST_PASS 0x600D

/* Hide a value from the optimiser so a check cannot be folded at compile time. */
#define OPAQUE(x) __asm__ volatile("" : "+r"(x))

#if defined(__clang__)
#define NOINLINE __attribute__((noinline))
#else
#define NOINLINE __attribute__((noipa))
#endif

#define CHECK(cond)       do { if (!(cond)) return __LINE__; } while (0)
#define CHECK_EQ(a, b)    CHECK((a) == (b))
#define RUN(fn)           do { int r_ = (fn)(); if (r_) return r_; } while (0)
#define TEST_PASS()       return WREN_TEST_PASS

/* Deterministic pseudo-random numbers (Numerical Recipes LCG). */
static uint32_t wren_rng_state __attribute__((unused)) = 0x12345678u;

static inline __attribute__((unused)) void rng_seed(uint32_t s) { wren_rng_state = s; }

static inline __attribute__((unused)) uint32_t rng_next(void)
{
    wren_rng_state = wren_rng_state * 1664525u + 1013904223u;
    return wren_rng_state;
}

#endif /* WREN_TEST_H */
