#import "SMTrack.h"
#import "SMColorExtractor.h"
#import <AVFoundation/AVFoundation.h>

@implementation SMTrack

+ (BOOL)isSupportedAudioExtension:(NSString *)ext {
    if (!ext.length) return NO;
    static NSSet *supported = nil;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        supported = [NSSet setWithArray:@[
            @"mp3", @"flac", @"wav", @"ogg", @"oga",
            @"m4a", @"aac", @"alac", @"aiff", @"aif", @"caf"
        ]];
    });
    return [supported containsObject:ext.lowercaseString];
}

+ (NSURL *)sidecarCoverURLForAudioURL:(NSURL *)audioURL {
    if (!audioURL.path.length) return nil;
    NSURL *appSup = [[NSFileManager defaultManager] URLsForDirectory:NSApplicationSupportDirectory inDomains:NSUserDomainMask].firstObject;
    NSURL *coversDir = [[appSup URLByAppendingPathComponent:@"SoniqMusic" isDirectory:YES] URLByAppendingPathComponent:@"Covers" isDirectory:YES];
    [[NSFileManager defaultManager] createDirectoryAtURL:coversDir withIntermediateDirectories:YES attributes:nil error:nil];

    NSString *std = audioURL.path.stringByStandardizingPath;
    // Simple deterministic FNV-1a 64-bit hash of standardized path + safe basename
    uint64_t h = 14695981039346656037ULL;
    const char *utf8 = std.UTF8String;
    if (utf8) {
        for (const unsigned char *p = (const unsigned char *)utf8; *p; p++) {
            h ^= (uint64_t)(*p);
            h *= 1099511628211ULL;
        }
    }
    NSString *name = [NSString stringWithFormat:@"%016llx.jpg", (unsigned long long)h];
    return [coversDir URLByAppendingPathComponent:name];
}

+ (instancetype)trackWithFileURL:(NSURL *)url {
    SMTrack *track = [[SMTrack alloc] init];
    track.fileURL = url;

    NSString *ext = url.pathExtension.uppercaseString;
    track.formatBadge = ext.length ? ext : @"AUDIO";

    NSString *baseName = [[url lastPathComponent] stringByDeletingPathExtension];
    if ([baseName containsString:@" - "]) {
        NSArray *parts = [baseName componentsSeparatedByString:@" - "];
        track.artist = [parts.firstObject stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceCharacterSet]];
        track.title = [[parts subarrayWithRange:NSMakeRange(1, parts.count - 1)] componentsJoinedByString:@" - "];
    } else {
        track.title = baseName ?: @"Unknown Track";
        track.artist = @"Offline Library";
    }
    track.album = @"Local Music";

    AVURLAsset *asset = [AVURLAsset URLAssetWithURL:url options:nil];
    if (asset) {
        double secs = CMTimeGetSeconds(asset.duration);
        if (!isnan(secs) && secs > 0) {
            track.duration = secs;
        }
        for (AVMetadataItem *item in asset.commonMetadata) {
            NSString *key = item.commonKey;
            if ([key isEqualToString:AVMetadataCommonKeyTitle] && item.stringValue.length) {
                track.title = item.stringValue;
            } else if ([key isEqualToString:AVMetadataCommonKeyArtist] && item.stringValue.length) {
                track.artist = item.stringValue;
            } else if ([key isEqualToString:AVMetadataCommonKeyAlbumName] && item.stringValue.length) {
                track.album = item.stringValue;
            } else if ([key isEqualToString:AVMetadataCommonKeyArtwork] && item.dataValue) {
                UIImage *img = [UIImage imageWithData:item.dataValue];
                if (img) track.artwork = img;
            }
        }
    }

    NSURL *sidecarURL = [self sidecarCoverURLForAudioURL:url];
    if (sidecarURL && [[NSFileManager defaultManager] fileExistsAtPath:sidecarURL.path]) {
        UIImage *sidecarImg = [UIImage imageWithContentsOfFile:sidecarURL.path];
        if (sidecarImg) track.artwork = sidecarImg;
    }

    [self applySavedOverridesAndFavoriteToTrack:track];

    [SMColorExtractor extractPaletteFromImage:track.artwork
                                  fallbackSeed:track.title
                                    completion:^(UIColor *primary, UIColor *secondary, UIColor *deep) {
        track.primaryColor = primary;
        track.secondaryColor = secondary;
        track.deepColor = deep;
    }];

    return track;
}

+ (void)applySavedOverridesAndFavoriteToTrack:(SMTrack *)track {
    if (!track.fileURL.path.length) return;
    NSString *stdPath = track.fileURL.path.stringByStandardizingPath;
    NSUserDefaults *ud = [NSUserDefaults standardUserDefaults];

    NSDictionary *overrides = [ud dictionaryForKey:@"SoniqMusicTrackOverrides"];
    NSDictionary *meta = overrides[stdPath];
    if ([meta isKindOfClass:[NSDictionary class]]) {
        NSString *t = meta[@"title"];
        NSString *a = meta[@"artist"];
        if (t.length) track.title = t;
        if (a.length) track.artist = a;
    }

    NSArray *favs = [ud arrayForKey:@"SoniqMusicFavoritePaths"];
    track.isFavorite = [favs containsObject:stdPath];

    NSDictionary *counts = [ud dictionaryForKey:@"SoniqMusicListenCounts"];
    NSNumber *c = counts[stdPath];
    track.listenCount = [c isKindOfClass:[NSNumber class]] ? c.integerValue : 0;
}

@end
