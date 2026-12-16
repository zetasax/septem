// SeptemMedia: legge "In riproduzione" di macOS (qualsiasi app: Spotify, Apple Music, YouTube nel browser…)
// e invia i comandi play/pausa/avanti/indietro.
// Da macOS 15.4 il framework MediaRemote risponde solo a programmi di sistema autorizzati:
// questa libreria viene quindi caricata da /usr/bin/perl (vedi septem-media.pl), che lo è.
// Nessun permesso, nessuna password. Scrive una riga JSON su stdout a ogni cambiamento.

#import <Foundation/Foundation.h>
#include <dlfcn.h>
#include <unistd.h>

typedef void (*MRGetInfo)(dispatch_queue_t, void (^)(CFDictionaryRef));
typedef void (*MRRegister)(dispatch_queue_t);
typedef void (*MRIsPlaying)(dispatch_queue_t, void (^)(Boolean));
typedef void (*MRGetClient)(dispatch_queue_t, void (^)(id));
typedef CFStringRef (*MRClientBundle)(id);
typedef Boolean (*MRSend)(int, CFDictionaryRef);
typedef void (*MRSetElapsed)(double);

static MRGetInfo getInfo;
static MRRegister registerNotes;
static MRIsPlaying isPlaying;
static MRGetClient getClient;
static MRClientBundle clientBundle;
static MRClientBundle clientParentBundle;
static MRSend sendCommand;
static MRSetElapsed setElapsed;

static BOOL load(void) {
    void *mr = dlopen("/System/Library/PrivateFrameworks/MediaRemote.framework/MediaRemote", RTLD_NOW);
    if (!mr) return NO;
    getInfo = (MRGetInfo)dlsym(mr, "MRMediaRemoteGetNowPlayingInfo");
    registerNotes = (MRRegister)dlsym(mr, "MRMediaRemoteRegisterForNowPlayingNotifications");
    isPlaying = (MRIsPlaying)dlsym(mr, "MRMediaRemoteGetNowPlayingApplicationIsPlaying");
    getClient = (MRGetClient)dlsym(mr, "MRMediaRemoteGetNowPlayingClient");
    clientBundle = (MRClientBundle)dlsym(mr, "MRNowPlayingClientGetBundleIdentifier");
    clientParentBundle = (MRClientBundle)dlsym(mr, "MRNowPlayingClientGetParentAppBundleIdentifier");
    sendCommand = (MRSend)dlsym(mr, "MRMediaRemoteSendCommand");
    setElapsed = (MRSetElapsed)dlsym(mr, "MRMediaRemoteSetElapsedTime");
    return getInfo && registerNotes && sendCommand;
}

static void writeLine(NSDictionary *d) {
    NSData *json = [NSJSONSerialization dataWithJSONObject:d options:0 error:nil];
    if (!json) return;
    fwrite(json.bytes, 1, json.length, stdout);
    fputc('\n', stdout);
    fflush(stdout);
}

static NSUInteger lastArtworkHash = 0;
static BOOL pending = NO;

static void emit(void) {
    pending = NO;
    dispatch_queue_t q = dispatch_get_main_queue();
    getInfo(q, ^(CFDictionaryRef raw) {
        NSDictionary *info = (__bridge NSDictionary *)raw;
        void (^finish)(BOOL, NSString *) = ^(BOOL playing, NSString *bundle) {
            NSMutableDictionary *out = [NSMutableDictionary dictionary];
            out[@"playing"] = @(playing);
            out[@"bundle"] = bundle ?: @"";
            out[@"title"] = info[@"kMRMediaRemoteNowPlayingInfoTitle"] ?: @"";
            out[@"artist"] = info[@"kMRMediaRemoteNowPlayingInfoArtist"] ?: @"";
            out[@"album"] = info[@"kMRMediaRemoteNowPlayingInfoAlbum"] ?: @"";
            out[@"duration"] = info[@"kMRMediaRemoteNowPlayingInfoDuration"] ?: @0;
            out[@"elapsed"] = info[@"kMRMediaRemoteNowPlayingInfoElapsedTime"] ?: @0;
            out[@"rate"] = info[@"kMRMediaRemoteNowPlayingInfoPlaybackRate"] ?: @0;
            NSDate *ts = info[@"kMRMediaRemoteNowPlayingInfoTimestamp"];
            out[@"timestamp"] = @(ts ? ts.timeIntervalSince1970 : [NSDate date].timeIntervalSince1970);
            NSData *art = info[@"kMRMediaRemoteNowPlayingInfoArtworkData"];
            NSUInteger h = art ? (art.length ^ [art subdataWithRange:NSMakeRange(0, MIN((NSUInteger)256, art.length))].hash) : 0;
            if (h != lastArtworkHash) {                       // la copertina viaggia solo quando cambia
                lastArtworkHash = h;
                out[@"artwork"] = art ? [art base64EncodedStringWithOptions:0] : @"";
            }
            writeLine(out);
        };
        if (!isPlaying) { finish([info[@"kMRMediaRemoteNowPlayingInfoPlaybackRate"] doubleValue] > 0, nil); return; }
        isPlaying(q, ^(Boolean playing) {
            if (!getClient || !clientBundle) { finish(playing, nil); return; }
            getClient(q, ^(id client) {
                NSString *b = nil;
                if (client) {
                    if (clientParentBundle) b = (__bridge NSString *)clientParentBundle(client);
                    if (!b.length) b = (__bridge NSString *)clientBundle(client);
                }
                finish(playing, b);
            });
        });
    });
}

static void schedule(void) {
    if (pending) return;
    pending = YES;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.12 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{ emit(); });
}

// Chiamata da perl: resta in ascolto per sempre (finché Septem è aperto).
void septem_stream(void *a, void *b) {
    @autoreleasepool {
        if (!load()) { writeLine(@{@"error": @"MediaRemote non disponibile"}); exit(1); }
        registerNotes(dispatch_get_main_queue());
        NSArray *names = @[@"kMRMediaRemoteNowPlayingInfoDidChangeNotification",
                           @"kMRMediaRemoteNowPlayingApplicationIsPlayingDidChangeNotification",
                           @"kMRMediaRemoteNowPlayingApplicationDidChangeNotification",
                           @"kMRMediaRemoteNowPlayingPlaybackQueueChangedNotification"];
        for (NSString *n in names) {
            [[NSNotificationCenter defaultCenter] addObserverForName:n object:nil queue:nil usingBlock:^(NSNotification *note) { schedule(); }];
        }
        emit();
        // se Septem si chiude, ci chiudiamo anche noi
        dispatch_source_t t = dispatch_source_create(DISPATCH_SOURCE_TYPE_TIMER, 0, 0, dispatch_get_main_queue());
        dispatch_source_set_timer(t, dispatch_time(DISPATCH_TIME_NOW, 5 * NSEC_PER_SEC), 5 * NSEC_PER_SEC, 2 * NSEC_PER_SEC);
        dispatch_source_set_event_handler(t, ^{ if (getppid() == 1) exit(0); });
        dispatch_resume(t);
        CFRunLoopRun();
    }
}

// Chiamata da perl: SEPTEM_CMD = play | pause | toggle | next | previous | seek (SEPTEM_ARG = secondi)
void septem_send(void *a, void *b) {
    @autoreleasepool {
        if (!load()) exit(1);
        const char *c = getenv("SEPTEM_CMD");
        NSString *cmd = c ? [NSString stringWithUTF8String:c] : @"toggle";
        if ([cmd isEqualToString:@"seek"]) {
            const char *v = getenv("SEPTEM_ARG");
            if (setElapsed && v) setElapsed(atof(v));
        } else {
            int code = 2;
            if ([cmd isEqualToString:@"play"]) code = 0;
            else if ([cmd isEqualToString:@"pause"]) code = 1;
            else if ([cmd isEqualToString:@"next"]) code = 4;
            else if ([cmd isEqualToString:@"previous"]) code = 5;
            sendCommand(code, NULL);
        }
        // lascia il tempo al comando di partire
        [[NSRunLoop mainRunLoop] runUntilDate:[NSDate dateWithTimeIntervalSinceNow:0.15]];
        exit(0);
    }
}
