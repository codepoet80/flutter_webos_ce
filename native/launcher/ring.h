// The sound waiting to be played: one side writes it, the SDL audio thread reads.
#pragma once
#include <stdint.h>

#define RING_BYTES 16384  // 4096 frames of 16-bit stereo; a power of two.

typedef struct {
  uint8_t data[RING_BYTES];
  volatile unsigned written, read;  // Counted from the start; they may wrap.
} ring_t;

static inline unsigned ring_room(const ring_t *r) { return RING_BYTES - (r->written - r->read); }

// Takes [n] bytes, which must fit.
static inline void ring_write(ring_t *r, const uint8_t *from, unsigned n) {
  for (unsigned i = 0; i < n; i++) r->data[(r->written + i) % RING_BYTES] = from[i];
  __sync_synchronize();  // The bytes are there before the count says so.
  r->written += n;
}

// Gives [n] bytes, silence where there are none.
static inline void ring_read(ring_t *r, uint8_t *to, unsigned n) {
  unsigned have = r->written - r->read, take = n < have ? n : have;
  __sync_synchronize();
  for (unsigned i = 0; i < take; i++) to[i] = r->data[(r->read + i) % RING_BYTES];
  for (unsigned i = take; i < n; i++) to[i] = 0;
  r->read += take;
}
