#import "Display.h"
#import <IOKit/IOKitLib.h>
#import <IOKit/IOMessage.h>
#import <IOKit/pwr_mgt/IOPM.h>
#include <dlfcn.h>
#include <signal.h>

Displays SelectDisplays(const DisplayInfo *info, size_t count) {
    Displays state = {0};
    for (size_t i = 0; i < count; i++) {
        DisplayInfo d = info[i];
        if (!d.display) continue;
        if (d.builtin) {
            if (state.panel) return (Displays){0}; // Ambiguous. Never guess which panel to change.
            state.panel = d.display;
            state.online = d.online;
        } else if (d.online && !d.mirrors && d.vendor && d.model) {
            if (d.active && !d.asleep) state.external = MonitorReady;
            else if (d.asleep && !state.external) state.external = MonitorAsleep;
        }
    }
    return state;
}

static const int signals[] = {SIGINT, SIGTERM, SIGHUP};
enum { signalCount = sizeof(signals) / sizeof(signals[0]) };

@implementation MacDisplay {
    CGError (*_listAll)(uint32_t, CGDirectDisplayID *, uint32_t *);
    CGError (*_setEnabled)(CGDisplayConfigRef, CGDirectDisplayID, bool);
    io_service_t _root;
    IONotificationPortRef _port;
    io_object_t _token;
    BOOL _watchingDisplays, _pendingChange, _waiting;
    dispatch_source_t _signals[signalCount];
}

@synthesize interrupted = _interrupted, sawClose = _sawClose;

- (instancetype)init {
    self = [super init];
    if (!self) return nil;
    _root = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("IOPMrootDomain"));
    // The public display list omits disconnected panels. Keep SkyLight loaded
    // for the lifetime of this one-shot process.
    void *sky = dlopen("/System/Library/PrivateFrameworks/SkyLight.framework/SkyLight", RTLD_LAZY);
    if (sky) {
        _listAll = dlsym(sky, "CGSGetDisplayList") ?: dlsym(sky, "SLSGetDisplayList");
        _setEnabled = dlsym(sky, "CGSConfigureDisplayEnabled") ?: dlsym(sky, "SLSConfigureDisplayEnabled");
    }
    return self;
}

- (KeyboardBacklight *)newKeyboardBacklight {
    return [KeyboardBacklight new];
}

- (LidState)lid {
    if (!_root) return LidUnknown;
    id closed = CFBridgingRelease(IORegistryEntryCreateCFProperty(
        _root, CFSTR(kAppleClamshellStateKey), NULL, 0));
    if (![closed isKindOfClass:NSNumber.class]) return LidUnknown;
    return [closed boolValue] ? LidClosed : LidOpen;
}

- (Displays)displaysVerbose:(BOOL)verbose {
    enum { capacity = 64 };
    CGDirectDisplayID ids[capacity];
    DisplayInfo info[capacity] = {0};
    uint32_t count = 0;
    if (verbose) printf("Display controls %s.\n", _listAll && _setEnabled ? "found" : "unavailable");
    if (!_listAll || _listAll(capacity, ids, &count) || count > capacity) return (Displays){0};
    for (uint32_t i = 0; i < count; i++) {
        CGDirectDisplayID d = ids[i];
        if (!d) continue;
        info[i] = (DisplayInfo){.display = d, .builtin = CGDisplayIsBuiltin(d), .online = CGDisplayIsOnline(d)};
        if (!verbose && (info[i].builtin || !info[i].online)) continue;
        info[i].mirrors = CGDisplayMirrorsDisplay(d);
        info[i].vendor = CGDisplayVendorNumber(d);
        info[i].model = CGDisplayModelNumber(d);
        info[i].active = CGDisplayIsActive(d);
        info[i].asleep = CGDisplayIsAsleep(d);
        if (verbose) {
            DisplayInfo item = info[i];
            printf("%s %u online=%d active=%d asleep=%d main=%d mirrors=%u vendor=%x model=%x\n",
                   item.builtin ? "MacBook" : "External", d, item.online, item.active, item.asleep,
                   CGDisplayIsMain(d), item.mirrors, item.vendor, item.model);
        }
    }
    return SelectDisplays(info, count);
}

- (CGError)setPanel:(CGDirectDisplayID)panel enabled:(BOOL)enabled scope:(CGConfigureOption)scope {
    if (!_setEnabled) return kCGErrorNotImplemented;
    CGDisplayConfigRef config = NULL;
    CGError error = CGBeginDisplayConfiguration(&config);
    if (error) return error;

    // A monitor can disappear between preflight and the transaction.
    Displays now = [self displaysVerbose:NO];
    LidState lid = self.lid;
    BOOL safe = panel && now.panel == panel && lid != LidClosed &&
                (enabled || (now.online && now.external == MonitorReady && lid == LidOpen));
    error = safe ? _setEnabled(config, panel, enabled) : kCGErrorInvalidOperation;
    if (!error) return CGCompleteDisplayConfiguration(config, scope);
    CGCancelDisplayConfiguration(config);
    return error;
}

// The IOKit port runs on the main queue. Latch the close bit even if the
// lid has already reopened by the time the queued message is delivered.
static void powerEvent(void *context, io_service_t service, natural_t type, void *bits) {
    (void)service;
    if (type != kIOPMMessageClamshellStateChange) return;
    MacDisplay *mac = (__bridge MacDisplay *)context;
    if ((uintptr_t)bits & kClamshellStateBit) mac->_sawClose = YES;
    [mac noteChange];
}

static void displayEvent(CGDirectDisplayID display, CGDisplayChangeSummaryFlags flags, void *context) {
    (void)display;
    if (flags & kCGDisplayBeginConfigurationFlag) return;
    MacDisplay *mac = (__bridge MacDisplay *)context;
    dispatch_async(dispatch_get_main_queue(), ^{ [mac noteChange]; });
}

- (BOOL)startMonitoring {
    if (!_root) return NO;
    _port = IONotificationPortCreate(kIOMainPortDefault);
    if (!_port) return NO;
    IONotificationPortSetDispatchQueue(_port, dispatch_get_main_queue());
    if (IOServiceAddInterestNotification(_port, _root, kIOGeneralInterest, powerEvent,
                                         (__bridge void *)self, &_token) != KERN_SUCCESS) return NO;
    if (CGDisplayRegisterReconfigurationCallback(displayEvent, (__bridge void *)self)) return NO;
    _watchingDisplays = YES;

    __weak MacDisplay *weakSelf = self;
    for (int i = 0; i < signalCount; i++) {
        int sig = signals[i];
        dispatch_source_t source = dispatch_source_create(DISPATCH_SOURCE_TYPE_SIGNAL, sig, 0,
                                                           dispatch_get_main_queue());
        if (!source) return NO;
        signal(sig, SIG_IGN);
        dispatch_source_set_event_handler(source, ^{
            MacDisplay *mac = weakSelf;
            if (mac) mac->_interrupted = YES;
            [mac noteChange];
        });
        _signals[i] = source;
        dispatch_activate(source);
    }
    return YES;
}

- (void)stopMonitoring {
    for (int i = 0; i < signalCount && _signals[i]; i++) {
        dispatch_source_cancel(_signals[i]);
        signal(signals[i], SIG_DFL);
        _signals[i] = nil;
    }
    if (_watchingDisplays) CGDisplayRemoveReconfigurationCallback(displayEvent, (__bridge void *)self);
    _watchingDisplays = NO;
    if (_token) IOObjectRelease(_token);
    _token = IO_OBJECT_NULL;
    if (_port) IONotificationPortDestroy(_port);
    _port = NULL;
}

- (void)dealloc {
    [self stopMonitoring];
    if (_root) IOObjectRelease(_root);
}

// All events arrive on the main queue, including keyboard and signal callbacks.
- (void)noteChange {
    _pendingChange = YES;
    if (_waiting) CFRunLoopStop(CFRunLoopGetMain());
}

- (void)waitForChangeUntil:(CFAbsoluteTime)deadline {
    if (!_pendingChange) {
        _waiting = YES;
        if (deadline) CFRunLoopRunInMode(kCFRunLoopDefaultMode, deadline - CFAbsoluteTimeGetCurrent(), false);
        else CFRunLoopRun();
        _waiting = NO;
    }
    _pendingChange = NO;
}
@end
