#import "SMAudioEngine.h"
#import "SMAudioShim.h"
#import "SMColorExtractor.h"
#import <AVFoundation/AVFoundation.h>
#import <MediaPlayer/MediaPlayer.h>
#import <dlfcn.h>

@interface SMWidgetBridge : NSObject
+ (void)reloadAll;
@end

NSString *const SMAudioEngineDidChangeTrackNotification = @"SMAudioEngineDidChangeTrackNotification";
NSString *const SMAudioEngineDidChangePlaybackStateNotification = @"SMAudioEngineDidChangePlaybackStateNotification";
NSString *const SMAudioEngineDidUpdateLibraryNotification = @"SMAudioEngineDidUpdateLibraryNotification";
NSString *const SMAudioEngineDidBlockSpeakerNotification = @"SMAudioEngineDidBlockSpeakerNotification";
NSString *const SMAudioEngineDidChangeUIModeNotification = @"SMAudioEngineDidChangeUIModeNotification";

static NSString *const kSMBookmarkKey = @"SoniqMusicImportedBookmarks";
static NSString *const kSMEQEnabledKey = @"SoniqMusicEQEnabled";
static NSString *const kSMEQPresetKey = @"SoniqMusicEQPreset";
static NSString *const kSMEQBandsKey = @"SoniqMusicEQBands";
static NSString *const kSMBassBoostKey = @"SoniqMusicBassBoost";
static NSString *const kSMVolumeBoosterKey = @"SoniqMusicVolumeBooster";
static NSString *const kSMCaffeineKey = @"SoniqMusicCaffeine";
static NSString *const kSMBlockSpeakerKey = @"SoniqMusicBlockInternalSpeaker";
static NSString *const kSMClassicUIKey = @"SoniqMusicClassicUI";
static NSString *const kSMFavoritesKey = @"SoniqMusicFavoritePaths";
static NSString *const kSMTrackOverridesKey = @"SoniqMusicTrackOverrides";
static NSString *const kSMListenCountsKey = @"SoniqMusicListenCounts";
static NSString *const kSMAlbumsKey = @"SoniqMusicAlbums";

@interface SMAudioEngine ()
@property (nonatomic, strong) NSMutableArray<SMTrack *> *library;
@property (nonatomic, strong) SMTrack *currentTrack;
@property (nonatomic, assign) NSInteger currentIndex;
@property (nonatomic, assign) BOOL isPlaying;
@property (nonatomic, assign) NSTimeInterval activeDuration;
@property (nonatomic, strong) NSTimer *finishPollTimer;
@property (nonatomic, strong) NSMutableArray<NSNumber *> *bandGains;
@property (nonatomic, copy) NSString *pendingPlayPath;
@property (nonatomic, assign) NSTimeInterval sessionListenedSeconds;
@property (nonatomic, assign) BOOL sessionCountedListen;
@property (nonatomic, assign) NSTimeInterval lastPolledPosition;
@end

@implementation SMAudioEngine

+ (instancetype)sharedEngine {
    static SMAudioEngine *shared = nil;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        shared = [[self alloc] init];
    });
    return shared;
}

+ (NSArray<NSString *> *)presetNames {
    return @[@"Normal", @"Pop", @"Rock", @"Jazz", @"Classical", @"Bass Boost", @"Custom"];
}

+ (NSArray<NSString *> *)bandLabels {
    return @[@"31", @"62", @"125", @"250", @"500", @"1K", @"2K", @"4K", @"8K", @"16K"];
}

- (instancetype)init {
    if ((self = [super init])) {
        _library = [NSMutableArray array];
        _currentIndex = -1;
        _bandGains = [NSMutableArray arrayWithCapacity:SM_EQ_BANDS];
        for (int i = 0; i < SM_EQ_BANDS; i++) [_bandGains addObject:@0.0f];

        [self setupAudioSession];
        [self setupRemoteCommands];
        sm_audio_init();
        [self loadEQPreferences];

        _finishPollTimer = [NSTimer scheduledTimerWithTimeInterval:0.25
                                                            target:self
                                                          selector:@selector(pollPlaybackStatus)
                                                          userInfo:nil
                                                           repeats:YES];
        [[NSRunLoop mainRunLoop] addTimer:_finishPollTimer forMode:NSRunLoopCommonModes];
    }
    return self;
}

- (void)setupAudioSession {
    AVAudioSession *session = [AVAudioSession sharedInstance];
    AVAudioSessionCategoryOptions opts = AVAudioSessionCategoryOptionAllowBluetooth | AVAudioSessionCategoryOptionAllowAirPlay;
    if (@available(iOS 10.0, *)) {
        opts |= AVAudioSessionCategoryOptionAllowBluetoothA2DP;
    }
    [session setCategory:AVAudioSessionCategoryPlayback mode:AVAudioSessionModeDefault options:opts error:nil];
    [session setActive:YES error:nil];

    [[NSNotificationCenter defaultCenter] addObserver:self
                                             selector:@selector(handleInterruption:)
                                                 name:AVAudioSessionInterruptionNotification
                                               object:session];
    [[NSNotificationCenter defaultCenter] addObserver:self
                                             selector:@selector(handleRouteChange:)
                                                 name:AVAudioSessionRouteChangeNotification
                                               object:session];
}

- (void)handleRouteChange:(NSNotification *)note {
    if (!self.blockInternalSpeaker || !self.isPlaying) return;
    if ([self isOutputtingToInternalSpeaker]) {
        dispatch_async(dispatch_get_main_queue(), ^{
            [self pause];
            [[NSNotificationCenter defaultCenter] postNotificationName:SMAudioEngineDidBlockSpeakerNotification object:self];
        });
    }
}

- (BOOL)isOutputtingToInternalSpeaker {
    AVAudioSessionRouteDescription *route = [AVAudioSession sharedInstance].currentRoute;
    if (route.outputs.count == 0) return YES;
    for (AVAudioSessionPortDescription *out in route.outputs) {
        if ([out.portType isEqualToString:AVAudioSessionPortBuiltInSpeaker] ||
            [out.portType isEqualToString:AVAudioSessionPortBuiltInReceiver]) {
            return YES;
        }
    }
    return NO;
}

- (NSString *)currentOutputRouteName {
    AVAudioSessionRouteDescription *route = [AVAudioSession sharedInstance].currentRoute;
    AVAudioSessionPortDescription *first = route.outputs.firstObject;
    return first.portName.length ? first.portName : @"Speaker";
}

- (void)handleInterruption:(NSNotification *)note {
    AVAudioSessionInterruptionType type = [note.userInfo[AVAudioSessionInterruptionTypeKey] unsignedIntegerValue];
    if (type == AVAudioSessionInterruptionTypeBegan) {
        [self pause];
    } else if (type == AVAudioSessionInterruptionTypeEnded) {
        AVAudioSessionInterruptionOptions opt = [note.userInfo[AVAudioSessionInterruptionOptionKey] unsignedIntegerValue];
        if (opt & AVAudioSessionInterruptionOptionShouldResume) {
            [self play];
        }
    }
}

- (void)setupRemoteCommands {
    MPRemoteCommandCenter *rcc = [MPRemoteCommandCenter sharedCommandCenter];
    [rcc.playCommand addTargetWithHandler:^MPRemoteCommandHandlerStatus(MPRemoteCommandEvent *event) {
        [self play];
        return MPRemoteCommandHandlerStatusSuccess;
    }];
    [rcc.pauseCommand addTargetWithHandler:^MPRemoteCommandHandlerStatus(MPRemoteCommandEvent *event) {
        [self pause];
        return MPRemoteCommandHandlerStatusSuccess;
    }];
    [rcc.togglePlayPauseCommand addTargetWithHandler:^MPRemoteCommandHandlerStatus(MPRemoteCommandEvent *event) {
        [self togglePlayPause];
        return MPRemoteCommandHandlerStatusSuccess;
    }];
    [rcc.nextTrackCommand addTargetWithHandler:^MPRemoteCommandHandlerStatus(MPRemoteCommandEvent *event) {
        [self nextTrack];
        return MPRemoteCommandHandlerStatusSuccess;
    }];
    [rcc.previousTrackCommand addTargetWithHandler:^MPRemoteCommandHandlerStatus(MPRemoteCommandEvent *event) {
        [self previousTrack];
        return MPRemoteCommandHandlerStatusSuccess;
    }];
    [rcc.changePlaybackPositionCommand addTargetWithHandler:^MPRemoteCommandHandlerStatus(MPRemoteCommandEvent *event) {
        MPChangePlaybackPositionCommandEvent *posEvent = (MPChangePlaybackPositionCommandEvent *)event;
        [self seekToTime:posEvent.positionTime];
        return MPRemoteCommandHandlerStatusSuccess;
    }];
}

- (void)pollPlaybackStatus {
    if (!self.isPlaying) return;
    if (sm_audio_did_finish()) {
        if (self.repeatMode == SMRepeatModeOne) {
            self.sessionListenedSeconds = 0;
            self.sessionCountedListen = NO;
            self.lastPolledPosition = 0;
            [self seekToTime:0];
            [self play];
        } else {
            [self nextTrack];
        }
        return;
    }

    NSTimeInterval pos = [self currentTime];
    // Accumulate active listening seconds (ignore large jumps/seeks)
    double delta = pos - self.lastPolledPosition;
    if (delta > 0.0 && delta < 1.5) {
        self.sessionListenedSeconds += delta;
    }
    self.lastPolledPosition = pos;

    if (!self.sessionCountedListen && self.sessionListenedSeconds >= 30.0 && self.currentTrack) {
        self.sessionCountedListen = YES;
        [self incrementListenCountForTrack:self.currentTrack];
    }
}

- (void)incrementListenCountForTrack:(SMTrack *)track {
    if (!track.fileURL.path.length) return;
    NSString *std = track.fileURL.path.stringByStandardizingPath;
    NSUserDefaults *ud = [NSUserDefaults standardUserDefaults];
    NSMutableDictionary *counts = [[ud dictionaryForKey:kSMListenCountsKey] mutableCopy] ?: [NSMutableDictionary dictionary];
    NSInteger next = [counts[std] integerValue] + 1;
    counts[std] = @(next);
    track.listenCount = next;
    [ud setObject:counts forKey:kSMListenCountsKey];
    [ud synchronize];
    [[NSNotificationCenter defaultCenter] postNotificationName:SMAudioEngineDidUpdateLibraryNotification object:self];
}

#pragma mark - Offline Library Scanning

- (NSURL *)documentsMusicDirectory {
    NSURL *docs = [[NSFileManager defaultManager] URLsForDirectory:NSDocumentDirectory inDomains:NSUserDomainMask].firstObject;
    return docs;
}

- (void)scanOfflineLibrary {
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
        NSMutableArray<SMTrack *> *found = [NSMutableArray array];
        NSMutableSet<NSString *> *seenPaths = [NSMutableSet set];
        NSFileManager *fm = [NSFileManager defaultManager];

        NSMutableArray<NSURL *> *roots = [NSMutableArray array];
        NSURL *docs = [self documentsMusicDirectory];
        if (docs) [roots addObject:docs];

        // Also scan /var/mobile/Media/Music or /var/mobile/Downloads if accessible (jailbreak convenience)
        for (NSString *jbPath in @[@"/var/mobile/Media/SoniqMusic", @"/var/mobile/Downloads", @"/var/mobile/Documents"]) {
            if ([fm fileExistsAtPath:jbPath]) {
                [roots addObject:[NSURL fileURLWithPath:jbPath]];
            }
        }

        for (NSURL *root in roots) {
            NSDirectoryEnumerator *en = [fm enumeratorAtURL:root
                                includingPropertiesForKeys:@[NSURLIsRegularFileKey]
                                                   options:NSDirectoryEnumerationSkipsHiddenFiles
                                              errorHandler:nil];
            for (NSURL *fileURL in en) {
                if ([SMTrack isSupportedAudioExtension:fileURL.pathExtension]) {
                    NSString *stdPath = fileURL.path.stringByStandardizingPath;
                    if (![seenPaths containsObject:stdPath]) {
                        [seenPaths addObject:stdPath];
                        SMTrack *t = [SMTrack trackWithFileURL:fileURL];
                        if (t) [found addObject:t];
                    }
                }
            }
        }

        [found sortUsingComparator:^NSComparisonResult(SMTrack *a, SMTrack *b) {
            return [a.title localizedCaseInsensitiveCompare:b.title];
        }];

        dispatch_async(dispatch_get_main_queue(), ^{
            NSString *curStd = self.currentTrack.fileURL.path.stringByStandardizingPath;
            self.library = found;
            self.currentIndex = -1;
            if (curStd.length) {
                for (NSInteger i = 0; i < (NSInteger)found.count; i++) {
                    if ([found[i].fileURL.path.stringByStandardizingPath isEqualToString:curStd]) {
                        self.currentIndex = i;
                        self.currentTrack = found[i];
                        break;
                    }
                }
            }
            [self syncWidgetState];
            [[NSNotificationCenter defaultCenter] postNotificationName:SMAudioEngineDidUpdateLibraryNotification object:self];

            if (self.pendingPlayPath.length) {
                NSString *target = [self.pendingPlayPath copy];
                self.pendingPlayPath = nil;
                [self playTrackWithPath:target];
            }
        });
    });
}

- (void)importFileURLs:(NSArray<NSURL *> *)urls {
    if (!urls.count) return;
    NSURL *docs = [self documentsMusicDirectory];
    NSFileManager *fm = [NSFileManager defaultManager];

    for (NSURL *url in urls) {
        BOOL scoped = [url startAccessingSecurityScopedResource];
        NSNumber *isDir = nil;
        [url getResourceValue:&isDir forKey:NSURLIsDirectoryKey error:nil];

        if (isDir.boolValue) {
            NSDirectoryEnumerator *en = [fm enumeratorAtURL:url
                                includingPropertiesForKeys:nil
                                                   options:NSDirectoryEnumerationSkipsHiddenFiles
                                              errorHandler:nil];
            for (NSURL *sub in en) {
                if ([SMTrack isSupportedAudioExtension:sub.pathExtension]) {
                    NSURL *dest = [docs URLByAppendingPathComponent:sub.lastPathComponent];
                    if (![fm fileExistsAtPath:dest.path]) {
                        [fm copyItemAtURL:sub toURL:dest error:nil];
                    }
                }
            }
        } else if ([SMTrack isSupportedAudioExtension:url.pathExtension]) {
            NSURL *dest = [docs URLByAppendingPathComponent:url.lastPathComponent];
            if (![fm fileExistsAtPath:dest.path]) {
                [fm copyItemAtURL:url toURL:dest error:nil];
            }
        }

        if (scoped) [url stopAccessingSecurityScopedResource];
    }
    [self scanOfflineLibrary];
}

#pragma mark - Playback Control

- (void)playTrackAtIndex:(NSInteger)index {
    if (index < 0 || index >= (NSInteger)self.library.count) return;
    SMTrack *track = self.library[index];

    double dur = 0;
    uint32_t sr = 44100, ch = 2;
    if (!sm_audio_load_file(track.fileURL.path.UTF8String, &dur, &sr, &ch)) {
        return;
    }

    if (dur > 0 && track.duration <= 0) {
        track.duration = dur;
    }
    self.activeDuration = (dur > 0) ? dur : track.duration;
    self.currentIndex = index;
    self.currentTrack = track;
    self.sessionListenedSeconds = 0.0;
    self.sessionCountedListen = NO;
    self.lastPolledPosition = 0.0;

    [self play];
    [[NSNotificationCenter defaultCenter] postNotificationName:SMAudioEngineDidChangeTrackNotification object:self];
}

- (void)playTrackWithPath:(NSString *)path {
    if (!path.length) return;
    NSString *std = path.stringByStandardizingPath;
    for (NSInteger i = 0; i < (NSInteger)self.library.count; i++) {
        if ([self.library[i].fileURL.path.stringByStandardizingPath isEqualToString:std]) {
            [self playTrackAtIndex:i];
            return;
        }
    }
    if (self.library.count == 0) {
        self.pendingPlayPath = std;
        if ([[NSFileManager defaultManager] fileExistsAtPath:std]) {
            SMTrack *direct = [SMTrack trackWithFileURL:[NSURL fileURLWithPath:std]];
            if (direct) {
                [self.library addObject:direct];
                [self playTrackAtIndex:0];
            }
        }
    }
}

- (void)togglePlayPause {
    if (self.isPlaying) {
        [self pause];
    } else if (self.currentTrack) {
        [self play];
    } else if (self.library.count > 0) {
        [self playTrackAtIndex:0];
    }
}

- (void)play {
    if (!self.currentTrack) return;
    if (self.blockInternalSpeaker && [self isOutputtingToInternalSpeaker]) {
        self.isPlaying = NO;
        [[NSNotificationCenter defaultCenter] postNotificationName:SMAudioEngineDidBlockSpeakerNotification object:self];
        [[NSNotificationCenter defaultCenter] postNotificationName:SMAudioEngineDidChangePlaybackStateNotification object:self];
        return;
    }
    [[AVAudioSession sharedInstance] setActive:YES error:nil];
    sm_audio_play();
    self.isPlaying = YES;
    self.lastPolledPosition = [self currentTime];
    [self updateNowPlayingInfo];
    [self syncWidgetState];
    [[NSNotificationCenter defaultCenter] postNotificationName:SMAudioEngineDidChangePlaybackStateNotification object:self];
}

- (void)pause {
    sm_audio_pause();
    self.isPlaying = NO;
    [self updateNowPlayingInfo];
    [self syncWidgetState];
    [[NSNotificationCenter defaultCenter] postNotificationName:SMAudioEngineDidChangePlaybackStateNotification object:self];
}

- (void)nextTrack {
    if (self.library.count == 0) return;
    NSInteger nextIdx = 0;
    if (self.shuffleEnabled && self.library.count > 1) {
        do {
            nextIdx = arc4random_uniform((uint32_t)self.library.count);
        } while (nextIdx == self.currentIndex);
    } else {
        nextIdx = self.currentIndex + 1;
        if (nextIdx >= (NSInteger)self.library.count) {
            if (self.repeatMode == SMRepeatModeAll || self.repeatMode == SMRepeatModeOff) {
                nextIdx = 0;
                if (self.repeatMode == SMRepeatModeOff && self.currentIndex == (NSInteger)self.library.count - 1) {
                    [self pause];
                    [self seekToTime:0];
                    return;
                }
            }
        }
    }
    [self playTrackAtIndex:nextIdx];
}

- (void)previousTrack {
    if (self.library.count == 0) return;
    if ([self currentTime] > 3.0) {
        [self seekToTime:0];
        return;
    }
    NSInteger prevIdx = self.currentIndex - 1;
    if (prevIdx < 0) prevIdx = (NSInteger)self.library.count - 1;
    [self playTrackAtIndex:prevIdx];
}

- (void)seekToTime:(NSTimeInterval)seconds {
    NSTimeInterval prev = [self currentTime];
    // Re-listen rule: after listening >= 60s, seeking back >= 60s counts as a new listen session
    if (self.sessionListenedSeconds >= 60.0 && (prev - seconds) >= 60.0) {
        self.sessionListenedSeconds = 0.0;
        self.sessionCountedListen = NO;
    }
    sm_audio_seek(seconds);
    self.lastPolledPosition = seconds;
    [self updateNowPlayingInfo];
}

- (NSTimeInterval)currentTime {
    return sm_audio_get_position();
}

- (NSTimeInterval)duration {
    return self.activeDuration > 0 ? self.activeDuration : self.currentTrack.duration;
}

- (void)updateNowPlayingInfo {
    if (!self.currentTrack) return;
    NSMutableDictionary *info = [NSMutableDictionary dictionary];
    info[MPMediaItemPropertyTitle] = self.currentTrack.title ?: @"Unknown";
    info[MPMediaItemPropertyArtist] = self.currentTrack.artist ?: @"Offline";
    info[MPMediaItemPropertyAlbumTitle] = self.currentTrack.album ?: @"Soniq Music";
    info[MPMediaItemPropertyPlaybackDuration] = @([self duration]);
    info[MPNowPlayingInfoPropertyElapsedPlaybackTime] = @([self currentTime]);
    info[MPNowPlayingInfoPropertyPlaybackRate] = self.isPlaying ? @1.0 : @0.0;
    if (self.currentTrack.artwork) {
        UIImage *art = self.currentTrack.artwork;
        info[MPMediaItemPropertyArtwork] = [[MPMediaItemArtwork alloc] initWithBoundsSize:art.size requestHandler:^UIImage *(CGSize size) {
            return art;
        }];
    }
    [MPNowPlayingInfoCenter defaultCenter].nowPlayingInfo = info;
}

#pragma mark - 10-Band Parametric EQ & Presets

- (void)loadEQPreferences {
    NSUserDefaults *ud = [NSUserDefaults standardUserDefaults];
    [ud registerDefaults:@{
        kSMEQEnabledKey: @YES,
        kSMEQPresetKey: @(SMEQPresetNormal),
        kSMBassBoostKey: @0.0f,
        kSMVolumeBoosterKey: @NO,
        kSMCaffeineKey: @NO,
        kSMBlockSpeakerKey: @NO,
        kSMClassicUIKey: @NO
    }];
    _eqEnabled = [ud boolForKey:kSMEQEnabledKey];
    sm_audio_set_eq_enabled(_eqEnabled);

    _bassBoost = [ud floatForKey:kSMBassBoostKey];
    sm_audio_set_bass_boost(_bassBoost);

    _volumeBoosterEnabled = [ud boolForKey:kSMVolumeBoosterKey];
    sm_audio_set_volume_booster(_volumeBoosterEnabled);

    _caffeineEnabled = [ud boolForKey:kSMCaffeineKey];
    [UIApplication sharedApplication].idleTimerDisabled = _caffeineEnabled;

    _blockInternalSpeaker = [ud boolForKey:kSMBlockSpeakerKey];
    _classicUIEnabled = [ud boolForKey:kSMClassicUIKey];

    NSArray *savedBands = [ud arrayForKey:kSMEQBandsKey];
    if (savedBands.count == SM_EQ_BANDS) {
        for (int i = 0; i < SM_EQ_BANDS; i++) {
            float g = [savedBands[i] floatValue];
            self.bandGains[i] = @(g);
            sm_audio_set_eq_band(i, g);
        }
        _currentPreset = (SMEQPreset)[ud integerForKey:kSMEQPresetKey];
    } else {
        [self applyPreset:(SMEQPreset)[ud integerForKey:kSMEQPresetKey]];
    }
}

- (void)setEqEnabled:(BOOL)eqEnabled {
    _eqEnabled = eqEnabled;
    sm_audio_set_eq_enabled(eqEnabled);
    [[NSUserDefaults standardUserDefaults] setBool:eqEnabled forKey:kSMEQEnabledKey];
}

- (void)setBassBoost:(float)bassBoost {
    _bassBoost = fmaxf(0.0f, fminf(1.0f, bassBoost));
    sm_audio_set_bass_boost(_bassBoost);
    [[NSUserDefaults standardUserDefaults] setFloat:_bassBoost forKey:kSMBassBoostKey];
}

- (void)setVolumeBoosterEnabled:(BOOL)volumeBoosterEnabled {
    _volumeBoosterEnabled = volumeBoosterEnabled;
    sm_audio_set_volume_booster(volumeBoosterEnabled);
    [[NSUserDefaults standardUserDefaults] setBool:volumeBoosterEnabled forKey:kSMVolumeBoosterKey];
}

- (void)setCaffeineEnabled:(BOOL)caffeineEnabled {
    _caffeineEnabled = caffeineEnabled;
    [UIApplication sharedApplication].idleTimerDisabled = caffeineEnabled;
    [[NSUserDefaults standardUserDefaults] setBool:caffeineEnabled forKey:kSMCaffeineKey];
}

- (void)setBlockInternalSpeaker:(BOOL)blockInternalSpeaker {
    _blockInternalSpeaker = blockInternalSpeaker;
    [[NSUserDefaults standardUserDefaults] setBool:blockInternalSpeaker forKey:kSMBlockSpeakerKey];
    if (blockInternalSpeaker && self.isPlaying && [self isOutputtingToInternalSpeaker]) {
        [self pause];
        [[NSNotificationCenter defaultCenter] postNotificationName:SMAudioEngineDidBlockSpeakerNotification object:self];
    }
}

- (void)setClassicUIEnabled:(BOOL)classicUIEnabled {
    _classicUIEnabled = classicUIEnabled;
    [[NSUserDefaults standardUserDefaults] setBool:classicUIEnabled forKey:kSMClassicUIKey];
    [[NSNotificationCenter defaultCenter] postNotificationName:SMAudioEngineDidChangeUIModeNotification object:self];
}

- (float)gainForBand:(NSInteger)band {
    if (band < 0 || band >= SM_EQ_BANDS) return 0.0f;
    return [self.bandGains[band] floatValue];
}

- (void)setGain:(float)gainDB forBand:(NSInteger)band {
    if (band < 0 || band >= SM_EQ_BANDS) return;
    float clamped = fmaxf(-12.0f, fminf(12.0f, gainDB));
    self.bandGains[band] = @(clamped);
    sm_audio_set_eq_band((int)band, clamped);
    _currentPreset = SMEQPresetCustom;
    [[NSUserDefaults standardUserDefaults] setObject:self.bandGains forKey:kSMEQBandsKey];
    [[NSUserDefaults standardUserDefaults] setInteger:SMEQPresetCustom forKey:kSMEQPresetKey];
}

- (void)applyPreset:(SMEQPreset)preset {
    static const float presets[6][10] = {
        { 0,  0,  0,  0,  0,  0,  0,  0,  0,  0}, // Normal
        {-1,  2,  4,  5,  3,  0, -1, -1,  2,  3}, // Pop
        { 4,  3,  2,  0, -2, -1,  2,  4,  5,  5}, // Rock
        { 3,  2,  1,  2, -1, -1,  0,  2,  3,  4}, // Jazz
        { 4,  3,  2,  0,  0,  0, -1,  2,  3,  4}, // Classical
        { 7,  6,  4,  2,  0,  0,  0,  1,  1,  2}  // Bass Boost
    };
    _currentPreset = preset;
    if (preset < SMEQPresetCustom) {
        for (int i = 0; i < SM_EQ_BANDS; i++) {
            float g = presets[preset][i];
            self.bandGains[i] = @(g);
            sm_audio_set_eq_band(i, g);
        }
    }
    [[NSUserDefaults standardUserDefaults] setObject:self.bandGains forKey:kSMEQBandsKey];
    [[NSUserDefaults standardUserDefaults] setInteger:preset forKey:kSMEQPresetKey];
}

#pragma mark - Favorites, Rename, Cover & Widget Sync

- (void)toggleFavoriteForTrack:(SMTrack *)track {
    if (!track.fileURL.path.length) return;
    NSString *stdPath = track.fileURL.path.stringByStandardizingPath;
    NSUserDefaults *ud = [NSUserDefaults standardUserDefaults];
    NSMutableArray *favs = [[ud arrayForKey:kSMFavoritesKey] mutableCopy] ?: [NSMutableArray array];

    if ([favs containsObject:stdPath]) {
        [favs removeObject:stdPath];
        track.isFavorite = NO;
    } else {
        [favs addObject:stdPath];
        track.isFavorite = YES;
    }
    [ud setObject:favs forKey:kSMFavoritesKey];
    [ud synchronize];

    [self syncWidgetState];
    [[NSNotificationCenter defaultCenter] postNotificationName:SMAudioEngineDidUpdateLibraryNotification object:self];
    if (self.currentTrack == track) {
        [[NSNotificationCenter defaultCenter] postNotificationName:SMAudioEngineDidChangePlaybackStateNotification object:self];
    }
}

- (NSArray<SMTrack *> *)favoriteTracks {
    NSMutableArray *res = [NSMutableArray array];
    for (SMTrack *t in self.library) {
        if (t.isFavorite) [res addObject:t];
    }
    return res;
}

- (BOOL)renameTrack:(SMTrack *)track toTitle:(NSString *)newTitle artist:(NSString *)newArtist {
    if (!track || !track.fileURL.path.length) return NO;
    NSString *cleanTitle = [newTitle stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
    if (!cleanTitle.length) return NO;
    NSString *cleanArtist = [newArtist stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
    if (!cleanArtist.length) cleanArtist = track.artist.length ? track.artist : @"Offline Library";

    NSString *oldStd = track.fileURL.path.stringByStandardizingPath;
    NSString *newStd = oldStd;
    NSFileManager *fm = [NSFileManager defaultManager];

    NSURL *docs = [self documentsMusicDirectory];
    NSString *docsStd = docs.path.stringByStandardizingPath;
    if (docsStd.length && [oldStd hasPrefix:[docsStd stringByAppendingString:@"/"]]) {
        NSCharacterSet *bad = [NSCharacterSet characterSetWithCharactersInString:@"/:*?\"<>|\\"];
        NSString *safeName = [[cleanTitle componentsSeparatedByCharactersInSet:bad] componentsJoinedByString:@"_"];
        if (safeName.length) {
            NSString *ext = track.fileURL.pathExtension;
            NSURL *parentDir = [track.fileURL URLByDeletingLastPathComponent];
            NSURL *candidate = [parentDir URLByAppendingPathComponent:(ext.length ? [safeName stringByAppendingPathExtension:ext] : safeName)];
            NSInteger suffix = 2;
            while ([fm fileExistsAtPath:candidate.path] &&
                   ![candidate.path.stringByStandardizingPath isEqualToString:oldStd]) {
                NSString *numbered = [NSString stringWithFormat:@"%@ (%ld)", safeName, (long)suffix];
                candidate = [parentDir URLByAppendingPathComponent:(ext.length ? [numbered stringByAppendingPathExtension:ext] : numbered)];
                suffix++;
            }
            if (![candidate.path.stringByStandardizingPath isEqualToString:oldStd]) {
                NSError *mvErr = nil;
                if ([fm moveItemAtURL:track.fileURL toURL:candidate error:&mvErr]) {
                    NSURL *oldSidecar = [SMTrack sidecarCoverURLForAudioURL:track.fileURL];
                    NSURL *newSidecar = [SMTrack sidecarCoverURLForAudioURL:candidate];
                    if (oldSidecar && newSidecar && [fm fileExistsAtPath:oldSidecar.path]) {
                        [fm removeItemAtURL:newSidecar error:nil];
                        [fm moveItemAtURL:oldSidecar toURL:newSidecar error:nil];
                    }
                    track.fileURL = candidate;
                    newStd = candidate.path.stringByStandardizingPath;
                }
            }
        }
    }

    NSUserDefaults *ud = [NSUserDefaults standardUserDefaults];
    NSMutableDictionary *overrides = [[ud dictionaryForKey:kSMTrackOverridesKey] mutableCopy] ?: [NSMutableDictionary dictionary];
    if (![oldStd isEqualToString:newStd]) {
        [overrides removeObjectForKey:oldStd];
        NSMutableArray *favs = [[ud arrayForKey:kSMFavoritesKey] mutableCopy];
        if (favs) {
            NSUInteger idx = [favs indexOfObject:oldStd];
            if (idx != NSNotFound) {
                favs[idx] = newStd;
                [ud setObject:favs forKey:kSMFavoritesKey];
            }
        }
    }
    overrides[newStd] = @{ @"title": cleanTitle, @"artist": cleanArtist };
    [ud setObject:overrides forKey:kSMTrackOverridesKey];
    [ud synchronize];

    track.title = cleanTitle;
    track.artist = cleanArtist;

    if (self.currentTrack == track) {
        [self updateNowPlayingInfo];
        [[NSNotificationCenter defaultCenter] postNotificationName:SMAudioEngineDidChangeTrackNotification object:self];
    }
    [self syncWidgetState];
    [[NSNotificationCenter defaultCenter] postNotificationName:SMAudioEngineDidUpdateLibraryNotification object:self];
    return YES;
}

- (void)setCoverImage:(UIImage *)image forTrack:(SMTrack *)track {
    if (!track || !track.fileURL.path.length) return;
    NSURL *sidecarURL = [SMTrack sidecarCoverURLForAudioURL:track.fileURL];
    NSFileManager *fm = [NSFileManager defaultManager];

    if (image) {
        CGFloat maxDim = 1000.0;
        CGSize sz = image.size;
        UIImage *scaled = image;
        if (sz.width > maxDim || sz.height > maxDim) {
            CGFloat scale = maxDim / fmax(sz.width, sz.height);
            CGSize target = CGSizeMake(round(sz.width * scale), round(sz.height * scale));
            UIGraphicsBeginImageContextWithOptions(target, NO, 1.0);
            [image drawInRect:CGRectMake(0, 0, target.width, target.height)];
            scaled = UIGraphicsGetImageFromCurrentImageContext() ?: image;
            UIGraphicsEndImageContext();
        }
        NSData *jpg = UIImageJPEGRepresentation(scaled, 0.88);
        if (jpg && sidecarURL) {
            [jpg writeToURL:sidecarURL atomically:YES];
        }
        track.artwork = scaled;
    } else {
        if (sidecarURL) [fm removeItemAtURL:sidecarURL error:nil];
        SMTrack *fresh = [SMTrack trackWithFileURL:track.fileURL];
        track.artwork = fresh.artwork;
    }

    [SMColorExtractor extractPaletteFromImage:track.artwork
                                  fallbackSeed:track.title
                                    completion:^(UIColor *primary, UIColor *secondary, UIColor *deep) {
        track.primaryColor = primary;
        track.secondaryColor = secondary;
        track.deepColor = deep;
        if (self.currentTrack == track) {
            [self updateNowPlayingInfo];
            [[NSNotificationCenter defaultCenter] postNotificationName:SMAudioEngineDidChangeTrackNotification object:self];
        }
        [self syncWidgetState];
        [[NSNotificationCenter defaultCenter] postNotificationName:SMAudioEngineDidUpdateLibraryNotification object:self];
    }];
}

- (BOOL)deleteTracks:(NSArray<SMTrack *> *)tracks {
    if (!tracks.count) return NO;
    NSFileManager *fm = [NSFileManager defaultManager];
    NSUserDefaults *ud = [NSUserDefaults standardUserDefaults];
    NSMutableArray *favs = [[ud arrayForKey:kSMFavoritesKey] mutableCopy] ?: [NSMutableArray array];
    NSMutableDictionary *overrides = [[ud dictionaryForKey:kSMTrackOverridesKey] mutableCopy] ?: [NSMutableDictionary dictionary];
    NSMutableDictionary *counts = [[ud dictionaryForKey:kSMListenCountsKey] mutableCopy] ?: [NSMutableDictionary dictionary];
    NSMutableDictionary *albums = [[ud dictionaryForKey:kSMAlbumsKey] mutableCopy] ?: [NSMutableDictionary dictionary];

    BOOL deletedCurrent = NO;
    for (SMTrack *track in tracks) {
        if (!track.fileURL.path.length) continue;
        NSString *std = track.fileURL.path.stringByStandardizingPath;
        if (self.currentTrack && [self.currentTrack.fileURL.path.stringByStandardizingPath isEqualToString:std]) {
            deletedCurrent = YES;
        }
        [fm removeItemAtURL:track.fileURL error:nil];
        NSURL *sidecar = [SMTrack sidecarCoverURLForAudioURL:track.fileURL];
        if (sidecar) [fm removeItemAtURL:sidecar error:nil];
        [favs removeObject:std];
        [overrides removeObjectForKey:std];
        [counts removeObjectForKey:std];
        for (NSString *albumName in [albums.allKeys copy]) {
            NSMutableArray *list = [albums[albumName] mutableCopy];
            if ([list containsObject:std]) {
                [list removeObject:std];
                albums[albumName] = list;
            }
        }
        [self.library removeObject:track];
    }

    [ud setObject:favs forKey:kSMFavoritesKey];
    [ud setObject:overrides forKey:kSMTrackOverridesKey];
    [ud setObject:counts forKey:kSMListenCountsKey];
    [ud setObject:albums forKey:kSMAlbumsKey];
    [ud synchronize];

    if (deletedCurrent) {
        [self pause];
        self.currentTrack = nil;
        self.currentIndex = -1;
        if (self.library.count > 0) {
            [self playTrackAtIndex:0];
        } else {
            [[NSNotificationCenter defaultCenter] postNotificationName:SMAudioEngineDidChangeTrackNotification object:self];
        }
    } else if (self.currentTrack) {
        self.currentIndex = [self.library indexOfObject:self.currentTrack];
    }

    [self syncWidgetState];
    [[NSNotificationCenter defaultCenter] postNotificationName:SMAudioEngineDidUpdateLibraryNotification object:self];
    return YES;
}

#pragma mark - Albums

- (NSArray<NSString *> *)albumNames {
    NSDictionary *albums = [[NSUserDefaults standardUserDefaults] dictionaryForKey:kSMAlbumsKey];
    if (!albums.count) return @[];
    return [albums.allKeys sortedArrayUsingSelector:@selector(localizedCaseInsensitiveCompare:)];
}

- (BOOL)createAlbumNamed:(NSString *)name {
    NSString *clean = [name stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
    if (!clean.length) return NO;
    NSUserDefaults *ud = [NSUserDefaults standardUserDefaults];
    NSMutableDictionary *albums = [[ud dictionaryForKey:kSMAlbumsKey] mutableCopy] ?: [NSMutableDictionary dictionary];
    if (!albums[clean]) {
        albums[clean] = @[];
        [ud setObject:albums forKey:kSMAlbumsKey];
        [ud synchronize];
        [[NSNotificationCenter defaultCenter] postNotificationName:SMAudioEngineDidUpdateLibraryNotification object:self];
    }
    return YES;
}

- (void)deleteAlbumNamed:(NSString *)name {
    if (!name.length) return;
    NSUserDefaults *ud = [NSUserDefaults standardUserDefaults];
    NSMutableDictionary *albums = [[ud dictionaryForKey:kSMAlbumsKey] mutableCopy];
    if (albums[name]) {
        [albums removeObjectForKey:name];
        [ud setObject:albums forKey:kSMAlbumsKey];
        [ud synchronize];
        [[NSNotificationCenter defaultCenter] postNotificationName:SMAudioEngineDidUpdateLibraryNotification object:self];
    }
}

- (void)addTrack:(SMTrack *)track toAlbum:(NSString *)albumName {
    if (!track.fileURL.path.length || !albumName.length) return;
    NSString *std = track.fileURL.path.stringByStandardizingPath;
    NSUserDefaults *ud = [NSUserDefaults standardUserDefaults];
    NSMutableDictionary *albums = [[ud dictionaryForKey:kSMAlbumsKey] mutableCopy] ?: [NSMutableDictionary dictionary];
    NSMutableArray *list = [albums[albumName] mutableCopy] ?: [NSMutableArray array];
    if (![list containsObject:std]) {
        [list addObject:std];
        albums[albumName] = list;
        [ud setObject:albums forKey:kSMAlbumsKey];
        [ud synchronize];
        [[NSNotificationCenter defaultCenter] postNotificationName:SMAudioEngineDidUpdateLibraryNotification object:self];
    }
}

- (void)removeTrack:(SMTrack *)track fromAlbum:(NSString *)albumName {
    if (!track.fileURL.path.length || !albumName.length) return;
    NSString *std = track.fileURL.path.stringByStandardizingPath;
    NSUserDefaults *ud = [NSUserDefaults standardUserDefaults];
    NSMutableDictionary *albums = [[ud dictionaryForKey:kSMAlbumsKey] mutableCopy];
    NSMutableArray *list = [albums[albumName] mutableCopy];
    if (list && [list containsObject:std]) {
        [list removeObject:std];
        albums[albumName] = list;
        [ud setObject:albums forKey:kSMAlbumsKey];
        [ud synchronize];
        [[NSNotificationCenter defaultCenter] postNotificationName:SMAudioEngineDidUpdateLibraryNotification object:self];
    }
}

- (NSArray<SMTrack *> *)tracksInAlbum:(NSString *)albumName {
    if (!albumName.length) return @[];
    NSDictionary *albums = [[NSUserDefaults standardUserDefaults] dictionaryForKey:kSMAlbumsKey];
    NSArray<NSString *> *paths = albums[albumName];
    if (!paths.count) return @[];
    NSSet *pathSet = [NSSet setWithArray:paths];
    NSMutableArray<SMTrack *> *res = [NSMutableArray array];
    for (SMTrack *t in self.library) {
        if ([pathSet containsObject:t.fileURL.path.stringByStandardizingPath]) {
            [res addObject:t];
        }
    }
    return res;
}

- (UIImage *)coverImageForAlbum:(NSString *)albumName {
    for (SMTrack *t in [self tracksInAlbum:albumName]) {
        if (t.artwork) return t.artwork;
    }
    return nil;
}

- (NSString *)hexStringForColor:(UIColor *)color {
    if (!color) return @"#FF2D55";
    CGFloat r = 1, g = 0.18, b = 0.33, a = 1;
    [color getRed:&r green:&g blue:&b alpha:&a];
    return [NSString stringWithFormat:@"#%02X%02X%02X",
            (int)round(fmax(0, fmin(1, r)) * 255.0),
            (int)round(fmax(0, fmin(1, g)) * 255.0),
            (int)round(fmax(0, fmin(1, b)) * 255.0)];
}

- (NSData *)widgetThumbnailDataForImage:(UIImage *)img {
    if (!img) return nil;
    CGSize target = CGSizeMake(160, 160);
    UIGraphicsBeginImageContextWithOptions(target, YES, 1.0);
    [img drawInRect:CGRectMake(0, 0, target.width, target.height)];
    UIImage *thumb = UIGraphicsGetImageFromCurrentImageContext();
    UIGraphicsEndImageContext();
    return thumb ? UIImageJPEGRepresentation(thumb, 0.78) : nil;
}

- (void)syncWidgetState {
    NSMutableArray<NSURL *> *dirs = [NSMutableArray array];
    NSURL *groupURL = [[NSFileManager defaultManager] containerURLForSecurityApplicationGroupIdentifier:@"group.com.zeroahmed.soniqmusic"];
    if (groupURL) [dirs addObject:groupURL];
    [dirs addObject:[NSURL fileURLWithPath:@"/var/mobile/Media/.soniqmusic_widget" isDirectory:YES]];

    SMTrack *cur = self.currentTrack;
    NSArray<SMTrack *> *favs = [self favoriteTracks];
    if (favs.count == 0 && self.library.count > 0) {
        NSInteger cap = MIN(5, (NSInteger)self.library.count);
        favs = [self.library subarrayWithRange:NSMakeRange(0, cap)];
    } else if (favs.count > 5) {
        favs = [favs subarrayWithRange:NSMakeRange(0, 5)];
    }

    NSMutableDictionary *state = [NSMutableDictionary dictionary];
    state[@"updatedAt"] = @([[NSDate date] timeIntervalSince1970]);
    state[@"isPlaying"] = @(self.isPlaying);
    state[@"trackCount"] = @(self.library.count);

    NSMutableDictionary<NSString *, NSData *> *thumbs = [NSMutableDictionary dictionary];
    if (cur) {
        NSMutableDictionary *cDict = [@{
            @"title": cur.title ?: @"Unknown",
            @"artist": cur.artist ?: @"Offline",
            @"format": cur.formatBadge ?: @"AUDIO",
            @"path": cur.fileURL.path ?: @"",
            @"color": [self hexStringForColor:cur.primaryColor]
        } mutableCopy];
        NSData *thumb = [self widgetThumbnailDataForImage:cur.artwork];
        if (thumb) {
            cDict[@"coverFile"] = @"current.jpg";
            thumbs[@"current.jpg"] = thumb;
        }
        state[@"current"] = cDict;
    }

    NSMutableArray *favArr = [NSMutableArray array];
    for (NSInteger i = 0; i < (NSInteger)favs.count; i++) {
        SMTrack *ft = favs[i];
        NSMutableDictionary *fd = [@{
            @"title": ft.title ?: @"Unknown",
            @"artist": ft.artist ?: @"Offline",
            @"format": ft.formatBadge ?: @"AUDIO",
            @"path": ft.fileURL.path ?: @"",
            @"isFavorite": @(ft.isFavorite),
            @"color": [self hexStringForColor:ft.primaryColor]
        } mutableCopy];
        NSData *thumb = [self widgetThumbnailDataForImage:ft.artwork];
        if (thumb) {
            NSString *fname = [NSString stringWithFormat:@"fav_%ld.jpg", (long)i];
            fd[@"coverFile"] = fname;
            thumbs[fname] = thumb;
        }
        [favArr addObject:fd];
    }
    state[@"favorites"] = favArr;

    NSData *jsonData = [NSJSONSerialization dataWithJSONObject:state options:0 error:nil];
    if (!jsonData) return;

    NSFileManager *fm = [NSFileManager defaultManager];
    for (NSURL *dir in dirs) {
        [fm createDirectoryAtURL:dir withIntermediateDirectories:YES attributes:nil error:nil];
        [jsonData writeToURL:[dir URLByAppendingPathComponent:@"state.json"] atomically:YES];
        [thumbs enumerateKeysAndObjectsUsingBlock:^(NSString *name, NSData *data, BOOL *stop) {
            [data writeToURL:[dir URLByAppendingPathComponent:name] atomically:YES];
        }];
    }

    if (@available(iOS 14.0, *)) {
        static dispatch_once_t once;
        dispatch_once(&once, ^{
            NSString *dylibPath = [[NSBundle mainBundle] pathForResource:@"SMWidgetBridge" ofType:@"dylib"];
            if (dylibPath) {
                dlopen(dylibPath.UTF8String, RTLD_NOW);
            }
        });
        Class bridge = NSClassFromString(@"SMWidgetBridge");
        if (bridge && [bridge respondsToSelector:@selector(reloadAll)]) {
            [bridge reloadAll];
        }
    }
}

@end
