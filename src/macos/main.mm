#include "campaign.hpp"
#include "media.hpp"
#include "models.hpp"
#include "retro.hpp"
#import <Cocoa/Cocoa.h>
#include <memory>

static BOOL enhancedEdition() {
  return [[NSBundle.mainBundle objectForInfoDictionaryKey:@"FroggerEdition"] isEqualToString:@"Enhanced"];
}

static NSString *editionName() {
  return [NSBundle.mainBundle objectForInfoDictionaryKey:@"FroggerEdition"] ?: ([NSBundle.mainBundle URLForAuxiliaryExecutable:@"Frogger3D"] ? @"Classic 3D" : @"Simple");
}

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
  std::unique_ptr<Archive> archive;
  std::unique_ptr<Field> field;
  std::unique_ptr<Quest> quest;
  NSDictionary *tiles;
  NSImage *minimap;
  std::vector<int> routes[5];
  int current, cursor;
  unsigned long long cleared;
  BOOL picker, hints, testing, checkEngine, enterSelector;
  DiscPlayer *disc;
  NSTask *engine;
  std::unique_ptr<Retro> level;
  std::unique_ptr<Play> game;
  NSImage *road, *grass, *water;
  double last;
  BOOL started, muted;
  NSSound *jump, *fail, *rescue, *complete, *timeout, *drown;
  NSImage *lanes[13], *player[4], *goals[5], *turtle[2][4];
}
- (void)loadFolder:(NSString *)path;
- (NSURL *)engineURL;
- (void)prepareLauncher;
- (void)startIntro;
- (void)testEngine:(int)players;
- (void)tick:(NSTimer *)timer;
@end
@implementation Board
- (BOOL)isFlipped {
  return YES;
}
- (BOOL)acceptsFirstResponder {
  return YES;
}
- (void)startIntro {
  [self.window makeFirstResponder:self];
  enterSelector = self.engineURL != nil;
  [disc show:@"INTRO" on:self];
}
- (void)prepareLauncher {
  disc = [DiscPlayer new];
  auto defaults = NSUserDefaults.standardUserDefaults;
  disc.musicOff = [defaults boolForKey:@"MusicOff"];
  cleared = [defaults integerForKey:@"RescuedStages"];
  NSInteger stage = [defaults integerForKey:@"CurrentStage"];
  current = cursor = stage >= 0 && stage < 33 ? (int)stage : 0;
  picker = YES;
}
- (void)loadFolder:(NSString *)path {
  disc = [DiscPlayer new];
  disc.musicOff = [NSUserDefaults.standardUserDefaults boolForKey:@"MusicOff"];
  archive = std::make_unique<Archive>(path.fileSystemRepresentation);
  auto &a = *archive;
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
  lanes[7] = models.render(387, 0, -1);
  cleared =
      [NSUserDefaults.standardUserDefaults integerForKey:@"RescuedStages"];
  testing = NSProcessInfo.processInfo.arguments.count > 1 &&
            [NSProcessInfo.processInfo.arguments[1] isEqualToString:@"--test"];
  int index = testing ? 0
                      : int([NSUserDefaults.standardUserDefaults
                            integerForKey:@"CurrentStage"]);
  [self selectStage:index >= 0 && index < 33 ? index : 0];
  picker = YES;
}
- (void)selectStage:(int)index {
  auto &spec = stages.at(index);
  std::string key = std::string(spec.code) + ".MAP";
  auto bytes = archive->load(key);
  if (index < 5) {
    auto next = std::make_unique<Retro>(bytes);
    game = std::make_unique<Play>(*next);
    level = std::move(next);
    quest.reset();
    field.reset();
  } else {
    auto next = std::make_unique<Field>(bytes, archive->remaps[key]);
    auto vlo = archive->load(key.substr(0, 3) + "_VRAM.VLO");
    NSMutableDictionary *images = [NSMutableDictionary dictionary];
    for (auto &c : next->terrain)
      if (c.texture >= 0 && !images[@(c.texture)]) {
        @autoreleasepool {
          try {
            images[@(c.texture)] = tile(vlo, c.texture);
          } catch (const std::runtime_error &) {
            c.texture = -1;
          }
        }
      }
    tiles = images;
    minimap =
        [[NSImage alloc] initWithSize:NSMakeSize(next->w * 3, next->h * 3)];
    [minimap lockFocus];
    [color(0x537387) setFill];
    for (int p = 0; p < next->w * next->h; p++)
      if (next->safe(p))
        NSRectFill(NSMakeRect((p % next->w) * 3, (p / next->w) * 3, 3, 3));
    [minimap unlockFocus];
    quest = std::make_unique<Quest>(*next);
    field = std::move(next);
    for (int i = 0; i < 5; i++)
      routes[i] = field->distances(field->goals[i], false);
  }
  self.needsDisplay = YES;
  current = cursor = index;
  started = NO;
  picker = NO;
  if (self.window)
    self.window.title = [NSString
        stringWithFormat:@"Frogger  •  %s %02d", spec.world, spec.number];
  if (!testing)
    [NSUserDefaults.standardUserDefaults setInteger:index
                                             forKey:@"CurrentStage"];
}
static constexpr int discMaps[] = {24, 25, 26, 27, 28, 48, 49, 50, 51, 52, 12,
                                   13, 54, 56, 55, 0,  2,  3,  42, 44, 45, 43,
                                   36, 39, 38, 37, 40, 6,  7,  8,  9,  10, 18};
- (NSURL *)engineURL {
  return [NSBundle.mainBundle URLForAuxiliaryExecutable:@"Frogger3D"];
}
- (void)testEngine:(int)players {
  checkEngine = YES;
  if (!self.engineURL)
    exit(2);
  [self launchStage:players ? 1 : -1 arcadePlayers:players];
  if (!engine)
    exit(3);
}
- (void)playStage:(int)index {
  [self launchStage:index arcadePlayers:0];
}
- (void)launchStage:(int)index arcadePlayers:(int)players {
  if (engine)
    return;
  if (!self.engineURL) {
    if(index>=0)[self selectStage:index];
    return;
  }
  NSFileManager *fm = NSFileManager.defaultManager;
  NSURL *dir = [[fm URLsForDirectory:NSApplicationSupportDirectory
                           inDomains:NSUserDomainMask]
                    .firstObject
      URLByAppendingPathComponent:@"com.magsmagnoli.frogger.retro/Engine"
                      isDirectory:YES];
  NSError *error = nil;
  if (![fm createDirectoryAtURL:dir
          withIntermediateDirectories:YES
                           attributes:nil
                                error:&error]) {
    [NSApp presentError:error];
    return;
  }
  if (players &&
      ![fm createDirectoryAtURL:[dir URLByAppendingPathComponent:@"saves"]
          withIntermediateDirectories:YES
                           attributes:nil
                                error:&error]) {
    [NSApp presentError:error];
    return;
  }
  NSURL *image = [dir URLByAppendingPathComponent:@"disc.bin"];
  if (![fm fileExistsAtPath:image.path]) {
    NSOpenPanel *panel = [NSOpenPanel openPanel];
    panel.message =
        @"Choose your Frogger raw disc image (FROGGER.mdf or .bin).";
    if ([panel runModal] != NSModalResponseOK)
      return;
    if ([fm destinationOfSymbolicLinkAtPath:image.path error:nil])
      [fm removeItemAtURL:image error:nil];
    if (![fm createSymbolicLinkAtURL:image
                  withDestinationURL:panel.URL
                               error:&error]) {
      [NSApp presentError:error];
      return;
    }
  }
  NSString *config = enhancedEdition() ? @"enhanced.ini" : @"local.ini";
  NSURL *ini = [dir URLByAppendingPathComponent:config];
  NSURL *defaults = [NSBundle.mainBundle URLForResource:@"engine"
                                          withExtension:@"ini"];
  if (![fm fileExistsAtPath:ini.path]) {
    if (![fm copyItemAtURL:defaults toURL:ini error:&error]) {
      [NSApp presentError:error];
      return;
    }
  } else {
    // Only migrate the shipped prototype bindings. Leave customized input
    // profiles and every other section of the user's INI intact.
    NSString *old = [NSString stringWithContentsOfURL:ini
                                             encoding:NSUTF8StringEncoding
                                                error:&error];
    if (!old) {
      [NSApp presentError:error];
      return;
    }
    NSString *prototype =
        @"kb_superjump = 44\nkb_tongue = 29\nkb_croak = 27\nkb_cam_left = "
        @"20\nkb_cam_right = 8\nkb_pause = 40\nkb_back = 229\nkb_select = 41\n";
    if ([old containsString:prototype]) {
      NSString *stock = [NSString stringWithContentsOfURL:defaults
                                                 encoding:NSUTF8StringEncoding
                                                    error:&error];
      if (!stock) {
        [NSApp presentError:error];
        return;
      }
      NSRange start = [stock rangeOfString:@"kb_superjump = "],
              end = [stock rangeOfString:@"pad_up = "];
      if (start.location != NSNotFound && end.location != NSNotFound &&
          end.location > start.location) {
        NSString *keys = [stock
            substringWithRange:NSMakeRange(start.location,
                                           end.location - start.location)];
        NSString *updated = [old stringByReplacingOccurrencesOfString:prototype
                                                           withString:keys];
        updated =
            [updated stringByReplacingOccurrencesOfString:@"pgxp_zbuffer = 0"
                                               withString:@"pgxp_zbuffer = 1"];
        updated =
            [updated stringByReplacingOccurrencesOfString:@"pgxp_texcorr = 0"
                                               withString:@"pgxp_texcorr = 1"];
        if (![updated writeToURL:ini
                      atomically:YES
                        encoding:NSUTF8StringEncoding
                           error:&error]) {
          [NSApp presentError:error];
          return;
        }
      }
    }
  }
  NSTask *task = [NSTask new];
  task.executableURL = self.engineURL;
  task.currentDirectoryURL = dir;
  NSArray *base = @[ @"--ini", config, @"--disc", @"disc.bin", @"--windowed" ];
  task.arguments = index < 0 ? [base arrayByAddingObject:@"--level-select"]
                             : [base arrayByAddingObjectsFromArray:@[
                                 @"--map", @(discMaps[index]).stringValue
                               ]];
  if (players)
    task.arguments = @[
      @"--ini", config, @"--disc", @"disc.bin", @"--windowed", @"--boot-arcade",
      @"--players", @(players).stringValue
    ];
  NSMutableDictionary *env = NSProcessInfo.processInfo.environment.mutableCopy;
  // Carry earlier picker checkmarks into the retail selector without
  // replacing the game's own unlocks, high scores, or golden frogs.
  uint64_t completedBits = 0, available = 0;
  for (int i = 0; i < 33; i++) {
    if (!(cleared & (1ULL << i)))
      continue;
    completedBits |= 1ULL << discMaps[i];
    if (i + 1 < 33 && stages[i + 1].number != 1)
      available |= 1ULL << discMaps[i + 1];
  }
  env[@"FROGGER_COMPLETED"] = @(completedBits).stringValue;
  env[@"FROGGER_ACCESSIBLE"] = @(available).stringValue;
  if (enhancedEdition())
    env[@"FROGGER_ENHANCED"] = @"1";
  else
    [env removeObjectForKey:@"FROGGER_ENHANCED"];
  if (checkEngine) {
    task.arguments = [task.arguments
        arrayByAddingObjectsFromArray:@[ @"--smoke-test", @"180" ]];
    env[@"FROGGER_TEST_HIDDEN"] = @"1";
    env[@"ALSOFT_DRIVERS"] = @"null";
  }
  if (muted || disc.musicOff)
    env[@"FROGGER_MUSIC_OFF"] = @"1";
  if (muted)
    env[@"ALSOFT_DRIVERS"] = @"null";
  task.environment = env;
  if (![task launchAndReturnError:&error]) {
    [NSApp presentError:error];
    return;
  }
  engine = task;
  if (!players && index >= 0)
    current = cursor = index;
  if (!checkEngine && !players && index >= 0)
    [NSUserDefaults.standardUserDefaults setInteger:index
                                             forKey:@"CurrentStage"];
  [disc update:0 active:NO];
  [self.window orderOut:nil];
}
- (void)resumePicker {
  NSURL *wins =
      [engine.currentDirectoryURL URLByAppendingPathComponent:@"completed.txt"];
  NSString *list = [NSString stringWithContentsOfURL:wins
                                            encoding:NSUTF8StringEncoding
                                               error:nil];
  unsigned long long previous = cleared;
  for (NSString *line in [list componentsSeparatedByString:@"\n"]) {
    if (!line.length)
      continue;
    for (int i = 0; i < 33; i++)
      if ([line isEqualToString:@(discMaps[i]).stringValue])
        cleared |= 1ULL << i;
  }
  if (!checkEngine)
    [NSUserDefaults.standardUserDefaults setInteger:cleared
                                             forKey:@"RescuedStages"];
  if ((cleared & ~previous) & (1ULL << current))
    cursor = (current + 1) % 33;
  int status = engine.terminationStatus;
  engine = nil;
  if (status >= 42 && status <= 44 && !checkEngine) {
    [self launchStage:-1 arcadePlayers:status - 42];
    if (engine)
      return;
    status = 0;
  }
  [NSApp activateIgnoringOtherApps:YES];
  [self.window makeKeyAndOrderFront:nil];
  [self.window makeFirstResponder:self];
  self.needsDisplay = YES;
  if (checkEngine)
    exit(status || !self.window.visible || !picker);
  if (status) {
    NSAlert *alert = [NSAlert new];
    alert.messageText = @"Frogger 3D stopped unexpectedly";
    alert.informativeText = @"Check that the original disc image is available "
                            @"and the engine dependencies are installed.";
    [alert runModal];
  } else if ((cleared & ~previous) & (1ULL << 32))
    [disc show:@"OUTRO" on:self];
}
- (void)tick:(NSTimer *)timer {
  if (engine) {
    if (!engine.running)
      [self resumePicker];
    return;
  }
  if (picker) {
    [disc update:13 active:self.window.isKeyWindow];
    if (enterSelector && !disc.showing) {
      enterSelector = NO;
      [self launchStage:-1 arcadePlayers:0];
    }
    return;
  }
  double now = NSProcessInfo.processInfo.systemUptime;
  double dt = std::min(.05, now - last);
  last = now;
  bool won = (quest ? quest->saved : game->saved) == 31;
  bool failed = (quest ? quest->lives : game->lives) == 0;
  bool paused = quest ? quest->paused : game->paused;
  int song = failed ? 22
             : won    ? (current == 32 || stages[current + 1].number == 1
                             ? zoneTracks[current]
                             : 0)
                      : musicTracks[current];
  [disc update:song active:self.window.isKeyWindow && !paused];
  if (disc.showing)
    return;
  if (!started ||
      (quest ? quest->over() || quest->paused : game->over() || game->paused))
    return;
  {
    auto advance = [&](auto &g, int row) {
      if (!self.window.isKeyWindow && !g.over())
        g.paused = true;
      int lives = g.lives, saved = g.saved;
      double remaining = g.seconds;
      for (double left = dt; left > 0; left -= .01)
        g.step(std::min(.01, left));
      if (!muted && g.lives != lives)
        [(remaining <= dt         ? timeout
          : row >= 8 && row <= 12 ? drown
                                  : fail) play];
      if (g.saved != saved) {
        if (!muted)
          [(g.saved == 31 ? complete : rescue) play];
        if (g.saved == 31) {
          auto defaults = NSUserDefaults.standardUserDefaults;
          cleared |=
              [defaults integerForKey:@"RescuedStages"] | (1ULL << current);
          [defaults setInteger:cleared forKey:@"RescuedStages"];
        }
      }
    };
    if (quest)
      advance(*quest, -1);
    else
      advance(*game, game->row);
  }
  self.needsDisplay = YES;
}
static NSRect arcadeButton(int players) {
  return players == 1 ? NSMakeRect(440, 82, 134, 36)
                      : NSMakeRect(586, 82, 260, 36);
}
- (void)mouseDown:(NSEvent *)e {
  if (!picker || disc.showing)
    return;
  NSPoint p = [self convertPoint:e.locationInWindow fromView:nil];
  double scale =
      std::min(self.bounds.size.width / 900., self.bounds.size.height / 856.);
  double x = (p.x - self.bounds.size.width / 2) / scale + 450,
         y = (p.y - self.bounds.size.height / 2) / scale + 428;
  if (self.engineURL) {
    for (int players = 1; players <= 2; players++)
      if (NSPointInRect(NSMakePoint(x, y), arcadeButton(players))) {
        [self launchStage:cursor arcadePlayers:players];
        return;
      }
  }
  int row = -1;
  for (int i = 0; i < int(stages.size()); i++) {
    int n = stages[i].number;
    if (n == 1)
      row++;
    if (NSPointInRect(NSMakePoint(x, y), NSMakeRect(294 + 111 * (n - 1),
                                                    136 + 73 * row, 98, 54))) {
      [self playStage:i];
      return;
    }
  }
}
- (void)keyDown:(NSEvent *)e {
  self.needsDisplay = YES;
  int key = e.keyCode;
  if (e.isARepeat && (key < 123 || key > 126))
    return;
  if (key == 46) {
    muted = !muted;
    disc.silent = muted;
    if (muted && jump)
      for (NSSound *sound in @[ jump, fail, rescue, complete, timeout, drown ])
        [sound stop];
    return;
  }
  if (disc.showing) {
    if (key == 49 || key == 53 || key == 36)
      [disc skip];
    return;
  }
  if (key == 17) {
    disc.musicOff = !disc.musicOff;
    [NSUserDefaults.standardUserDefaults setBool:disc.musicOff
                                          forKey:@"MusicOff"];
    return;
  }
  if (picker) {
    if (self.engineURL && (key == 18 || key == 19)) {
      [self launchStage:cursor arcadePlayers:key == 18 ? 1 : 2];
      return;
    }
    NSString *movie = key == 9    ? @"INTRO"
                      : key == 8  ? @"CREDITS"
                      : key == 31 ? @"OUTRO"
                      : key == 11 ? @"HASLOGO"
                                  : nil;
    if (movie) {
      [disc show:movie on:self];
      return;
    }
  }
  if (key == 37 || key == 53) {
    if (picker && self.engineURL) {
      [self launchStage:-1 arcadePlayers:0];
      return;
    }
    picker = !picker;
    cursor = current;
    return;
  }
  if (picker) {
    if (key == 36 || key == 49) {
      [self playStage:cursor];
      return;
    }
    int count = int(stages.size());
    int col = stages[cursor].number;
    if (key == 123 || key == 0)
      cursor = (cursor + count - 1) % count;
    if (key == 124 || key == 2)
      cursor = (cursor + 1) % count;
    if (key == 126 || key == 13 || key == 125 || key == 1) {
      int d = key == 126 || key == 13 ? -1 : 1;
      cursor += 1 - col;
      do {
        cursor = (cursor + count + d) % count;
      } while (stages[cursor].number != 1);
      while (cursor + 1 < count && stages[cursor + 1].number > 1 &&
             stages[cursor].number < col)
        cursor++;
    }
    return;
  }
  if (key == 4) {
    hints = !hints;
    return;
  }
  if (key == 15) {
    [self selectStage:current];
    return;
  }
  if (key == 36 && (quest ? quest->over() : game->over())) {
    if ((quest ? quest->saved : game->saved) == 31) {
      if (current + 1 == int(stages.size())) {
        picker = YES;
        cursor = 0;
        [disc show:@"OUTRO" on:self];
        return;
      }
      [self selectStage:current + 1];
    } else
      [self selectStage:current];
    return;
  }
  auto input = [&](auto &g) {
    if (key == 49 || key == 36) {
      if (started)
        g.paused = !g.paused;
      else
        started = YES;
      return;
    }
    if (g.over() || g.paused)
      return;
    double before = g.hop;
    switch (key) {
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
  };
  if (quest)
    input(*quest);
  else
    input(*game);
}
- (void)drawPicker {
  label(@"FROGGER", 48, 34, 42, 0xacf564);
  label(editionName().uppercaseString, 270, 51, 21,
        enhancedEdition() ? 0x71e0ef : 0xffdf82);
  label(self.engineURL ? @"QUICK LAUNCH" : @"CHOOSE A LEVEL", 50, 89, 16, 0x99b8ca);
  if (self.engineURL) {
    label(@"1981 ARCADE", 305, 90, 16, 0xffdf82);
    for (int players = 1; players <= 2; players++) {
      NSRect b = arcadeButton(players);
      box(b.origin.x, b.origin.y, b.size.width, b.size.height,
          players == 1 ? 0x21354c : 0x71e0ef, 9);
      label(players == 1 ? @"1  Solo" : @"2  Take turns",
            b.origin.x + (players == 1 ? 31 : 66), 90, 16,
            players == 1 ? 0xffffff : 0x0b1423);
    }
  }
  label([NSString stringWithFormat:@"%02d / 33  CLEARED",
                                   __builtin_popcountll(cleared)],
        621, 43, 21, 0xffdf82);
  int row = -1;
  for (int i = 0; i < int(stages.size()); i++) {
    auto &s = stages[i];
    if (s.number == 1) {
      row++;
      box(46, 131 + 73 * row, 808, 64, 0x132339, 10);
      box(46, 142 + 73 * row, 5, 42, s.color, 2);
      label([NSString stringWithFormat:@"%02d", row + 1], 71, 151 + 73 * row,
            17, s.color);
      label(@(s.world), 124, 149 + 73 * row, 21, 0xeef5ff);
    }
    int x = 294 + 111 * (s.number - 1), y = 136 + 73 * row;
    bool done = cleared & (1ULL << i);
    box(x, y, 98, 54, i == cursor ? s.color : 0x21354c, 8);
    label([NSString stringWithFormat:@"%02d", s.number], x + 18, y + 13, 21,
          i == cursor ? 0x0b1423 : 0xe9f2f8);
    if (done)
      label(@"✓", x + 62, y + 11, 22, i == cursor ? 0x0b1423 : 0xaff674);
  }
  label(self.engineURL ? @"L  Level select   ·   Return  Launch   ·   In game  "
                         @"Return  Superhop   Esc  Pause"
                       : @"Click or press Return to play    ·    Esc to resume "
                         @"   ·    Space to "
                         @"skip movies",
        50, 793, 15, 0xa4bed4);
  label([NSString stringWithFormat:@"V  Intro     O  Ending     C  Credits     "
                                   @"B  Logos     T  Music %@     M  %@",
                                   disc.musicOff ? @"off" : @"on",
                                   muted ? @"Unmute" : @"Mute"],
        50, 820, 15, 0xffdf82);
}
- (void)drawField {
  auto &f = *field;
  auto &q = *quest;
  double t = q.hop / .13;
  double cx = (q.pos % f.w) * (1 - t) + (q.prev % f.w) * t,
         cz = (q.pos / f.w) * (1 - t) + (q.prev / f.w) * t;
  auto sx = [&](double x) { return 369 + (x - cx) * 42; };
  auto sy = [&](double z) { return 460 - (z - cz) * 42; };
  box(30, 96, 678, 728, 0x101f30);
  NSGradient *background = [[NSGradient alloc]
      initWithStartingColor:[color(stages[current].color)
                                colorWithAlphaComponent:.15]
                endingColor:[color(stages[current].color)
                                colorWithAlphaComponent:.025]];
  [background drawInRect:NSMakeRect(30, 96, 678, 728) angle:90];
  [NSGraphicsContext saveGraphicsState];
  NSRectClip(NSMakeRect(30, 96, 678, 728));
  for (int j = int(cz) - 10; j <= int(cz) + 10; j++)
    for (int i = int(cx) - 9; i <= int(cx) + 9; i++) {
      int p = f.index(i, j);
      if (p < 0)
        continue;
      auto cell = f.terrain[p];
      if (cell.kind == Field::Void)
        continue;
      double x = round(sx(i)), y = round(sy(j));
      if (cell.kind == Field::Hazard) {
        box(x - 21, y - 21, 42, 42, 0x481f37);
        NSImage *texture = tiles[@(cell.texture)];
        if (texture)
          [texture drawInRect:NSMakeRect(x - 21, y - 21, 42, 42)
                     fromRect:NSZeroRect
                    operation:NSCompositingOperationSourceOver
                     fraction:.22
               respectFlipped:YES
                        hints:nil];
        double pulse = sin(i + q.time * 2 + j) * 2;
        box(x - 8 + pulse, y - 3, 12, 2, 0xd85569);
        box(x - 3 - pulse, y + 2, 10, 2, 0xa74862);
      } else if (cell.kind == Field::Bridge) {
        box(x - 21, y - 21, 42, 42, 0x124160);
        box(x - 17, y - 16, 34, 32, 0x55c7a2, 15);
        box(x - 11, y - 10, 22, 20, 0x287556, 10);
      } else {
        NSImage *img = tiles[@(cell.texture)];
        box(x - 21, y - 21, 42, 42, 0x385161);
        if (img)
          sprite(img, x, y, 41, 41);
        else
          box(x - 20, y - 20, 40, 40, stages[current].color, 3);
      }
    }
  int closest = -1;
  for (int i = 0; i < 5; i++)
    if (!(q.saved & (1 << i)) &&
        (closest < 0 || routes[i][q.pos] < routes[closest][q.pos]))
      closest = i;
  if (hints && closest >= 0) {
    auto &d = routes[closest];
    for (int j = q.pos; d[j] > 0;) {
      int next = j;
      for (int k : f.neighbors(j))
        if (f.safe(k) && d[k] < d[next])
          next = k;
      if (next == j)
        break;
      j = next;
      box(sx(j % f.w) - 6, sy(j / f.w) - 6, 12, 12, 0x102638, 6);
      box(sx(j % f.w) - 4, sy(j / f.w) - 4, 8, 8, 0xffe66d, 4);
    }
  }
  for (auto &pat : f.patrols) {
    auto [x, z] = pat.at(q.time);
    double a = sx(x), b = sy(z);
    box(a - 16, b - 16, 32, 32, 0x63182e, 15);
    box(a - 14, b - 15, 28, 28, 0xf34446, 14);
    label(@"×", a - 8, b - 19, 27, 0xffffff);
  }
  for (int j = 0; j < 5; j++)
    if (!(q.saved & (1 << j))) {
      double x = sx(f.goals[j] % f.w), y = sy(f.goals[j] / f.w);
      box(x - 21, y - 21, 42, 42, 0xffdc68, 20);
      box(x - 18, y - 18, 36, 36, 0x112037, 18);
      sprite(goals[j], x, y, 34, 34, 2);
    }
  double h = sin(t * M_PI);
  box(348, 440, 42, 42, 0x0b1423, 19);
  sprite(player[int(h * 3)], 369, 460 - h * 10, 40 + 6 * h, 40 + 6 * h,
         q.facing);
  [NSGraphicsContext restoreGraphicsState];
  box(718, 96, 152, 728, 0x142438, 10);
  label(@"MAP", 733, 111, 16, 0xa6c8db);
  double unit = std::min(130. / f.w, 265. / f.h);
  auto mx = [&](int p) { return 794 + (p % f.w - f.w * .5) * unit; };
  auto my = [&](int p) { return 280 - (p / f.w - f.h * .5 + 1) * unit; };
  sprite(minimap, 794, 280, f.w * unit, f.h * unit);
  for (int i = 0; i < 5; i++)
    if (!(q.saved & (1 << i)))
      box(mx(f.goals[i]) - 3, my(f.goals[i]) - 3, 8, 8, 0xffdc68, 4);
  box(mx(q.pos) - 4, my(q.pos) - 4, 10, 10, 0xbaff61, 5);
  label(@"● You", 732, 437, 15, 0xbaff61);
  label(@"● Rescue", 732, 468, 15, 0xffdc68);
  label(@"● Safe pad", 732, 499, 15, 0x55c7a2);
  label(@"× Avoid red", 732, 530, 15, 0xff7675);
  label(hints ? @"H  Hide path" : @"H  Show path", 731, 614, 15, 0xf5f9ff);
  label(@"L  Levels", 731, 650, 15, 0xf5f9ff);
  label(@"R  Restart", 731, 686, 15, 0xf5f9ff);
  label(@"SPACE", 731, 738, 14, 0x9fb8cb);
  label(@"Pause", 731, 759, 15, 0xf5f9ff);
}
- (void)drawRect:(NSRect)dirty {
  box(0, 0, self.bounds.size.width, self.bounds.size.height, 0x0b1423);
  double scale =
      std::min(self.bounds.size.width / 900., self.bounds.size.height / 856.);
  NSAffineTransform *t = [NSAffineTransform transform];
  [t translateXBy:(self.bounds.size.width - 900 * scale) / 2
              yBy:(self.bounds.size.height - 856 * scale) / 2];
  [t scaleBy:scale];
  [t concat];
  if (picker) {
    if (enterSelector || engine)
      return;
    [self drawPicker];
    return;
  }
  const auto &g = *game;
  auto spec = stages[current];
  int saved = quest ? quest->saved : g.saved,
      lives = quest ? quest->lives : g.lives;
  bool paused = quest ? quest->paused : g.paused, over = !lives || saved == 31;
  double seconds = quest ? quest->seconds : g.seconds;
  label(@"FROGGER", 30, 14, 34, 0xacf564);
  label([NSString stringWithFormat:@"%s  /  %02d", spec.world, spec.number], 32,
        56, 16, spec.color);
  label(@"RESCUED", 278, 22, 12, 0x86b4bf);
  label([NSString stringWithFormat:@"%d / 5", __builtin_popcount(saved)], 278,
        39, 22, 0xffffff);
  label(@"LIVES", 427, 22, 12, 0x86b4bf);
  for (int i = 0; i < lives; i++)
    sprite(player[0], 438 + 25 * i, 55, 22, 22);
  label([NSString stringWithFormat:@"TIME   %02d", (int)ceil(seconds)], 640, 27,
        15, 0xffffff);
  box(640, 54, 230, 8, 0x243548, 4);
  box(640, 54, 230 * seconds / (quest ? field->limit : level->limit), 8,
      seconds < 6 ? 0xff745f : 0xffcf64, 4);
  if (quest)
    [self drawField];
  else {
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
      if (m.type == 10)
        box(x + std::copysign(m.width * 20, m.speed) - 9, y - 14, 18, 28,
            0xf6404e, 8);
    }
    double f = g.hop / .14, h = sin(f * M_PI), x = X(g.x + (g.from - g.x) * f),
           y = Y(g.row + (g.prev - g.row) * f);
    box(x - 18, y + 10, 36, 13, 0x142031, 6);
    sprite(player[int(h * 3)], x, y - h * 14, 48 + h * 7, 48 + h * 7, g.facing);
    [NSGraphicsContext restoreGraphicsState];
  }
  if (!started || paused || over) {
    NSString *msg =
        over ? (saved == 31
                    ? (current == 32 ? @"ALL FIVE HOME  ·  RETURN FOR LEVELS"
                                     : @"ALL FIVE HOME  ·  RETURN FOR NEXT")
                    : @"GAME OVER  ·  RETURN TO RETRY")
        : paused ? @"PAUSED  ·  SPACE TO RESUME"
                 : @"RESCUE FIVE FROGS  ·  SPACE TO START";
    double center = quest ? 369 : 450;
    double top = quest && !started ? 113 : 382;
    box(center - 232, top, 464, 58, 0x0b1423, 12);
    label(msg, center - msg.length * 5.42, top + 17, 18, 0xffe285);
  }
  label(muted ? @"ARROWS / WASD   Hop      L   Levels      SPACE   Pause      "
                @"R   Restart      M   Unmute"
              : @"ARROWS / WASD   Hop      L   Levels      SPACE   Pause      "
                @"R   Restart      M   Mute",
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
    if (!folder && !test) {
      NSUserDefaults *original = [[NSUserDefaults alloc] initWithSuiteName:@"com.magsmagnoli.frogger.retro"];
      folder = [original stringForKey:@"GameFiles"];
    }
    Board *view = [[Board alloc] initWithFrame:NSMakeRect(0, 0, 900, 856)];
    BOOL needsPrototype = test || !view.engineURL;
    if (!needsPrototype)
      [view prepareLauncher];
    while (needsPrototype) {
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
      int index = getenv("STAGE") ? atoi(getenv("STAGE")) : -1;
      for (int i = 0; i < 33; i++) {
        @autoreleasepool {
          [view selectStage:i];
          auto frame = [view bitmapImageRepForCachingDisplayInRect:view.bounds];
          [view cacheDisplayInRect:view.bounds toBitmapImageRep:frame];
        }
      }
      if (index >= 0 && index < int(stages.size()))
        [view selectStage:index];
      else
        [view loadFolder:folder];
      auto rep = [view bitmapImageRepForCachingDisplayInRect:view.bounds];
      [view cacheDisplayInRect:view.bounds toBitmapImageRep:rep];
      return [[rep representationUsingType:NSBitmapImageFileTypePNG
                                properties:@{}] writeToFile:@(argv[3])
                                                 atomically:YES]
                 ? 0
                 : 2;
    }
    if (needsPrototype) [[NSUserDefaults standardUserDefaults] setObject:folder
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
    window.title = [@"Frogger  •  " stringByAppendingString:editionName()];
    window.contentView = view;
    [window center];
    [window makeFirstResponder:view];
    [window makeKeyAndOrderFront:nil];
    [NSApp activateIgnoringOtherApps:YES];
    if (argc == 2 && !strcmp(argv[1], "--test3d"))
      [view testEngine:0];
    else if (argc == 3 && !strcmp(argv[1], "--test-arcade") &&
             (atoi(argv[2]) == 1 || atoi(argv[2]) == 2))
      [view testEngine:atoi(argv[2])];
    else if (argc == 2 && !strcmp(argv[1], "--level-select"))
      [view launchStage:-1 arcadePlayers:0];
    else if (argc == 3 && !strcmp(argv[1], "--stage") && atoi(argv[2]) >= 1 &&
             atoi(argv[2]) <= 33)
      [view playStage:atoi(argv[2]) - 1];
    else
      [view startIntro];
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
