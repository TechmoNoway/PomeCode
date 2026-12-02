#import <AppKit/AppKit.h>
#import <dlfcn.h>
#include <malloc/malloc.h>
#import <signal.h>

@interface NSObject (PomeSimulator)
+ (instancetype)sharedServiceContextForDeveloperDir:(NSString *)directory error:(NSError **)error;
- (id)defaultDeviceSetWithError:(NSError **)error;
- (NSDictionary *)devicesByUDID;
- (instancetype)initWithDevice:(id)device error:(NSError **)error;
- (void)sendWithMessage:(void *)message
           freeWhenDone:(BOOL)freeWhenDone
        completionQueue:(dispatch_queue_t)queue
             completion:(void (^)(NSError *))completion;
@end

typedef void *(*TouchMessage)(CGPoint *, CGPoint *, uint32_t, NSEventType, NSSize, uint32_t);
typedef void *(*KeyMessage)(uint32_t, uint32_t);

#pragma pack(push, 1)
typedef struct {
    uint8_t header[0x18];
    uint32_t mask;
} IndigoTouchPayload;

typedef struct {
    uint8_t machHeader[0x18];
    uint32_t payloadSize;
    uint8_t eventType;
    uint8_t reserved[3];
    uint8_t payload[];
} IndigoTouchMessage;
#pragma pack(pop)

@interface PomeSimulatorHID : NSObject
@property(nonatomic, strong) id client;
@property(nonatomic) TouchMessage makeTouch;
@property(nonatomic) KeyMessage makeKey;
- (instancetype)initWithDeveloperDirectory:(NSString *)directory udid:(NSUUID *)udid;
- (BOOL)touchAt:(CGPoint)point type:(NSEventType)type;
- (BOOL)key:(uint32_t)key operation:(uint32_t)operation;
@end

@implementation PomeSimulatorHID
- (instancetype)initWithDeveloperDirectory:(NSString *)directory udid:(NSUUID *)udid {
    self = [super init];
    if (!self) return nil;
    const char *framework = "/Library/Developer/PrivateFrameworks/CoreSimulator.framework/CoreSimulator";
    NSString *kit = [directory stringByAppendingPathComponent:
        @"Library/PrivateFrameworks/SimulatorKit.framework/SimulatorKit"];
    if (!dlopen(framework, RTLD_NOW | RTLD_GLOBAL)) {
        fprintf(stderr, "Could not load CoreSimulator: %s\n", dlerror());
        return nil;
    }
    void *handle = dlopen(kit.fileSystemRepresentation, RTLD_NOW | RTLD_LOCAL);
    if (!handle) {
        fprintf(stderr, "Could not load SimulatorKit: %s\n", dlerror());
        return nil;
    }
    _makeTouch = (TouchMessage)dlsym(handle, "IndigoHIDMessageForMouseNSEvent");
    _makeKey = (KeyMessage)dlsym(handle, "IndigoHIDMessageForKeyboardArbitrary");
    Class service = NSClassFromString(@"SimServiceContext");
    Class hid = NSClassFromString(@"_TtC12SimulatorKit24SimDeviceLegacyHIDClient");
    if (!_makeTouch || !_makeKey || !hid ||
        ![service respondsToSelector:@selector(sharedServiceContextForDeveloperDir:error:)] ||
        ![hid instancesRespondToSelector:@selector(initWithDevice:error:)] ||
        ![hid instancesRespondToSelector:@selector(sendWithMessage:freeWhenDone:completionQueue:completion:)]) {
        fprintf(stderr, "This Xcode does not expose the expected Simulator input API.\n");
        return nil;
    }

    NSError *error = nil;
    id context = [service sharedServiceContextForDeveloperDir:directory error:&error];
    id devices = [context defaultDeviceSetWithError:&error];
    id device = [devices devicesByUDID][udid];
    if (!device) {
        fprintf(stderr, "Could not find the selected iPhone: %s\n", error.localizedDescription.UTF8String ?: "unknown UDID");
        return nil;
    }
    _client = [[hid alloc] initWithDevice:device error:&error];
    if (!_client) {
        fprintf(stderr, "Could not connect Simulator input: %s\n", error.localizedDescription.UTF8String ?: "unknown error");
        return nil;
    }
    return self;
}

- (BOOL)touchAt:(CGPoint)point type:(NSEventType)type {
    BOOL moving = type == NSEventTypeLeftMouseDragged;
    CGPoint delta = CGPointZero;
    IndigoTouchMessage *message = self.makeTouch(&point, moving ? NULL : &delta, 0x32,
        moving ? NSEventTypeLeftMouseDown : type, NSMakeSize(1, 1), 0);
    if (!message) return NO;
    if (moving) {
        // Xcode 26.3 returns no packet for leftMouseDragged. Build a
        // single-finger contact and mark its position as the field that changed.
        const size_t size = malloc_size(message);
        if (size < sizeof(*message) || message->eventType != 2 ||
            message->payloadSize != 0xa0 || size < sizeof(*message) + 2 * message->payloadSize) {
            free(message);
            return NO;
        }
        IndigoTouchPayload *primary = (IndigoTouchPayload *)message->payload;
        IndigoTouchPayload *companion = (IndigoTouchPayload *)(message->payload + message->payloadSize);
        primary->mask = 4;
        companion->mask = 4;
    }
    [self.client sendWithMessage:message freeWhenDone:YES completionQueue:nil completion:nil];
    return YES;
}

- (BOOL)key:(uint32_t)key operation:(uint32_t)operation {
    void *message = self.makeKey(key, operation);
    if (!message) return NO;
    [self.client sendWithMessage:message freeWhenDone:YES completionQueue:nil completion:nil];
    return YES;
}
@end

static uint32_t editKey(NSString *key) {
    NSDictionary *keys = @{
        @"backspace": @42, @"delete": @76, @"enter": @40, @"tab": @43,
        @"escape": @41, @"left": @80, @"right": @79, @"up": @82, @"down": @81
    };
    return [keys[key] unsignedIntValue];
}

static void pressKey(PomeSimulatorHID *hid, uint32_t key, BOOL shift) {
    if (shift) [hid key:225 operation:1]; // Left Shift
    [hid key:key operation:1];
    [NSThread sleepForTimeInterval:0.025];
    [hid key:key operation:2];
    if (shift) [hid key:225 operation:2];
}

static void enterText(PomeSimulatorHID *hid, NSString *text) {
    const char *plain = "abcdefghijklmnopqrstuvwxyz1234567890-=[]\\;'\x60,./ ";
    const char *shifted = "ABCDEFGHIJKLMNOPQRSTUVWXYZ!@#$%^&*()_+{}|:\"~<>?";
    const uint32_t keys[] = {
        4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15, 16, 17, 18, 19, 20,
        21, 22, 23, 24, 25, 26, 27, 28, 29, 30, 31, 32, 33, 34, 35, 36,
        37, 38, 39, 45, 46, 47, 48, 49, 51, 52, 53, 54, 55, 56, 44
    };
    if (text.length > 256) return;
    for (NSUInteger i = 0; i < text.length; i++) {
        unichar character = [text characterAtIndex:i];
        if (character < 32 || character > 126) continue;
        const char *position = strchr(plain, character);
        if (position) {
            pressKey(hid, keys[position - plain], NO);
            continue;
        }
        position = strchr(shifted, character);
        if (position) pressKey(hid, keys[position - shifted], YES);
    }
}

static void status(NSString *directory, NSString *message) {
    [message writeToFile:[directory stringByAppendingPathComponent:@"input-status.txt"]
              atomically:YES encoding:NSUTF8StringEncoding error:nil];
}

static NSDictionary *readEvent(const char *line, size_t length) {
    NSData *data = [NSData dataWithBytes:line length:length];
    id value = [NSJSONSerialization JSONObjectWithData:data options:0 error:nil];
    return [value isKindOfClass:NSDictionary.class] ? value : nil;
}

static volatile sig_atomic_t stopped;

static void stopInput(int signalNumber) {
    stopped = 1;
}

int main(int argc, const char *argv[]) {
    @autoreleasepool {
        if (argc != 4) return 2;
        struct sigaction stop = { .sa_handler = stopInput };
        sigemptyset(&stop.sa_mask);
        sigaction(SIGTERM, &stop, NULL);
        sigaction(SIGHUP, &stop, NULL);
        sigaction(SIGINT, &stop, NULL);
        NSString *directory = @(argv[1]);
        NSUUID *device = [[NSUUID alloc] initWithUUIDString:@(argv[2])];
        PomeSimulatorHID *hid = [[PomeSimulatorHID alloc] initWithDeveloperDirectory:@(argv[3]) udid:device];
        if (!hid) {
            status(directory, @"Could not connect to the selected iPhone with this Xcode.");
            return 1;
        }
        status(directory, @"Input ready");

        char line[4098];
        BOOL touching = NO;
        CGPoint last = CGPointZero;
        NSTimeInterval pressed = 0;
        while (!stopped && fgets(line, sizeof(line), stdin)) {
            @autoreleasepool {
                size_t length = strlen(line);
                if (length == 0 || line[length - 1] != '\n') break;
                NSDictionary *event = readEvent(line, length);
                NSString *type = event[@"type"];
                if (![type isKindOfClass:NSString.class]) continue;

                if ([type isEqualToString:@"align"]) {
                    NSString *request = [directory stringByAppendingPathComponent:@"reference-request"];
                    [@"" writeToFile:request atomically:YES encoding:NSUTF8StringEncoding error:nil];
                    continue;
                }
                if ([type isEqualToString:@"key"]) {
                    NSString *key = event[@"key"];
                    uint32_t code = [key isKindOfClass:NSString.class] ? editKey(key) : 0;
                    if (code != 0) pressKey(hid, code, NO);
                    continue;
                }
                if ([type isEqualToString:@"text"]) {
                    NSString *text = event[@"text"];
                    if ([text isKindOfClass:NSString.class]) enterText(hid, text);
                    continue;
                }

                NSNumber *x = event[@"x"];
                NSNumber *y = event[@"y"];
                BOOL hasPoint = [x isKindOfClass:NSNumber.class] && [y isKindOfClass:NSNumber.class] &&
                    x.doubleValue >= 0 && x.doubleValue <= 1 && y.doubleValue >= 0 && y.doubleValue <= 1;
                CGPoint point = hasPoint ? CGPointMake(x.doubleValue, y.doubleValue) : last;
                if ([type isEqualToString:@"press"] && hasPoint && !touching) {
                    touching = [hid touchAt:point type:NSEventTypeLeftMouseDown];
                    pressed = NSProcessInfo.processInfo.systemUptime;
                    last = point;
                } else if ([type isEqualToString:@"move"] && hasPoint && touching) {
                    [hid touchAt:point type:NSEventTypeLeftMouseDragged];
                    last = point;
                } else if ([type isEqualToString:@"release"] && touching) {
                    // Let the simulated digitizer see a short press before its release.
                    NSTimeInterval remaining = 0.032 - (NSProcessInfo.processInfo.systemUptime - pressed);
                    if (remaining > 0) [NSThread sleepForTimeInterval:remaining];
                    [hid touchAt:point type:NSEventTypeLeftMouseUp];
                    touching = NO;
                }
            }
        }
        if (touching) [hid touchAt:last type:NSEventTypeLeftMouseUp];
        return 0;
    }
}
