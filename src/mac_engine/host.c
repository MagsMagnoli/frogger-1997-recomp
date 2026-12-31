#define GL_SILENCE_DEPRECATION
#include "core.h"
#include <AL/al.h>
#include <AL/alc.h>
#include <OpenGL/gl3.h>
#include <SDL.h>
#include <errno.h>
#include <execinfo.h>
#include <fcntl.h>
#include <stdio.h>
#include <sys/stat.h>
#include <time.h>
#include <unistd.h>
#include <wasm-rt-exceptions.h>
#include <wasm-rt-impl.h>
static w2c_core core;
static int argc0;
static char **argv0;
static void *ptr(u32 offset) {
  if (offset >= core.w2c_memory.size)
    abort();
  return offset ? core.w2c_memory.data + offset : NULL;
}
#include "upscale.h"
static int enhanced, arcadeBoot;
static unsigned uploads, scaled;
void w2c_env_MacUploadPcTexture(struct w2c_env *ctx, u32 w, u32 h, u32 offset) {
  if (!offset || !w || !h || w > 16384 || h > 16384 ||
      offset + (uint64_t)w * h * 4 > core.w2c_memory.size)
    abort();
  const uint8_t *src = ptr(offset);
  uint8_t *out = enhanced ? upscale2x(src, w, h) : NULL;
  ++uploads;
  if (out) {
    ++scaled;
    w *= 2;
    h *= 2;
  }
  glTexImage2D(GL_TEXTURE_2D, 0, GL_RGBA8, w, h, 0, GL_RGBA, GL_UNSIGNED_BYTE,
               out ? out : src);
  free(out);
}

static void *handles[256];
static u32 handle(void *p) {
  if (!p)
    return 0;
  for (int i = 1; i < 256; i++)
    if (!handles[i] || handles[i] == p) {
      handles[i] = p;
      return i;
    }
  abort();
}
static void *ref(u32 h) {
  if (h >= 256)
    abort();
  return handles[h];
}
static u32 textref(const void *s) {
  if (!s)
    return 0;
  static u32 buf[16], index;
  u32 *slot = &buf[index++ % 16];
  if (!*slot)
    *slot = w2c_core_malloc(&core, 4096);
  snprintf(ptr(*slot), 4096, "%s", (const char *)s);
  return *slot;
}
extern void macFocus(void);
extern int macPendingCommand(void);
extern void macMenus(int state);
extern void macTestMenu(int command);
static unsigned frameNo, firstLive;
static int qa, drive;
static const char *steps;
static uint64_t completedMaps, accessibleMaps;
u32 w2c_env_MacStageFlags(struct w2c_env *ctx, u32 map) {
  if (map >= 64)
    return 0;
  uint64_t bit = UINT64_C(1) << map;
  return (completedMaps & bit) ? 7 : (accessibleMaps & bit) ? 6 : 0;
}
u32 w2c_env_FroggerSave_Write(struct w2c_env *, u32, u32);
static int inputEvent(u32 addr) {
  SDL_Event ev;
  int rc = SDL_PollEvent(addr ? &ev : NULL);
  if (rc && addr) {
    if (ev.type == SDL_KEYDOWN && !ev.key.repeat &&
        !(ev.key.keysym.mod & (KMOD_GUI | KMOD_ALT))) {
      SDL_Scancode key = ev.key.keysym.scancode;
      if (key == SDL_SCANCODE_F10)
        exit(0);
      if (key == SDL_SCANCODE_L && !w2c_core_FroggerWin32_GetQAPauseMode(&core))
        exit(42);
      if (*(u32 *)ptr(*w2c_core_Option_page_current(&core)) == 11) {
        if (key == SDL_SCANCODE_1)
          exit(43);
        if (key == SDL_SCANCODE_2)
          exit(44);
      }
    }
    memcpy(ptr(addr), &ev, sizeof(ev));
  }
  return rc;
}
static void present(u32 handleId) {
  static int prevX, prevZ, prevLives = -1;
  static u32 pos;
  static u32 lastWin = ~0u;
  frameNo++;
  const char *test = qa ? getenv("FROGGER_TEST_COMMAND") : NULL;
  if (!qa || test) {
    int command = macPendingCommand();
    int state = w2c_core_FroggerMacMenu(&core, command);
    macMenus(state);
    if (test && frameNo == 150)
      macTestMenu(atoi(test));
    if (test && frameNo == 151) {
      fprintf(stderr, "menu command=%d state=%d\n", command, state);
      if ((state & 128) && w2c_env_FroggerSave_Write(NULL, 0, 1))
        abort();
    }
  }
  if (frameNo == 1 && !qa) {
    if (enhanced)
      SDL_SetWindowTitle(ref(handleId), "Frogger Enhanced");
    macFocus();
    SDL_RaiseWindow(ref(handleId));
  }
  if (w2c_core_FroggerWin32_GetQAPlayableReached(&core)) {
    if (!firstLive) {
      firstLive = frameNo;
      if (qa)
        fprintf(stderr, "PC texture uploads %u, upscaled %u\n", uploads,
                scaled);
    }
    if (qa && (drive || steps)) {
      if (!pos)
        pos = w2c_core_malloc(&core, 8);
      w2c_core_FroggerWin32_GetQAFrogPos(&core, 0, pos, pos + 4);
      int x = *(int *)ptr(pos), z = *(int *)ptr(pos + 4),
          lives = w2c_core_FroggerWin32_GetQALives(&core);
      if (x != prevX || z != prevZ || lives != prevLives)
        fprintf(stderr, "live %u x=%d z=%d lives=%d\n", frameNo, x, z, lives);
      prevX = x;
      prevZ = z;
      prevLives = lives;
    }
    if (!qa && !arcadeBoot && !w2c_core_FroggerMacPractice(&core) &&
        w2c_core_FroggerWin32_GetQACheckpoints(&core) == 31) {
      u32 map = *(u32 *)ptr(*w2c_core_Game_map(&core));
      if (map != lastWin) {
        FILE *f = fopen("completed.txt", "a");
        if (f) {
          fprintf(f, "%u\n", map);
          fclose(f);
        }
        lastWin = map;
      }
    }
  }
  SDL_GL_SwapWindow(ref(handleId));
}
u32 w2c_env_FroggerSave_Write(struct w2c_env *c, u32 p, u32 n) {
  if (w2c_core_FroggerMacPractice(&core))
    return 0;
  if (!n || p + n > core.w2c_memory.size)
    return 0;
  const char *name = qa ? "test.sav" : "campaign.sav";
  char temp[96];
  snprintf(temp, sizeof(temp), "%s.%d.tmp", name, getpid());
  FILE *f = fopen(temp, "wb");
  if (!f)
    return 0;
  size_t count = fwrite(ptr(p), 1, n, f);
  if (fclose(f) || count != n || rename(temp, name)) {
    unlink(temp);
    return 0;
  }
  return 1;
}
u32 w2c_env_FroggerSave_Read(struct w2c_env *c, u32 p, u32 n, u32 count) {
  if (qa)
    return 0;
  FILE *f = fopen("campaign.sav", "rb");
  if (!f)
    return 0;
  size_t got = fread(ptr(p), 1, n, f);
  fclose(f);
  if (count)
    *(u32 *)ptr(count) = got;
  return got == n;
}

static u32 keyboard(u32 n) {
  int size;
  const Uint8 *state = SDL_GetKeyboardState(&size);
  static u32 buf;
  if (!buf)
    buf = w2c_core_malloc(&core, 1024);
  if (n)
    memcpy(ptr(n), &size, 4);
  memcpy(ptr(buf), state, size);
  Uint8 *keys = ptr(buf);
  if (qa && getenv("FROGGER_TEST_MENU")) {
    const char *sequence = getenv("FROGGER_TEST_MENU");
    if (frameNo < strlen(sequence)) {
      const char *dirs = "RLDU";
      const char *dir = strchr(dirs, sequence[frameNo]);
      if (dir)
        keys[SDL_SCANCODE_RIGHT + (dir - dirs)] = 1;
      if (sequence[frameNo] == 'E')
        keys[SDL_SCANCODE_RETURN] = 1;
      if (sequence[frameNo] == 'P')
        keys[SDL_SCANCODE_ESCAPE] = 1;
    }
  }
  if (qa && steps && firstLive && frameNo >= firstLive) {
    unsigned i = frameNo - firstLive;
    if (i < strlen(steps)) {
      const char *dirs = "RLDU";
      const char *dir = strchr(dirs, steps[i]);
      if (dir)
        keys[SDL_SCANCODE_RIGHT + (dir - dirs)] = 1;
    }
  }
  if (qa && drive && firstLive && frameNo >= firstLive + 28 &&
      frameNo < firstLive + 120 && (frameNo - firstLive - 28) % 16 < 4)
    keys[drive] = 1;
  return buf;
}
static int display(u32 which, u32 p, int window) {
  SDL_DisplayMode d = {0};
  int rc = window ? SDL_GetWindowDisplayMode(ref(which), &d)
                  : SDL_GetCurrentDisplayMode(which, &d);
  memcpy(ptr(p), &d, 16);
  memset(ptr(p + 16), 0, 4);
  return rc;
}
static void shader(u32 shader, u32 count, u32 offsets, u32 lengths) {
  const char *str[32];
  if (count > 32)
    abort();
  for (int i = 0; i < count; i++)
    str[i] = ptr(((u32 *)ptr(offsets))[i]);
  glShaderSource(shader, count, str, ptr(lengths));
}
static u32 mapbuffer(u32 target, u32 access) {
  static u32 buf;
  static int cap;
  int n = 0;
  glGetBufferParameteriv(target, GL_BUFFER_SIZE, &n);
  if (n > cap) {
    if (buf)
      w2c_core_free(&core, buf);
    buf = w2c_core_malloc(&core, n);
    cap = n;
  }
  void *p = glMapBuffer(target, access);
  if (!p)
    return 0;
  memcpy(ptr(buf), p, n);
  return buf;
}
#include "imports.inc"
#define W(fn) w2c_wasi__snapshot__preview1_##fn
#define CTX struct w2c_wasi__snapshot__preview1 *context
#define SET32(a, v) (*(u32 *)ptr(a) = (v))
#define SET64(a, v) (*(u64 *)ptr(a) = (v))
u32 W(args_sizes_get)(CTX, u32 n, u32 b) {
  SET32(n, argc0);
  u32 bytes = 0;
  for (int i = 0; i < argc0; i++)
    bytes += strlen(argv0[i]) + 1;
  SET32(b, bytes);
  return 0;
}
u32 W(args_get)(CTX, u32 p, u32 b) {
  for (int i = 0; i < argc0; i++) {
    SET32(p + 4 * i, b);
    strcpy(ptr(b), argv0[i]);
    b += strlen(argv0[i]) + 1;
  }
  return 0;
}
u32 W(environ_sizes_get)(CTX, u32 n, u32 b) {
  SET32(n, 0);
  SET32(b, 0);
  return 0;
}
u32 W(environ_get)(CTX, u32 p, u32 b) { return 0; }
u32 W(clock_time_get)(CTX, u32 type, u64 precision, u32 p) {
  SET64(p, clock_gettime_nsec_np(type ? CLOCK_MONOTONIC : CLOCK_REALTIME));
  return 0;
}
u32 W(fd_prestat_get)(CTX, u32 fd, u32 p) {
  if (fd != 3)
    return 8;
  SET32(p, 0);
  SET32(p + 4, 1);
  return 0;
}
u32 W(fd_prestat_dir_name)(CTX, u32 fd, u32 p, u32 n) {
  *(char *)ptr(p) = '.';
  return 0;
}
u32 W(fd_fdstat_get)(CTX, u32 fd, u32 p) {
  memset(ptr(p), 0, 24);
  SET32(p, fd == 3 ? 3 : fd < 3 ? 2 : 4);
  SET64(p + 8, ~0ULL);
  SET64(p + 16, ~0ULL);
  return 0;
}
u32 W(fd_fdstat_set_flags)(CTX, u32 fd, u32 flags) { return 0; }
static int statout(struct stat *s, u32 p) {
  memset(ptr(p), 0, 64);
  SET32(p + 16, S_ISDIR(s->st_mode) ? 3 : 4);
  SET64(p + 32, s->st_size);
  return 0;
}
u32 W(fd_filestat_get)(CTX, u32 fd, u32 p) {
  struct stat s;
  if (fstat(fd, &s))
    return 8;
  return statout(&s, p);
}
u32 W(fd_close)(CTX, u32 fd) {
  if (fd > 3)
    close(fd);
  return 0;
}
u32 W(fd_seek)(CTX, u32 fd, u64 off, u32 how, u32 p) {
  off_t v = lseek(fd, (int64_t)off, how);
  if (v < 0)
    return 29;
  SET64(p, v);
  return 0;
}
static u32 io(int writeMode, int fd, u32 p, u32 n, u32 result) {
  u32 total = 0;
  for (int i = 0; i < n; i++, p += 8) {
    u32 *v = ptr(p);
    ssize_t count =
        writeMode ? write(fd, ptr(v[0]), v[1]) : read(fd, ptr(v[0]), v[1]);
    if (count < 0)
      return 29;
    total += count;
    if (count < v[1])
      break;
  }
  SET32(result, total);
  return 0;
}
u32 W(fd_write)(CTX, u32 fd, u32 v, u32 n, u32 p) { return io(1, fd, v, n, p); }
u32 W(fd_read)(CTX, u32 fd, u32 v, u32 n, u32 p) { return io(0, fd, v, n, p); }
u32 W(fd_readdir)(CTX, u32 fd, u32 v, u32 n, u64 cookie, u32 p) {
  SET32(p, 0);
  return 0;
}
static char *path(u32 p, u32 n) {
  static char filename[1024];
  if (n >= sizeof(filename))
    return NULL;
  memcpy(filename, ptr(p), n);
  filename[n] = 0;
  if (filename[0] == '/' || strstr(filename, ".."))
    return NULL;
  return filename;
}
u32 W(path_filestat_get)(CTX, u32 fd, u32 flags, u32 p, u32 n, u32 result) {
  char *s = path(p, n);
  struct stat st;
  if (!s || stat(s, &st))
    return 44;
  return statout(&st, result);
}
u32 W(path_open)(CTX, u32 fd, u32 lookup, u32 p, u32 n, u32 oflags, u64 rights,
                 u64 inherit, u32 flags, u32 result) {
  char *s = path(p, n);
  if (!s)
    return 44;
  int mode = (rights & 64 ? O_RDWR : O_RDONLY) | (oflags & 1 ? O_CREAT : 0) |
             (oflags & 8 ? O_TRUNC : 0) | (flags & 1 ? O_APPEND : 0);
  int f = open(s, mode | (mode ? O_NOFOLLOW : 0), 0600);
  if (f < 0)
    return 44;
  if (f <= 3) {
    int other = fcntl(f, F_DUPFD, 4);
    close(f);
    f = other;
  }
  SET32(result, f);
  return 0;
}
u32 W(poll_oneoff)(CTX, u32 in, u32 out, u32 n, u32 p) {
  if (!n)
    return 28;
  usleep((*(u64 *)ptr(in + 24)) / 1000);
  memset(ptr(out), 0, 32);
  memcpy(ptr(out), ptr(in), 8);
  SET32(p, 1);
  return 0;
}
void W(proc_exit)(CTX, u32 code) { exit(code); }
int main(int argc, char **argv) {
  for (int i = 1; i < argc; i++)
    if (!strcmp(argv[i], "--boot-arcade") ||
        !strcmp(argv[i], "--boot-arcade-stage"))
      arcadeBoot = 1;
  if (getenv("FROGGER_COMPLETED"))
    completedMaps = strtoull(getenv("FROGGER_COMPLETED"), NULL, 10);
  if (getenv("FROGGER_ACCESSIBLE"))
    accessibleMaps = strtoull(getenv("FROGGER_ACCESSIBLE"), NULL, 10);
  enhanced = getenv("FROGGER_ENHANCED") != NULL;
  qa = getenv("FROGGER_TEST_HIDDEN") != NULL;
  if (qa)
    steps = getenv("FROGGER_TEST_STEPS");
  if (qa && getenv("FROGGER_TEST_KEY"))
    drive = atoi(getenv("FROGGER_TEST_KEY"));
  if (drive < 0 || drive >= SDL_NUM_SCANCODES)
    drive = 0;
  argc0 = argc;
  argv0 = argv;
  wasm_rt_init();
  int trap = wasm_rt_impl_try();
  if (trap) {
    fprintf(stderr, "Engine trap %s\n", wasm_rt_strerror(trap));
    return 1;
  }
  wasm2c_core_instantiate(&core, NULL, NULL);
  w2c_core_0x5Fstart(&core);
  return 0;
}
