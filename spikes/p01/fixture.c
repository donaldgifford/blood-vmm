// P01 verification fixture. Never linked into a package: it exists only so the
// spike can prove what value or pointer C receives from a Blood call.
//
// fx_ioctl has the same variadic prototype as libc ioctl. Each request number
// selects one argument shape and one result.

#include <errno.h>
#include <stdarg.h>
#include <stdint.h>

struct fx_rec {
  uint32_t a;
  uint64_t b;
  uint8_t c[8];
  uint32_t d;
};

struct fx_guarded {
  uint64_t pre;
  struct fx_rec rec;
  uint64_t post;
};

enum {
  FX_ZERO = 1,      // no argument, returns 0
  FX_POSITIVE = 2,  // no argument, returns 7
  FX_FAIL = 3,      // no argument, returns -1 with errno 42
  FX_WORD = 4,      // machine word, recorded for fx_last_word
  FX_CONST = 5,     // const struct, returns 0 when every field matches
  FX_OUT = 6,       // output-only struct inside guards
  FX_INOUT = 7,     // read/write struct inside guards
};

static uint64_t last_word;
static uint64_t last_req;
static int last_fd;

int fx_ioctl(int fd, unsigned long req, ...) {
  va_list ap;
  va_start(ap, req);
  unsigned long arg = va_arg(ap, unsigned long);
  va_end(ap);
  last_fd = fd;
  last_req = req;
  switch (req) {
    case FX_ZERO:
      return 0;
    case FX_POSITIVE:
      return 7;
    case FX_FAIL:
      errno = 42;
      return -1;
    case FX_WORD:
      last_word = arg;
      return 0;
    case FX_CONST: {
      const struct fx_rec *r = (const struct fx_rec *)arg;
      if (r->a == 0x11223344u && r->b == 0x0102030405060708ull &&
          r->c[0] == 0xAA && r->c[7] == 0xBB && r->d == 0x55667788u) {
        return 0;
      }
      errno = EINVAL;
      return -1;
    }
    case FX_OUT: {
      struct fx_guarded *g = (struct fx_guarded *)arg;
      g->rec.a = 0xA1A2A3A4u;
      g->rec.b = 0xB1B2B3B4B5B6B7B8ull;
      for (int i = 0; i < 8; i++) g->rec.c[i] = (uint8_t)(0xC0 + i);
      g->rec.d = 0xD1D2D3D4u;
      return 0;
    }
    case FX_INOUT: {
      struct fx_guarded *g = (struct fx_guarded *)arg;
      g->rec.a += 1;
      g->rec.b += 1;
      for (int i = 0; i < 8; i++) g->rec.c[i] += 1;
      g->rec.d += 1;
      return 0;
    }
    default:
      errno = ENOTTY;
      return -1;
  }
}

uint64_t fx_last_word(void) { return last_word; }
uint64_t fx_last_req(void) { return last_req; }
int fx_last_fd(void) { return last_fd; }
uint64_t fx_sizeof_rec(void) { return sizeof(struct fx_rec); }
uint64_t fx_sizeof_guarded(void) { return sizeof(struct fx_guarded); }
