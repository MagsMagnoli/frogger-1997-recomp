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
static void frog(double x, double y, double scale, int turn, int skin) {
  [NSGraphicsContext saveGraphicsState];
  NSAffineTransform *t = [NSAffineTransform transform];
  [t translateXBy:x yBy:y];
  [t rotateByDegrees:turn * 90];
  [t scaleBy:scale];
  [t concat];
  box(-16, -10, 32, 28, 0x102638, 12);
  for (int side : {-1, 1}) {
    box(side * 16 - 6, 3, 12, 14, 0x337a45, 5);
    box(side * 17 - 6, -9, 12, 7, skin, 3);
    box(side * 16 - 6, 13, 12, 5, skin, 2);
  }
  box(-13, -12, 26, 26, skin, 9);
  box(-7, 0, 14, 12, 0xe0f892, 6);
  for (int i : {-9, 9}) {
    box(i - 8, -19, 16, 17, skin, 8);
    box(i - 6, -17, 12, 12, 0xffffe1, 6);
    box(i - 3, -16, 7, 8, 0x14253a, 4);
    box(i - 2, -15, 3, 3, 0xffffff, 1);
  }
  [NSGraphicsContext restoreGraphicsState];
}
static double X(double x) { return 450 + (x - 10) * 56; }
static double Y(double z) { return 798 - 52 * z; }
static void vehicle(const Mover &m, double x, double y) {
  double w = m.width * 56;
  if (m.row <= 6) {
    int paint[] = {0, 0, 0xffba38, 0xdd4853, 0x5ab6ed, 0xfaf0cc, 0xc688eb};
    double l = x - w / 2;
    box(l, y - 17, w, 38, 0x101626, 9);
    for (double i : {l + 9, l + w - 22})
      box(i, y - 21, 13, 42, 0x111423, 4);
    box(l, y - 17, w, 34, paint[m.row], 7);
    box(l + 5, y - 14, w - 10, 3, 0xffe6b3, 1);
    box(x - 19, y - 15, 38, 30, 0x193645, 6);
    box(x - 14, y - 13, 28, 5, 0x75bdd5, 2);
    box(x - 11, y - 14, 22, 28, paint[m.row], 4);
    if (m.row == 6)
      box(x - 5, y - 17, 60, 34, 0xe1dbcf, 3);
    for (int dy : {-13, 7})
      box(m.speed > 0 ? l + w - 5 : l, y + dy, 5, 6, 0xfff6a7, 2);
  } else if (m.speed < 0) {
    int n = m.row == 8 ? 3 : 2;
    for (int j = 0; j < n; j++) {
      double a = x + w * ((j + .5) / n - .5);
      for (int k : {-1, 1})
        box(a - 7, y + 14 * k - 5, 17, 10, 0x52b7a1, 5);
      box(a - 26, y - 6, 12, 12, 0x9cdd89, 6);
      box(a - 22, y - 4, 3, 3, 0x0e2b38, 1);
      box(a - 18, y - 17, 38, 35, 0x143749, 16);
      box(a - 17, y - 17, 36, 32, 0xf29056, 16);
      box(a - 13, y - 13, 28, 24, 0xbb4143, 12);
      box(a - 8, y - 9, 18, 14, 0xe56348, 7);
    }
  } else {
    double l = x - w / 2;
    box(l, y - 17, w, 39, 0x143046, 10);
    box(l, y - 19, w, 36, 0x81442b, 9);
    box(l + 3, y - 17, w - 8, 24, 0xbb6938, 8);
    box(l + 6, y - 15, w - 14, 6, 0xf1ac56, 3);
    for (int j = 12; j < w - 30; j += 37)
      box(l + j, y + (j % 3) * 4 - 4, 25, 3, 0x8a4628, 1);
    box(l + w - 13, y - 17, 12, 32, 0xffc275, 6);
    box(l + w - 10, y - 12, 6, 22, 0xb86436, 3);
  }
}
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
// Short synthesized effects keep the app independent of the CD soundtrack.
static NSSound *tone(double start, double end, double duration) {
  int n = int(22050 * duration);
  NSMutableData *data = [NSMutableData dataWithLength:44 + 2 * n];
  auto p = (uint8_t *)data.mutableBytes;
  auto put = [&](int offset, uint32_t value) { memcpy(p + offset, &value, 4); };
  memcpy(p, "RIFF", 4);
  put(4, 36 + 2 * n);
  memcpy(p + 8, "WAVEfmt ", 8);
  put(16, 16);
  put(20, 0x10001);
  put(24, 22050);
  put(28, 44100);
  put(32, 0x100002);
  memcpy(p + 36, "data", 4);
  put(40, 2 * n);
  double phase = 0;
  for (int i = 0; i < n; i++) {
    double f = double(i) / n;
    phase += 2 * M_PI * (start + (end - start) * f) / 22050;
    int16_t v = int16_t(5200 * sin(phase) * sin(M_PI * f));
    memcpy(p + 44 + 2 * i, &v, 2);
  }
  return [[NSSound alloc] initWithData:data];
}

@interface Board : NSView {
  std::unique_ptr<Retro> level;
  std::unique_ptr<Play> game;
  NSImage *road, *grass, *water;
  double last;
  BOOL started, muted;
  NSSound *jump, *fail, *rescue;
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
  jump = tone(360, 790, .095);
  fail = tone(350, 60, .36);
  rescue = tone(540, 1420, .26);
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
  int lives = game->lives, saved = game->saved;
  if (started)
    while (dt > 0) {
      double s = std::min(dt, .01);
      game->step(s);
      dt -= s;
    }
  if (!muted && game->lives != lives)
    [fail play];
  if (!muted && game->saved != saved)
    [rescue play];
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
  if (!muted && g.hop > before)
    [jump play];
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
    frog(438 + 25 * i, 55, .48, 0, 0xacf564);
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
    frog(x, 122, .85, 2, g.saved & (1 << i) ? 0x98ed59 : 0xffcc50);
  }
  for (auto &m : level->traffic)
    vehicle(m, X(m.x(g.time)), Y(m.row));
  double f = g.hop / .14, h = sin(f * M_PI), x = X(g.x + (g.from - g.x) * f),
         y = Y(g.row + (g.prev - g.row) * f);
  box(x - 18, y + 10, 36, 13, 0x142031, 6);
  frog(x, y - h * 14, 1 + .2 * h, g.facing, 0xb9ff52);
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
