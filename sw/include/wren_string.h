/*
 * wren_string.h - the four memory functions GCC may call even with
 * -ffreestanding (struct copies, large initialisers). Implemented in
 * sw/lib/mem.c; on the host the C library provides them.
 */
#ifndef WREN_STRING_H
#define WREN_STRING_H

#include <stddef.h>

void *memcpy(void *dst, const void *src, size_t n);
void *memmove(void *dst, const void *src, size_t n);
void *memset(void *dst, int c, size_t n);
int memcmp(const void *a, const void *b, size_t n);

#endif /* WREN_STRING_H */
