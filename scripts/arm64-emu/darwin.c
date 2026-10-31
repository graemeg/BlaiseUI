/*
  Blaise Canvas UI
  Copyright (c) 2026 Graeme Geldenhuys
  SPDX-License-Identifier: Apache-2.0 WITH Swift-exception

  The Darwin pieces of the Blaise RTL, for Linux (see shim.s).
*/
#include <stdlib.h>
#include <string.h>
#include <unistd.h>
#include <sys/syscall.h>

/* Darwin's getdirentries64 fills the buffer the way the RTL's directory
   reader expects for its layout; with the Linux layout that is getdents64. */
long __getdirentries64(int fd, void *buf, size_t nbytes, long *basep)
{
  (void)basep;
  return syscall(SYS_getdents64, fd, buf, nbytes);
}

/* Thread variables.  A descriptor is {thunk, size, template}; each thread
   gets its own copy of the template, made on first use. */

struct desc { void *thunk; unsigned long size; void *init; };
struct slot { struct desc *d; void *block; };

#define SLOTS 512
static __thread struct slot slots[SLOTS];
static __thread int used;

void *emu_tlv_get(struct desc *d)
{
  int i;
  void *b;
  for (i = 0; i < used; i++)
    if (slots[i].d == d)
      return slots[i].block;
  if (used == SLOTS)
    abort();
  b = malloc(d->size);
  memcpy(b, d->init, d->size);
  slots[used].d = d;
  slots[used].block = b;
  used++;
  return b;
}

/* The RTL's Linux layout is x86-64's; aarch64 Linux arranges struct stat
   differently, so stat, lstat and fstat return the x86-64 arrangement. */
#include <sys/stat.h>

struct x86_stat {
  unsigned long dev, ino, nlink;
  unsigned int mode, uid, gid, pad0;
  unsigned long rdev;
  long size, blksize, blocks;
  long atime, atime_ns, mtime, mtime_ns, ctime, ctime_ns;
  long reserved[3];
};

static void to_x86(const struct stat *s, struct x86_stat *x)
{
  memset(x, 0, sizeof *x);
  x->dev = s->st_dev; x->ino = s->st_ino; x->nlink = s->st_nlink;
  x->mode = s->st_mode; x->uid = s->st_uid; x->gid = s->st_gid;
  x->rdev = s->st_rdev; x->size = s->st_size; x->blksize = s->st_blksize;
  x->blocks = s->st_blocks;
  x->atime = s->st_atim.tv_sec; x->atime_ns = s->st_atim.tv_nsec;
  x->mtime = s->st_mtim.tv_sec; x->mtime_ns = s->st_mtim.tv_nsec;
  x->ctime = s->st_ctim.tv_sec; x->ctime_ns = s->st_ctim.tv_nsec;
}

int emu_stat(const char *p, struct x86_stat *x)
{
  struct stat s;
  int r = stat(p, &s);
  if (r == 0) to_x86(&s, x);
  return r;
}

int emu_lstat(const char *p, struct x86_stat *x)
{
  struct stat s;
  int r = lstat(p, &s);
  if (r == 0) to_x86(&s, x);
  return r;
}

int emu_fstat(int fd, struct x86_stat *x)
{
  struct stat s;
  int r = fstat(fd, &s);
  if (r == 0) to_x86(&s, x);
  return r;
}
