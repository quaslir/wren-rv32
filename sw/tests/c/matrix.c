/*
 * matrix.c - integer matrix arithmetic checked through algebraic identities
 * instead of stored answers: A*I = A, (A*B)^T = B^T * A^T, tr(AB) = tr(BA),
 * (A*B)*C = A*(B*C), plus a fixed 2x2 determinant and a dot product.
 */
#include "wren_test.h"

#define N 6

typedef int32_t mat[N][N];

static mat A, B, C, T1, T2, T3;

static void fill(mat m, int32_t span)
{
    for (int r = 0; r < N; r++) {
        for (int c = 0; c < N; c++) {
            m[r][c] = (int32_t)(rng_next() % (uint32_t)(2 * span + 1)) - span;
        }
    }
}

static void identity(mat m)
{
    for (int r = 0; r < N; r++) {
        for (int c = 0; c < N; c++) {
            m[r][c] = r == c;
        }
    }
}

NOINLINE static void mul(mat out, mat x, mat y)
{
    for (int r = 0; r < N; r++) {
        for (int c = 0; c < N; c++) {
            int32_t s = 0;
            for (int k = 0; k < N; k++) {
                s += x[r][k] * y[k][c];
            }
            out[r][c] = s;
        }
    }
}

static void transpose(mat out, mat x)
{
    for (int r = 0; r < N; r++) {
        for (int c = 0; c < N; c++) {
            out[c][r] = x[r][c];
        }
    }
}

static int equal(mat x, mat y)
{
    for (int r = 0; r < N; r++) {
        for (int c = 0; c < N; c++) {
            if (x[r][c] != y[r][c]) {
                return 0;
            }
        }
    }
    return 1;
}

static int32_t trace(mat x)
{
    int32_t t = 0;
    for (int i = 0; i < N; i++) {
        t += x[i][i];
    }
    return t;
}

int main(void)
{
    rng_seed(77);
    fill(A, 50);
    fill(B, 50);
    fill(C, 9);

    identity(T1);
    mul(T2, A, T1);
    CHECK(equal(T2, A));
    mul(T2, T1, B);
    CHECK(equal(T2, B));

    /* (A*B)^T == B^T * A^T */
    mul(T1, A, B);
    transpose(T2, T1);
    mat at, bt;
    transpose(at, A);
    transpose(bt, B);
    mul(T3, bt, at);
    CHECK(equal(T2, T3));

    /* tr(AB) == tr(BA) */
    mul(T2, B, A);
    CHECK_EQ(trace(T1), trace(T2));

    /* (A*B)*C == A*(B*C) */
    mul(T2, T1, C);
    mul(T3, B, C);
    mul(T1, A, T3);
    CHECK(equal(T1, T2));

    /* fixed values */
    int32_t a = 3, b = -7, c = 11, d = 5;
    OPAQUE(a);
    OPAQUE(d);
    CHECK_EQ(a * d - b * c, 92);
    int32_t u[4] = {1, -2, 3, -4}, v[4] = {5, 6, -7, 8};
    int32_t dot = 0;
    for (int i = 0; i < 4; i++) {
        dot += u[i] * v[i];
    }
    CHECK_EQ(dot, 5 - 12 - 21 - 32);
    TEST_PASS();
}
