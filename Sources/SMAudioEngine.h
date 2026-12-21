#import <Foundation/Foundation.h>
#import "SMTrack.h"

extern NSString *const SMAudioEngineDidChangeTrackNotification;
extern NSString *const SMAudioEngineDidChangePlaybackStateNotification;
extern NSString *const SMAudioEngineDidUpdateLibraryNotification;
extern NSString *const SMAudioEngineDidBlockSpeakerNotification;
extern NSString *const SMAudioEngineDidChangeUIModeNotification;

typedef NS_ENUM(NSInteger, SMRepeatMode) {
    SMRepeatModeOff = 0,
    SMRepeatModeAll = 1,
    SMRepeatModeOne = 2
};

typedef NS_ENUM(NSInteger, SMEQPreset) {
    SMEQPresetNormal = 0,
    SMEQPresetPop = 1,
    SMEQPresetRock = 2,
    SMEQPresetJazz = 3,
    SMEQPresetClassical = 4,
    SMEQPresetBassBoost = 5,
    SMEQPresetCustom = 6
};

@interface SMAudioEngine : NSObject

@property (nonatomic, strong, readonly) NSMutableArray<SMTrack *> *library;
@property (nonatomic, strong, readonly) SMTrack *currentTrack;
@property (nonatomic, assign, readonly) NSInteger currentIndex;
@property (nonatomic, assign, readonly) BOOL isPlaying;
@property (nonatomic, assign) BOOL shuffleEnabled;
@property (nonatomic, assign) SMRepeatMode repeatMode;

@property (nonatomic, assign) BOOL eqEnabled;
@property (nonatomic, assign) SMEQPreset currentPreset;
@property (nonatomic, assign) float bassBoost;
@property (nonatomic, assign) BOOL volumeBoosterEnabled;
@property (nonatomic, assign) BOOL caffeineEnabled;
@property (nonatomic, assign) BOOL blockInternalSpeaker;
@property (nonatomic, assign) BOOL classicUIEnabled;

+ (instancetype)sharedEngine;
+ (NSArray<NSString *> *)presetNames;
+ (NSArray<NSString *> *)bandLabels;

- (void)scanOfflineLibrary;
- (void)importFileURLs:(NSArray<NSURL *> *)urls;
- (void)playTrackAtIndex:(NSInteger)index;
- (void)playTrackWithPath:(NSString *)path;
- (void)togglePlayPause;
- (void)play;
- (void)pause;
- (void)nextTrack;
- (void)previousTrack;
- (void)seekToTime:(NSTimeInterval)seconds;
- (NSTimeInterval)currentTime;
- (NSTimeInterval)duration;

- (void)toggleFavoriteForTrack:(SMTrack *)track;
- (NSArray<SMTrack *> *)favoriteTracks;
- (BOOL)renameTrack:(SMTrack *)track toTitle:(NSString *)newTitle artist:(NSString *)newArtist;
- (void)setCoverImage:(UIImage *)image forTrack:(SMTrack *)track;
- (BOOL)deleteTracks:(NSArray<SMTrack *> *)tracks;
- (BOOL)isOutputtingToInternalSpeaker;
- (NSString *)currentOutputRouteName;

// Albums
- (NSArray<NSString *> *)albumNames;
- (BOOL)createAlbumNamed:(NSString *)name;
- (void)deleteAlbumNamed:(NSString *)name;
- (void)addTrack:(SMTrack *)track toAlbum:(NSString *)albumName;
- (void)removeTrack:(SMTrack *)track fromAlbum:(NSString *)albumName;
- (NSArray<SMTrack *> *)tracksInAlbum:(NSString *)albumName;
- (UIImage *)coverImageForAlbum:(NSString *)albumName;

- (void)syncWidgetState;

- (float)gainForBand:(NSInteger)band;
- (void)setGain:(float)gainDB forBand:(NSInteger)band;
- (void)applyPreset:(SMEQPreset)preset;

@end
