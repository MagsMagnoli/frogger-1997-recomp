#pragma once
#import <AVFoundation/AVFoundation.h>
#import <AVKit/AVKit.h>
#import <Cocoa/Cocoa.h>

// CD-DA tracks in the order used by campaign.hpp. Derived from Game_xa_tunes
// and map_ps1_xa_to_pc_cdda_track in the upstream game.
static constexpr int musicTracks[] = {
    14, 14, 15, 15, 15, 20, 21, 21, 20, 21, 12, 6, 9, 9, 8, 2, 2,
    3,  19, 19, 19, 18, 17, 17, 16, 17, 16, 5,  4, 5, 5, 4, 10};
static constexpr int zoneTracks[] = {
    27, 27, 27, 27, 27, 31, 31, 31, 31, 31, 25, 25, 32, 32, 32, 23, 23,
    23, 30, 30, 30, 30, 29, 29, 29, 29, 29, 24, 24, 24, 24, 24, 26};
static NSURL *mediaURL(NSString *name) {
  NSURL *root = [NSFileManager.defaultManager
                    URLsForDirectory:NSApplicationSupportDirectory
                           inDomains:NSUserDomainMask]
                    .firstObject;
  return
      [[root URLByAppendingPathComponent:@"com.magsmagnoli.frogger.retro/Media"]
          URLByAppendingPathComponent:name];
}
static AVAudioPlayer *trackPlayer(int number) {
  auto url = mediaURL([NSString stringWithFormat:@"Track%02d.wav", number]);
  return [[AVAudioPlayer alloc] initWithContentsOfURL:url error:nil];
}
@interface DiscPlayer : NSObject {
  AVAudioPlayer *music;
  AVPlayerView *screen;
  int track;
  BOOL creditsNext, suspended;
}
@property(nonatomic) BOOL silent;
@property(nonatomic) BOOL musicOff;
- (BOOL)showing;
- (void)show:(NSString *)name on:(NSView *)board;
- (void)skip;
- (void)update:(int)number active:(BOOL)active;
@end

@implementation DiscPlayer
- (BOOL)showing {
  return screen != nil;
}
- (void)skip {
  if (!screen)
    return;
  [NSNotificationCenter.defaultCenter removeObserver:self];
  [screen.player pause];
  screen.player = nil;
  [screen removeFromSuperview];
  screen = nil;
  creditsNext = NO;
  suspended = NO;
}
- (void)finished:(NSNotification *)note {
  if (note.object != screen.player.currentItem)
    return;
  NSView *board = screen.superview;
  BOOL next = creditsNext;
  [self skip];
  if (next)
    [self show:@"CREDITS" on:board];
}
- (void)show:(NSString *)name on:(NSView *)board {
  NSURL *url = mediaURL([name stringByAppendingPathExtension:@"mp4"]);
  if (![NSFileManager.defaultManager fileExistsAtPath:url.path])
    return;
  [self skip];
  [music pause];
  creditsNext = [name isEqual:@"OUTRO"];
  screen = [[AVPlayerView alloc] initWithFrame:board.bounds];
  screen.autoresizingMask = NSViewWidthSizable | NSViewHeightSizable;
  screen.controlsStyle = AVPlayerViewControlsStyleNone;
  screen.player = [AVPlayer playerWithURL:url];
  screen.player.volume = .65;
  screen.player.muted = self.silent;
  [board addSubview:screen];
  [board.window makeFirstResponder:board];
  for (NSString *event in @[
         AVPlayerItemDidPlayToEndTimeNotification,
         AVPlayerItemFailedToPlayToEndTimeNotification
       ])
    [NSNotificationCenter.defaultCenter addObserver:self
                                           selector:@selector(finished:)
                                               name:event
                                             object:screen.player.currentItem];
  [screen.player play];
}
- (void)update:(int)number active:(BOOL)active {
  if (screen) {
    screen.player.muted = self.silent;
    if (screen.player.status == AVPlayerStatusFailed) {
      [self skip];
      return;
    }
    if (active && suspended) {
      [screen.player play];
      suspended = NO;
    }
    if (!active && !suspended) {
      [screen.player pause];
      suspended = YES;
    }
    return;
  }
  if (number != track) {
    [music stop];
    track = number;
    music = number ? trackPlayer(number) : nil;
    music.volume = .35;
    music.numberOfLoops = number >= 22 ? 0 : -1;
    if (active && !self.silent && !self.musicOff)
      [music play];
  }
  if (!active || self.silent || self.musicOff) {
    if (music.playing)
      [music pause];
  } else if (music && !music.playing &&
             (number < 22 || music.currentTime > 0)) {
    [music play];
  }
}
@end
