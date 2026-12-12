/*
 * strings.c - byte-oriented code: string length/compare/copy/reverse,
 * integer <-> text conversion in several bases, a switch-based character
 * classifier (compiled without jump tables) and a tiny tokenizer.
 */
#include "wren_test.h"

NOINLINE static size_t str_len(const char *s)
{
    const char *p = s;
    while (*p) {
        p++;
    }
    return (size_t)(p - s);
}

NOINLINE static int str_cmp(const char *a, const char *b)
{
    while (*a && *a == *b) {
        a++;
        b++;
    }
    return (int)(uint8_t)*a - (int)(uint8_t)*b;
}

NOINLINE static char *str_cpy(char *dst, const char *src)
{
    char *d = dst;
    while ((*d++ = *src++) != '\0') {
    }
    return dst;
}

NOINLINE static void str_rev(char *s)
{
    size_t n = str_len(s);
    for (size_t i = 0; i < n / 2; i++) {
        char t = s[i];
        s[i] = s[n - 1 - i];
        s[n - 1 - i] = t;
    }
}

/* signed integer to text in base 2..16 */
NOINLINE static char *to_text(int32_t v, unsigned base, char *buf)
{
    uint32_t u = v < 0 ? 0u - (uint32_t)v : (uint32_t)v;
    char *p = buf;
    do {
        *p++ = "0123456789abcdef"[u % base];
        u /= base;
    } while (u);
    if (v < 0) {
        *p++ = '-';
    }
    *p = '\0';
    str_rev(buf);
    return buf;
}

NOINLINE static int32_t from_text(const char *s)
{
    int neg = 0;
    while (*s == ' ' || *s == '\t') {
        s++;
    }
    if (*s == '-' || *s == '+') {
        neg = *s++ == '-';
    }
    uint32_t v = 0;
    while (*s >= '0' && *s <= '9') {
        v = v * 10u + (uint32_t)(*s++ - '0');
    }
    return neg ? (int32_t)(0u - v) : (int32_t)v;
}

enum kind { K_OTHER, K_SPACE, K_DIGIT, K_UPPER, K_LOWER, K_PUNCT };

NOINLINE static enum kind classify(char c)
{
    switch (c) {
    case ' ': case '\t': case '\n': case '\r':
        return K_SPACE;
    case '0': case '1': case '2': case '3': case '4':
    case '5': case '6': case '7': case '8': case '9':
        return K_DIGIT;
    case '.': case ',': case ';': case ':': case '!': case '?':
        return K_PUNCT;
    default:
        if (c >= 'A' && c <= 'Z') {
            return K_UPPER;
        }
        if (c >= 'a' && c <= 'z') {
            return K_LOWER;
        }
        return K_OTHER;
    }
}

static void to_upper(char *s)
{
    for (; *s; s++) {
        if (classify(*s) == K_LOWER) {
            *s = (char)(*s - 'a' + 'A');
        }
    }
}

/* count words and sum the numbers in a line */
static int tokenize(const char *s, int32_t *num_sum)
{
    int words = 0;
    *num_sum = 0;
    while (*s) {
        while (classify(*s) == K_SPACE) {
            s++;
        }
        if (!*s) {
            break;
        }
        words++;
        if (classify(*s) == K_DIGIT || (*s == '-' && classify(s[1]) == K_DIGIT)) {
            *num_sum += from_text(s);
        }
        while (*s && classify(*s) != K_SPACE) {
            s++;
        }
    }
    return words;
}

int main(void)
{
    char buf[40];
    const char *hello = "hello, wren";
    OPAQUE(hello);

    CHECK_EQ(str_len(hello), 11u);
    CHECK_EQ(str_len(""), 0u);
    CHECK_EQ(str_cmp(hello, "hello, wren"), 0);
    CHECK(str_cmp("abc", "abd") < 0);
    CHECK(str_cmp("abd", "abc") > 0);
    CHECK(str_cmp("ab", "abc") < 0);
    CHECK(str_cmp("\x80", "\x7f") > 0);      /* compared as unsigned char */

    str_cpy(buf, hello);
    CHECK_EQ(str_cmp(buf, hello), 0);
    str_rev(buf);
    CHECK_EQ(str_cmp(buf, "nerw ,olleh"), 0);
    to_upper(buf);
    CHECK_EQ(str_cmp(buf, "NERW ,OLLEH"), 0);

    CHECK_EQ(str_cmp(to_text(0, 10, buf), "0"), 0);
    CHECK_EQ(str_cmp(to_text(12345, 10, buf), "12345"), 0);
    CHECK_EQ(str_cmp(to_text(-987, 10, buf), "-987"), 0);
    CHECK_EQ(str_cmp(to_text(INT32_MIN, 10, buf), "-2147483648"), 0);
    CHECK_EQ(str_cmp(to_text(INT32_MAX, 16, buf), "7fffffff"), 0);
    CHECK_EQ(str_cmp(to_text(10, 2, buf), "1010"), 0);
    CHECK_EQ(str_cmp(to_text(-8, 8, buf), "-10"), 0);

    CHECK_EQ(from_text("  42"), 42);
    CHECK_EQ(from_text("-2147483648"), INT32_MIN);
    CHECK_EQ(from_text("+17x"), 17);
    CHECK_EQ(from_text("abc"), 0);

    rng_seed(5);
    for (int i = 0; i < 50; i++) {
        int32_t v = (int32_t)rng_next();
        CHECK_EQ(from_text(to_text(v, 10, buf)), v);
    }

    CHECK_EQ(classify('7'), K_DIGIT);
    CHECK_EQ(classify('Q'), K_UPPER);
    CHECK_EQ(classify('q'), K_LOWER);
    CHECK_EQ(classify('\t'), K_SPACE);
    CHECK_EQ(classify('?'), K_PUNCT);
    CHECK_EQ(classify('#'), K_OTHER);

    int32_t sum;
    CHECK_EQ(tokenize("  add 10 and -3 then 100\tdone ", &sum), 7);
    CHECK_EQ(sum, 107);
    CHECK_EQ(tokenize("", &sum), 0);
    CHECK_EQ(sum, 0);
    TEST_PASS();
}
