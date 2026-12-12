/*
 * memory.c - the memory system as C sees it: struct layout and padding,
 * unions and little-endian byte order, byte/halfword arrays, initialised
 * .data, zeroed .bss, .rodata tables, struct copies (memcpy), memmove with
 * overlap, memset, memcmp and pointer arithmetic.
 */
#include "wren_test.h"
#include "wren_string.h"

struct packet {
    uint8_t  tag;
    uint16_t len;
    uint32_t value;
    uint8_t  flags;
};

union word {
    uint32_t w;
    uint16_t h[2];
    uint8_t  b[4];
};

struct big {
    uint32_t v[24];
};

static uint32_t zeroed[32];
static uint32_t initialised[4] = {0xCAFEBABEu, 0x8BADF00Du, 0u, 0xFFFFFFFFu};
static const uint16_t table[8] = {1, 2, 4, 8, 0x8000, 0x7FFF, 0xFFFF, 0};
static volatile uint8_t bytes[64];

static int test_layout(void)
{
    CHECK_EQ(sizeof(struct packet), 12u);
    CHECK_EQ(offsetof(struct packet, len), 2u);
    CHECK_EQ(offsetof(struct packet, value), 4u);
    CHECK_EQ(offsetof(struct packet, flags), 8u);

    struct packet p;
    memset(&p, 0xA5, sizeof p);
    p.tag = 0x11;
    p.len = 0x2233;
    p.value = 0x44556677u;
    p.flags = 0x88;
    OPAQUE(p.tag);
    CHECK_EQ(p.tag, 0x11);
    CHECK_EQ(p.len, 0x2233);
    CHECK_EQ(p.value, 0x44556677u);
    CHECK_EQ(p.flags, 0x88);
    return 0;
}

static int test_endian(void)
{
    union word u;
    u.w = 0x11223344u;
    OPAQUE(u.w);
    CHECK_EQ(u.b[0], 0x44);
    CHECK_EQ(u.b[3], 0x11);
    CHECK_EQ(u.h[0], 0x3344);
    CHECK_EQ(u.h[1], 0x1122);

    u.b[2] = 0xEE;
    CHECK_EQ(u.w, 0x11EE3344u);
    u.h[0] = 0xBEEF;
    CHECK_EQ(u.w, 0x11EEBEEFu);

    uint8_t raw[4] = {0x78, 0x56, 0x34, 0x12};
    uint32_t w;
    memcpy(&w, raw, sizeof w);
    CHECK_EQ(w, 0x12345678u);
    return 0;
}

static int test_sections(void)
{
    for (int i = 0; i < 32; i++) {
        CHECK_EQ(zeroed[i], 0u);
    }
    CHECK_EQ(initialised[0], 0xCAFEBABEu);
    CHECK_EQ(initialised[1], 0x8BADF00Du);
    CHECK_EQ(initialised[3], 0xFFFFFFFFu);

    uint32_t sum = 0;
    for (int i = 0; i < 8; i++) {
        sum += table[i];
    }
    CHECK_EQ(sum, 1u + 2u + 4u + 8u + 0x8000u + 0x7FFFu + 0xFFFFu);

    initialised[2] = 42u;
    zeroed[31] = 7u;
    OPAQUE(initialised[2]);
    CHECK_EQ(initialised[2] + zeroed[31], 49u);
    return 0;
}

static int test_arrays(void)
{
    for (int i = 0; i < 64; i++) {
        bytes[i] = (uint8_t)(i * 7 + 3);
    }
    uint32_t sum = 0;
    for (int i = 63; i >= 0; i--) {
        sum += bytes[i];
    }
    uint32_t want = 0;
    for (int i = 0; i < 64; i++) {
        want += (uint8_t)(i * 7 + 3);
    }
    CHECK_EQ(sum, want);

    int16_t half[10];
    for (int i = 0; i < 10; i++) {
        half[i] = (int16_t)(-3000 * i);
    }
    int32_t hsum = 0;
    for (int i = 0; i < 10; i++) {
        hsum += half[i];
    }
    CHECK_EQ(hsum, -135000);

    uint16_t raw16 = 40000u;
    OPAQUE(raw16);
    int16_t s16 = (int16_t)raw16;            /* GCC: modulo 2^16 */
    CHECK_EQ(s16, -25536);
    int8_t s8 = (int8_t)(uint8_t)(raw16 >> 8); /* 0x9C */
    CHECK_EQ(s8, -100);
    return 0;
}

static int test_copy(void)
{
    struct big a, b;
    for (int i = 0; i < 24; i++) {
        a.v[i] = 0x01010101u * (uint32_t)i;
    }
    b = a;                                   /* may become a memcpy call */
    CHECK_EQ(memcmp(&a, &b, sizeof a), 0);
    b.v[23] = a.v[23] + 1u;                  /* lowest byte differs first */
    CHECK(memcmp(&a, &b, sizeof a) < 0);
    b.v[23] = a.v[23] - 1u;
    CHECK(memcmp(&a, &b, sizeof a) > 0);

    char buf[16] = "0123456789abcde";
    memmove(buf + 2, buf, 8);                /* overlap, copy backwards */
    CHECK_EQ(memcmp(buf, "0101234567abcde", 15), 0);
    memmove(buf, buf + 4, 6);                /* overlap, copy forwards */
    CHECK_EQ(memcmp(buf, "2345674567abcde", 15), 0);

    uint8_t fill[13];
    memset(fill, 0x5A, sizeof fill);
    memset(fill + 3, 0, 5);
    CHECK_EQ(fill[2], 0x5A);
    CHECK_EQ(fill[3], 0);
    CHECK_EQ(fill[7], 0);
    CHECK_EQ(fill[8], 0x5A);

    uint8_t odd_src[11], odd_dst[11];
    for (int i = 0; i < 11; i++) {
        odd_src[i] = (uint8_t)(0xF0 + i);
        odd_dst[i] = 0;
    }
    memcpy(odd_dst + 1, odd_src + 3, 7);     /* unaligned byte copy */
    CHECK_EQ(odd_dst[0], 0);
    CHECK_EQ(odd_dst[1], 0xF3);
    CHECK_EQ(odd_dst[7], 0xF9);
    CHECK_EQ(odd_dst[8], 0);
    return 0;
}

static int test_pointers(void)
{
    uint32_t arr[8];
    for (int i = 0; i < 8; i++) {
        arr[i] = (uint32_t)i * 100u;
    }
    uint32_t *end = &arr[8];
    uint32_t *p = end;
    OPAQUE(p);
    CHECK_EQ(p[-1], 700u);
    CHECK_EQ(*(p - 8), 0u);
    CHECK_EQ(end - arr, 8);

    uint8_t *bp = (uint8_t *)&arr[1];
    CHECK_EQ(bp[0], 100);
    CHECK_EQ((uint8_t *)&arr[2] - bp, 4);

    uint32_t grid[4][5];
    for (int r = 0; r < 4; r++) {
        for (int c = 0; c < 5; c++) {
            grid[r][c] = (uint32_t)(r * 10 + c);
        }
    }
    CHECK_EQ(grid[3][4], 34u);
    CHECK_EQ(((uint32_t *)grid)[2 * 5 + 1], 21u);
    return 0;
}

int main(void)
{
    RUN(test_layout);
    RUN(test_endian);
    RUN(test_sections);
    RUN(test_arrays);
    RUN(test_copy);
    RUN(test_pointers);
    TEST_PASS();
}
