#include "models.hpp"
#include "retro.hpp"
#import <Cocoa/Cocoa.h>
#include <memory>

static NSColor *color(int c) {
  return [NSColor colorWithSRGBRed:(c >> 16) / 255.
                             green:((c >> 8) & 255) / 255.
                              blue:(c & 255) / 255.
                             alpha:1];
}
static void box(double x, double y, double w, double h, int c, double r = 0) {
  [color(c) setFill];
  [[NSBezierPath bezierPathWithRoundedRect:NSMakeRect(x, y, w, h)
                                   xRadius:r
                                   yRadius:r] fill];
}
static void label(NSString *s, double x, double y, int size, int c) {
  [s drawAtPoint:NSMakePoint(x, y)
      withAttributes:@{
        NSForegroundColorAttributeName : color(c),
        NSFontAttributeName :
            [NSFont monospacedSystemFontOfSize:size weight:NSFontWeightBold]
      }];
}
static void sprite(NSImage *img, double x, double y, double w, double h,
                   int turn = 0) {
  [NSGraphicsContext saveGraphicsState];
  NSAffineTransform *t = [NSAffineTransform transform];
  [t translateXBy:x yBy:y];
  [t rotateByDegrees:turn * 90];
  [t concat];
  [img drawInRect:NSMakeRect(-w / 2, -h / 2, w, h)
            fromRect:NSZeroRect
           operation:NSCompositingOperationSourceOver
            fraction:1
      respectFlipped:YES
               hints:nil];
  [NSGraphicsContext restoreGraphicsState];
}
static double X(double x) { return 450 + (x - 10) * 56; }
static double Y(double z) { return 798 - 52 * z; }
static NSImage *tile(const Bytes &v, int id) {
  for (unsigned i = 0; i < v.num(4); i++) {
    size_t p = v.num(8) + 24 * i;
    if (v.word(p + 12) != id)
      continue;
    int w = v.word(p + 4), h = v.word(p + 6);
    size_t off = v.num(p + 8);
    if (w < 3 || h < 3 || w > 512 || h > 512 || off + w * h * 4 > v.size())
      break;
    NSBitmapImageRep *rep =
        [[NSBitmapImageRep alloc] initWithBitmapDataPlanes:nil
                                                pixelsWide:w - 2
                                                pixelsHigh:h - 2
                                             bitsPerSample:8
                                           samplesPerPixel:4
                                                  hasAlpha:YES
                                                  isPlanar:NO
                                            colorSpaceName:NSDeviceRGBColorSpace
                                               bytesPerRow:0
                                              bitsPerPixel:32];
    for (int y = 1; y < h - 1; y++)
      for (int x = 1; x < w - 1; x++) {
        auto d = rep.bitmapData + (y - 1) * rep.bytesPerRow + 4 * (x - 1);
        auto a = off + 4 * (y * w + x);
        d[0] = v[a + 3];
        d[1] = v[a + 2];
        d[2] = v[a + 1];
        d[3] = 255;
      }
    NSImage *img = [[NSImage alloc] initWithSize:NSMakeSize(w - 2, h - 2)];
    [img addRepresentation:rep];
    return img;
  }
  throw std::runtime_error("Missing level texture");
}
// Wrap a PCM entry from the PC sound bank in an in-memory WAV header.
static NSSound *sample(const Bytes &vh, const Bytes &vb, int id) {
  size_t e = 4 + id * 28, offset = vh.num(e + 4), n = vh.num(e + 8);
  unsigned rate = vh.num(e + 20);
  if (!vh.num(e) || !n || offset + n > vb.size() || vh.num(e + 16) != 1 ||
      vh.num(e + 24) != 16 || !rate)
    throw std::runtime_error("Invalid PC sample");
  NSMutableData *data = [NSMutableData dataWithLength:44 + n];
  auto p = (uint8_t *)data.mutableBytes;
  auto put = [&](int offset, uint32_t value) { memcpy(p + offset, &value, 4); };
  memcpy(p, "RIFF", 4);
  put(4, 36 + n);
  memcpy(p + 8, "WAVEfmt ", 8);
  put(16, 16);
  put(20, 0x10001);
  put(24, rate);
  put(28, rate * 2);
  put(32, 0x100002);
  memcpy(p + 36, "data", 4);
  put(40, n);
  memcpy(p + 44, vb.data() + offset, n);
  NSSound *sound = [[NSSound alloc] initWithData:data];
  if (!sound)
    throw std::runtime_error("Audio decode failed");
  return sound;
}
@interface Board : NSView {
  std::unique_ptr<Retro> level;
  std::unique_ptr<Play> game;
  NSImage *road, *grass, *water;
  double last;
  BOOL started, muted;
  NSSound *jump, *fail, *rescue, *complete, *timeout, *drown;
  NSImage *lanes[13], *player[4], *goals[5], *turtle[2][4];
}
- (void)loadFolder:(NSString *)path;
- (void)tick:(NSTimer *)timer;
@end
@implementation Board
- (BOOL)isFlipped {
  return YES;
}
- (BOOL)acceptsFirstResponder {
  return YES;
}
- (void)loadFolder:(NSString *)path {
  Archive a(path.fileSystemRepresentation);
  level = std::make_unique<Retro>(a.load("ORG1.MAP"));
  game = std::make_unique<Play>(*level);
  auto v = a.load("ORG_VRAM.VLO");
  auto vh = a.load("GENERIC.VH"), vb = a.load("GENERIC.VB");
  jump = sample(vh, vb, 6);
  fail = sample(vh, vb, 13);
  rescue = sample(vh, vb, 9);
  complete = sample(vh, vb, 8);
  timeout = sample(vh, vb, 10);
  drown = sample(vh, vb, 1);
  Models models;
  auto gen = a.load("GEN_HI_VRAM.VLO"), multi = a.load("GENM_HI_VRAM.VLO");
  models.addVlo(gen);
  models.addVlo(multi);
  models.addVlo(v);
  models.addWad(a.load("THEME_ORG1.WAD"));
  models.addWad(a.load("THEME_GEN_HI.WAD"));
  models.addWad(a.load("THEME_GENM_HI.WAD"));
  int ids[] = {0, 0, 387, 380, 382, 381, 386, 0, 391, 383, 385, 390, 384};
  for (auto &m : level->traffic)
    if (!lanes[m.row])
      lanes[m.row] = models.render(ids[m.row], 0, m.speed > 0 ? 1 : -1);
  for (int i = 0; i < 4; i++) {
    player[i] = models.render(223, i * 4, 0);
    for (int j = 0; j < 2; j++)
      turtle[j][i] = models.render(391 - j, 2 * i, -1);
  }
  for (int i = 0; i < 5; i++)
    goals[i] = models.render(206 + i, 0, 0);
  road = tile(v, 197);
  grass = tile(v, 99);
  water = tile(v, 266);
}
- (void)tick:(NSTimer *)timer {
  double now = NSProcessInfo.processInfo.systemUptime;
  double dt = std::min(.05, now - last);
  last = now;
  if (!self.window.isKeyWindow && started && !game->over())
    game->paused = true;
  int lives = game->lives, saved = game->saved, row = game->row;
  double remaining = game->seconds;
  if (started)
    while (dt > 0) {
      double s = std::min(dt, .01);
      game->step(s);
      dt -= s;
    }
  if (!muted && game->lives != lives)
    [(remaining <= dt ? timeout : row >= 8 && row <= 12 ? drown : fail) play];
  if (!muted && game->saved != saved)
    [(game->saved == 31 ? complete : rescue) play];
  self.needsDisplay = YES;
}
- (void)keyDown:(NSEvent *)e {
  auto &g = *game;
  if (e.isARepeat)
    return;
  double before = g.hop;
  switch (e.keyCode) {
  case 46:
    muted = !muted;
    if (muted)
      for (NSSound *sound in @[ jump, fail, rescue, complete, timeout, drown ])
        [sound stop];
    return;
  case 15:
    game = std::make_unique<Play>(*level);
    started = NO;
    return;
  case 49:
  case 53:
    if (started)
      g.paused = !g.paused;
    else
      started = YES;
    return;
  case 123:
  case 0:
    g.move(-1, 0);
    break;
  case 124:
  case 2:
    g.move(1, 0);
    break;
  case 125:
  case 1:
    g.move(0, -1);
    break;
  case 126:
  case 13:
    g.move(0, 1);
    break;
  default:
    return;
  }
  if (!muted && g.hop > before) {
    [jump stop];
    [jump play];
  }
  started = YES;
}
- (void)drawRect:(NSRect)dirty {
  const auto &g = *game;
  box(0, 0, self.bounds.size.width, self.bounds.size.height, 0x0b1423);
  double scale =
      std::min(self.bounds.size.width / 900., self.bounds.size.height / 856.);
  NSAffineTransform *t = [NSAffineTransform transform];
  [t translateXBy:(self.bounds.size.width - 900 * scale) / 2
              yBy:(self.bounds.size.height - 856 * scale) / 2];
  [t scaleBy:scale];
  [t concat];
  label(@"FROGGER", 30, 14, 34, 0xacf564);
  label(@"RETRO  /  01", 32, 56, 14, 0x86b4bf);
  label(@"RESCUED", 278, 22, 12, 0x86b4bf);
  label([NSString stringWithFormat:@"%d / 5", __builtin_popcount(g.saved)], 278,
        39, 22, 0xffffff);
  label(@"LIVES", 427, 22, 12, 0x86b4bf);
  for (int i = 0; i < g.lives; i++)
    sprite(player[0], 438 + 25 * i, 55, 22, 22);
  label([NSString stringWithFormat:@"TIME   %02d", (int)ceil(g.seconds)], 640,
        27, 15, 0xffffff);
  box(640, 54, 230, 8, 0x243548, 4);
  box(640, 54, 230 * g.seconds / level->limit, 8,
      g.seconds < 6 ? 0xff745f : 0xffcf64, 4);
  [NSGraphicsContext saveGraphicsState];
  NSRectClip(NSMakeRect(30, 96, 840, 728));
  for (int z = 0; z <= 13; z++)
    for (int x = 3; x <= 17; x++) {
      NSImage *img = z >= 8 && z <= 12  ? water
                     : z >= 2 && z <= 6 ? road
                                        : grass;
      [img drawInRect:NSMakeRect(X(x) - 28, Y(z) - 26, 56, 52)
                fromRect:NSZeroRect
               operation:NSCompositingOperationCopy
                fraction:1
          respectFlipped:YES
                   hints:nil];
    }
  for (int j = 0; j < 90; j++) {
    double x = 30 + fmod(j * 133.71 + g.time * (j % 3 + 6), 840);
    double y = Y(12) - 23 + fmod(j * 71.2, 250);
    box(x, y, 7 + 4 * sin(g.time * 3 + j), 2, 0x327bde, 1);
  }
  for (int z = 2; z <= 5; z++)
    for (int i = 32; i < 870; i += 56)
      box(i, Y(z) - 27, 24, 3, 0xc4bfa5);
  for (int i = 0; i < 5; i++) {
    double x = X(level->homes[i]);
    box(x - 27, 97, 54, 51, 0x122f38, 13);
    if (g.saved & (1 << i))
      label(@"✓", x - 12, 103, 28, 0xb9ff52);
    else
      sprite(goals[i], x, 122, 44, 42, 2);
  }
  for (auto &m : level->traffic) {
    NSImage *image = lanes[m.row];
    if (m.row == 8 || m.row == 11)
      image = turtle[m.row == 11][int(g.time * 7) % 4];
    double x = X(m.x(g.time)), y = Y(m.row);
    if (m.row <= 6)
      box(x - m.width * 25, y + 10, m.width * 50, 12, 0x212021, 6);
    sprite(image, x, y, m.width * 56, m.row == 6 ? 54 : 45);
  }
  double f = g.hop / .14, h = sin(f * M_PI), x = X(g.x + (g.from - g.x) * f),
         y = Y(g.row + (g.prev - g.row) * f);
  box(x - 18, y + 10, 36, 13, 0x142031, 6);
  sprite(player[int(h * 3)], x, y - h * 14, 48 + h * 7, 48 + h * 7, g.facing);
  [NSGraphicsContext restoreGraphicsState];
  if (!started || g.paused || g.over()) {
    NSString *msg = g.over()
                        ? (g.saved == 31 ? @"ALL FIVE HOME   ·   R TO REPLAY"
                                         : @"GAME OVER   ·   R TO RETRY")
                    : g.paused ? @"PAUSED   ·   SPACE TO RESUME"
                               : @"RESCUE FIVE FROGS   ·   ↑ TO START";
    box(218, 401, 464, 64, 0x0b1423, 12);
    label(msg, 250, 421, 19, 0xffe285);
  }
  label(muted ? @"ARROWS / WASD   Hop       SPACE   Pause       R   Restart    "
                @"   M   Unmute       ⌘Q   Quit"
              : @"ARROWS / WASD   Hop       SPACE   Pause       R   Restart    "
                @"   M   Mute         ⌘Q   Quit",
        32, 832, 14, 0xb9ccd6);
}
@end
@interface Host : NSObject <NSApplicationDelegate>
@end
@implementation Host
- (BOOL)applicationShouldTerminateAfterLastWindowClosed:
    (NSApplication *)sender {
  return YES;
}
@end

int main(int argc, const char **argv) {
  @autoreleasepool {
    [NSApplication sharedApplication];
    [NSApp setActivationPolicy:NSApplicationActivationPolicyRegular];
    Host *host = [Host new];
    NSApp.delegate = host;
    NSMenu *menu = [NSMenu new], *app = [NSMenu new];
    [menu addItem:[NSMenuItem new]];
    [menu itemAtIndex:0].submenu = app;
    [app addItemWithTitle:@"Quit Frogger"
                   action:@selector(terminate:)
            keyEquivalent:@"q"];
    NSApp.mainMenu = menu;
    [NSApp finishLaunching];
    BOOL test = argc == 4 && !strcmp(argv[1], "--test");
    NSString *folder = test ? @(argv[2])
                            : [[NSUserDefaults standardUserDefaults]
                                  stringForKey:@"GameFiles"];
    Board *view = [[Board alloc] initWithFrame:NSMakeRect(0, 0, 900, 856)];
    while (true) {
      try {
        if (!folder)
          throw std::runtime_error("Choose the game directory");
        [view loadFolder:folder];
        break;
      } catch (const std::exception &e) {
        fprintf(stderr, "%s\n", e.what());
        if (test)
          return 1;
        NSOpenPanel *panel = [NSOpenPanel openPanel];
        panel.canChooseDirectories = YES;
        panel.canChooseFiles = NO;
        panel.message = @"Choose the Game Files folder containing a compatible "
                        @"frogger.exe and frogpsx.mwd.";
        if ([panel runModal] != NSModalResponseOK)
          return 1;
        folder = panel.URL.path;
      }
    }
    if (test) {
      auto rep = [view bitmapImageRepForCachingDisplayInRect:view.bounds];
      [view cacheDisplayInRect:view.bounds toBitmapImageRep:rep];
      return [[rep representationUsingType:NSBitmapImageFileTypePNG
                                properties:@{}] writeToFile:@(argv[3])
                                                 atomically:YES]
                 ? 0
                 : 2;
    }
    [[NSUserDefaults standardUserDefaults] setObject:folder
                                              forKey:@"GameFiles"];
    NSRect screen = NSScreen.mainScreen.visibleFrame;
    double k = std::min({1., (screen.size.height - 60) / 856.,
                         (screen.size.width - 24) / 900.});
    NSWindow *window =
        [[NSWindow alloc] initWithContentRect:NSMakeRect(0, 0, 900 * k, 856 * k)
                                    styleMask:NSWindowStyleMaskTitled |
                                              NSWindowStyleMaskClosable |
                                              NSWindowStyleMaskMiniaturizable |
                                              NSWindowStyleMaskResizable
                                      backing:NSBackingStoreBuffered
                                        defer:NO];
    window.releasedWhenClosed = NO;
    window.title = @"Frogger  •  Retro 01";
    window.contentView = view;
    [window center];
    [window makeFirstResponder:view];
    [window makeKeyAndOrderFront:nil];
    [NSApp activateIgnoringOtherApps:YES];
    [NSTimer scheduledTimerWithTimeInterval:1. / 60
                                     target:view
                                   selector:@selector(tick:)
                                   userInfo:nil
                                    repeats:YES];
    [NSApp run];
    NSApp.delegate = nil;
    (void)host;
  }
}
