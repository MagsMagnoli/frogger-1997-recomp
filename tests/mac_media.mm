#include "media.hpp"

// Run on a logged-in Mac after local disc import. Keep audio silent.
int main() {
  @autoreleasepool {
    [NSApplication sharedApplication];
    [NSApp finishLaunching];
    for (int t = 2; t <= 32; t++) {
      AVAudioPlayer *audio = trackPlayer(t);
      if (audio.duration < 1 || audio.numberOfChannels != 2 ||
          ![audio prepareToPlay])
        return t;
      if (t == 14 || t == 13) {
        audio.volume = 0;
        if (![audio play])
          return 40;
        [NSThread sleepForTimeInterval:.25];
        if (audio.currentTime <= 0)
          return 41;
        [audio stop];
      }
    }
    NSLog(@"Verified all 31 CD audio streams");
    NSView *board = [[NSView alloc] initWithFrame:NSMakeRect(0, 0, 640, 480)];
    NSWindow *window =
        [[NSWindow alloc] initWithContentRect:NSMakeRect(-2000, -2000, 320, 240)
                                    styleMask:NSWindowStyleMaskBorderless
                                      backing:NSBackingStoreBuffered
                                        defer:NO];
    window.contentView = board;
    [window orderBack:nil];
    DiscPlayer *disc = [DiscPlayer new];
    disc.silent = YES;
    for (NSString *name in @[ @"HASLOGO", @"INTRO", @"OUTRO", @"CREDITS" ]) {
      [disc show:name on:board];
      AVPlayerView *screen = (AVPlayerView *)board.subviews.firstObject;
      if (!screen)
        return 42;
      NSDate *end = [NSDate dateWithTimeIntervalSinceNow:5];
      while ([end timeIntervalSinceNow] > 0 &&
             !(screen.readyForDisplay &&
               CMTimeGetSeconds(screen.player.currentTime) > .08)) {
        [NSRunLoop.currentRunLoop
            runUntilDate:[NSDate dateWithTimeIntervalSinceNow:.04]];
      }
      NSLog(@"%@ ready=%d elapsed=%.3f", name, screen.readyForDisplay,
            CMTimeGetSeconds(screen.player.currentTime));
      if (!screen.readyForDisplay ||
          !(CMTimeGetSeconds(screen.player.currentTime) > .08))
        return 43;
      [disc skip];
      if (disc.showing || board.subviews.count)
        return 44;
    }
  }
}
