/*
 * sort.c - recursive quicksort, insertion sort and heapsort on the same
 * pseudo-random data; all three must agree, be ordered and be a
 * permutation of the input (sum and xor unchanged).
 */
#include "wren_test.h"

#define N 96

static int32_t input[N];
static int32_t a[N], b[N], c[N];

static void swap(int32_t *x, int32_t *y)
{
    int32_t t = *x;
    *x = *y;
    *y = t;
}

NOINLINE static void quicksort(int32_t *v, int lo, int hi)
{
    while (lo < hi) {
        int32_t pivot = v[lo + (hi - lo) / 2];
        int i = lo, j = hi;
        while (i <= j) {
            while (v[i] < pivot) {
                i++;
            }
            while (v[j] > pivot) {
                j--;
            }
            if (i <= j) {
                swap(&v[i], &v[j]);
                i++;
                j--;
            }
        }
        /* recurse into the smaller half to bound the stack depth */
        if (j - lo < hi - i) {
            quicksort(v, lo, j);
            lo = i;
        } else {
            quicksort(v, i, hi);
            hi = j;
        }
    }
}

NOINLINE static void insertion_sort(int32_t *v, int n)
{
    for (int i = 1; i < n; i++) {
        int32_t key = v[i];
        int j = i - 1;
        while (j >= 0 && v[j] > key) {
            v[j + 1] = v[j];
            j--;
        }
        v[j + 1] = key;
    }
}

static void sift_down(int32_t *v, int root, int n)
{
    for (;;) {
        int child = 2 * root + 1;
        if (child >= n) {
            return;
        }
        if (child + 1 < n && v[child + 1] > v[child]) {
            child++;
        }
        if (v[root] >= v[child]) {
            return;
        }
        swap(&v[root], &v[child]);
        root = child;
    }
}

NOINLINE static void heapsort(int32_t *v, int n)
{
    for (int i = n / 2 - 1; i >= 0; i--) {
        sift_down(v, i, n);
    }
    for (int end = n - 1; end > 0; end--) {
        swap(&v[0], &v[end]);
        sift_down(v, 0, end);
    }
}

int main(void)
{
    rng_seed(2024);
    for (int i = 0; i < N; i++) {
        int32_t r = (int32_t)rng_next();
        if (i % 7 == 0) {
            r %= 16;                            /* duplicates and small values */
        }
        input[i] = r;
    }
    input[5] = INT32_MIN;                       /* extremes */
    input[9] = INT32_MAX;

    uint32_t sum = 0, x = 0;
    for (int i = 0; i < N; i++) {
        a[i] = b[i] = c[i] = input[i];
        sum += (uint32_t)input[i];
        x ^= (uint32_t)input[i];
    }

    quicksort(a, 0, N - 1);
    insertion_sort(b, N);
    heapsort(c, N);

    uint32_t s2 = 0, x2 = 0;
    for (int i = 0; i < N; i++) {
        CHECK_EQ(a[i], b[i]);
        CHECK_EQ(a[i], c[i]);
        if (i > 0) {
            CHECK(a[i - 1] <= a[i]);
        }
        s2 += (uint32_t)a[i];
        x2 ^= (uint32_t)a[i];
    }
    CHECK_EQ(s2, sum);
    CHECK_EQ(x2, x);
    CHECK_EQ(a[0], INT32_MIN);
    CHECK_EQ(a[N - 1], INT32_MAX);

    /* reverse-sorted input, and sorting already sorted data */
    for (int i = 0; i < N; i++) {
        b[i] = N - i;
        c[i] = N - i;
    }
    quicksort(b, 0, N - 1);
    heapsort(c, N);
    heapsort(b, N);
    for (int i = 0; i < N; i++) {
        CHECK_EQ(b[i], i + 1);
        CHECK_EQ(c[i], i + 1);
    }
    TEST_PASS();
}
