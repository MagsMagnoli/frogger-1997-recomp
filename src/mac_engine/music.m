#include "core.h"
#import <AVFoundation/AVFoundation.h>
#import <Cocoa/Cocoa.h>
static AVAudioPlayer *player;
static float gain = .35;
static BOOL muted;
static void updateVolume(void) {
  player.volume =
      (muted || getenv("FROGGER_TEST_HIDDEN") || getenv("FROGGER_MUSIC_OFF"))
          ? 0
          : gain;
}
void w2c_env_FroggerXA_Play(struct w2c_env *ctx, u32 file, u32 channel,
                            u32 loop) {
  static const int tracks[5][7] = {{18, 9, 2, 21, 16, 3, 20},
                                   {14, 12, 4, 10, 17, 8, 5},
                                   {11, 6, 19, 15, 7, 13, 13},
                                   {23, 24, 25, 26, 27, 28, 29},
                                   {30, 31, 32, 22, 31, 30, 31}};
  if (file >= 5 || channel >= 7)
    return;
  @autoreleasepool {
    NSURL *dir = [NSFileManager.defaultManager
                     URLsForDirectory:NSApplicationSupportDirectory
                            inDomains:NSUserDomainMask]
                     .firstObject;
    NSURL *url = [dir
        URLByAppendingPathComponent:
            [NSString stringWithFormat:
                          @"com.magsmagnoli.frogger.retro/Media/Track%02d.wav",
                          tracks[file][channel]]];
    [player stop];
    player = [[AVAudioPlayer alloc] initWithContentsOfURL:url error:nil];
    player.numberOfLoops = loop ? -1 : 0;
    updateVolume();
    [player play];
  }
}
u32 w2c_env_FroggerXA_IsPlaying(struct w2c_env *c) { return player.playing; }
void w2c_env_FroggerXA_Pause(struct w2c_env *c) { [player pause]; }
void w2c_env_FroggerXA_Resume(struct w2c_env *c) { [player play]; }
void w2c_env_FroggerXA_Stop(struct w2c_env *c) {
  [player stop];
  player = nil;
}
void w2c_env_FroggerXA_Shutdown(struct w2c_env *c) {
  [player stop];
  player = nil;
}
void w2c_env_FroggerXA_SetVolume(struct w2c_env *c, u32 value) {
  gain = .7 * MIN(value, 127) / 127.;
  updateVolume();
}
void w2c_env_FroggerXA_SetMuteOverride(struct w2c_env *c, u32 mute) {
  muted = mute;
  updateVolume();
}
void macFocus(void) {
  if (getenv("FROGGER_TEST_HIDDEN"))
    return;
  [NSApp setActivationPolicy:NSApplicationActivationPolicyRegular];
  [NSApp activateIgnoringOtherApps:YES];
}

// AppKit can dispatch actions inside SDL_PollEvent. Defer guest calls to present.
static int pending;
static NSMenu *rates, *cheats;
@interface FroggerActions : NSObject
@end
@implementation FroggerActions
- (void)choose:(NSMenuItem *)item {
  pending = (int)item.tag;
}
@end
static FroggerActions *actions;

static NSMenu *addMenu(NSString *title, NSArray<NSString *> *labels,
                       NSArray<NSNumber *> *tags) {
  NSMenu *menu = [[NSMenu alloc] initWithTitle:title];
  menu.autoenablesItems = NO;
  NSMenuItem *root = [[NSMenuItem alloc] initWithTitle:title action:nil keyEquivalent:@""];
  root.submenu = menu;
  [NSApp.mainMenu addItem:root];
  for (NSUInteger i = 0; i < labels.count; i++) {
    NSMenuItem *item = [menu addItemWithTitle:labels[i] action:@selector(choose:)
                               keyEquivalent:@""];
    item.tag = tags[i].integerValue;
    item.target = actions;
  }
  return menu;
}

int macPendingCommand(void) {
  int command = pending;
  pending = 0;
  return command;
}

void macMenus(int state) {
  static int previous = -1;
  if (!rates) {
    if (!NSApp.mainMenu)
      NSApp.mainMenu = [[NSMenu alloc] initWithTitle:@""];
    actions = [FroggerActions new];
    rates = addMenu(@"Frame Rate", @[@"30 FPS", @"60 FPS", @"120 FPS"],
                    @[@30, @60, @120]);
    cheats = addMenu(@"Cheats", @[@"Infinite Lives", @"Unlock All Zones",
                     @"Unlock All Levels", @"Freeze Timer", @"Disable Collisions"],
                     @[@1, @2, @3, @4, @5]);
    [cheats addItem:NSMenuItem.separatorItem];
    [cheats addItemWithTitle:@"" action:nil keyEquivalent:@""].enabled = NO;
  }
  if (previous == state)
    return;
  previous = state;
  for (NSMenuItem *item in rates.itemArray)
    item.state = item.tag == (state >> 8);
  for (NSMenuItem *item in cheats.itemArray) {
    if (item.tag) {
      item.enabled = (state & 64) != 0;
      item.state = !!(state & (1 << item.tag));
    }
  }
  cheats.itemArray.lastObject.title = (state & 128)
      ? @"Saving off until relaunch" : @"Using cheats disables saving until relaunch";
}

void macTestMenu(int command) {
  NSMenu *menu = command >= 30 ? rates : cheats;
  NSInteger index = [menu indexOfItemWithTag:command];
  if (index >= 0 && [menu itemAtIndex:index].enabled)
    [menu performActionForItemAtIndex:index];
}
