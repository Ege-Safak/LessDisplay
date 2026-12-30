#import "Display.h"
#include <assert.h>

// All display, keyboard and timing calls in these tests go to the same fake.
// A wait advances the simulated environment by exactly one event.
@interface Fixture : NSObject <DisplayHardware, KeyboardLightClient> {
@public
    Displays displays;
    LidState lid;
    BOOL sawClose, interrupted, monitoring, denyMonitoring, denyOff, loseExternal;
    int waits, disables, enables, stops, keyboardClients;
    BOOL delayOff;
    void (^event)(Fixture *);
    float brightness;
    BOOL watching, rejectDim, noNotifications;
    int dims, restores, failedRestores;
}
- (NSString *)run:(NSString *)command;
@end

@implementation Fixture
- (instancetype)init {
    self = [super init];
    if (!self) return nil;
    displays = (Displays){.panel = 1, .online = YES, .external = MonitorReady};
    lid = LidOpen;
    brightness = 0.625f;
    event = ^(Fixture *f) { f->sawClose = YES; }; // Both transitions between two reads.
    return self;
}

- (KeyboardBacklight *)newKeyboardBacklight {
    keyboardClients++;
    return [[KeyboardBacklight alloc] initWithClient:self];
}

- (NSString *)run:(NSString *)command {
    NSString *error = RunDisplayCommand(command, self);
    assert(!monitoring && !watching);
    return error;
}

- (LidState)lid { return lid; }
- (BOOL)sawClose { return sawClose; }
- (BOOL)interrupted { return interrupted; }
- (Displays)displaysVerbose:(BOOL)verbose { (void)verbose; return displays; }
- (BOOL)startMonitoring { monitoring = YES; return !denyMonitoring; }
- (void)stopMonitoring { monitoring = NO; stops++; }
- (void)noteChange {}
- (void)waitForChangeUntil:(CFAbsoluteTime)deadline {
    assert((deadline != 0) == (delayOff && !waits));
    waits++;
    assert(waits < 10); // Detect a stuck observer.
    event(self);
}

- (CGError)setPanel:(CGDirectDisplayID)panel enabled:(BOOL)enabled scope:(CGConfigureOption)scope {
    assert(panel == 1 && lid != LidClosed);
    if (enabled) {
        assert(scope == (monitoring ? kCGConfigureForAppOnly : kCGConfigureForSession));
        enables++;
    } else {
        assert(monitoring && scope == kCGConfigureForAppOnly && displays.external == MonitorReady && lid == LidOpen);
        disables++;
        if (denyOff) return kCGErrorFailure;
        if (delayOff) return kCGErrorSuccess;
        if (loseExternal) displays.external = NoMonitor;
    }
    displays.online = enabled;
    return kCGErrorSuccess;
}

- (BOOL)respondsToSelector:(SEL)selector {
    if (noNotifications && selector == @selector(registerNotificationForKeys:keyboardID:block:)) return NO;
    return [super respondsToSelector:selector];
}
- (NSArray<NSNumber *> *)copyKeyboardBacklightIDs { return @[@9, @10]; }
- (BOOL)isKeyboardBuiltIn:(uint64_t)key { return key == 10; }
- (float)brightnessForKeyboard:(uint64_t)key { assert(key == 10); return brightness; }
- (BOOL)setBrightness:(float)value fadeSpeed:(int)fade commit:(BOOL)commit forKeyboard:(uint64_t)key {
    assert(!commit && !fade && key == 10);
    if (value == 0) {
        assert(lid == LidOpen && !displays.online && displays.external && value == 0);
        dims++;
        if (rejectDim) return NO;
    } else {
        restores++;
        if (restores <= failedRestores) return NO;
    }
    brightness = value;
    return YES;
}
- (void)registerNotificationForKeys:(NSArray *)keys keyboardID:(uint64_t)key block:(dispatch_block_t)block {
    assert(keys.count && key == 10 && block && !watching);
    watching = YES;
}
- (void)unregisterKeyboardNotificationBlock { assert(watching); watching = NO; }
@end

static void displaySelection(void) {
    DisplayInfo list[] = {
        {.display = 1, .builtin = true},
        {.display = 2, .online = true, .active = true, .vendor = 1, .model = 1}
    };
    Displays d = SelectDisplays(list, 2);
    assert(d.panel == 1 && !d.online && d.external == MonitorReady);
    list[1].mirrors = 1;
    assert(!SelectDisplays(list, 2).external);
    list[1].mirrors = 0;
    list[1].asleep = true;
    assert(SelectDisplays(list, 2).external == MonitorAsleep);
    list[1].asleep = false;
    list[1].active = false;
    assert(!SelectDisplays(list, 2).external);
    list[1].active = true;
    list[1].vendor = 0;
    assert(!SelectDisplays(list, 2).external);
    list[1].builtin = true;
    assert(!SelectDisplays(list, 2).panel);
}

static void preflight(void) {
    Fixture *f = [Fixture new];
    assert(![f run:@"status"]);
    assert(f->keyboardClients == 1);
    f = [Fixture new];
    assert([f run:@"unknown"]);
    assert(![f run:@"on"]);
    f->lid = LidClosed;
    assert([[f run:@"off"] containsString:@"already closed"]);
    f->lid = LidUnknown;
    assert([[f run:@"off"] containsString:@"lid state"]);
    f->lid = LidOpen;
    f->displays.external = MonitorAsleep;
    assert([[f run:@"off"] containsString:@"asleep"]);
    f->displays.external = NoMonitor;
    assert([[f run:@"off"] containsString:@"Connect an external monitor"]);
    f->displays.external = MonitorReady;
    f->displays.online = NO;
    assert([[f run:@"off"] containsString:@"already disconnected"]);
    f->displays.panel = 0;
    assert([[f run:@"off"] containsString:@"No built-in display"]);
    f->displays.online = YES; // Even a stale online flag cannot identify a panel.
    assert([[f run:@"off"] containsString:@"No built-in display"]);
    assert([f run:@"on"]);
    assert(!f->keyboardClients && !f->waits);
    assert(!f->stops && !f->disables && !f->enables && !f->dims);

    f = [Fixture new];
    f->denyMonitoring = YES;
    assert([f run:@"off"] && f->stops == 1 && !f->disables);
    f = [Fixture new];
    f->denyOff = YES;
    assert([f run:@"off"] && f->stops == 1 && !f->dims && !f->enables);
}

static void lidCycle(void) {
    Fixture *f = [Fixture new];
    f->event = ^(Fixture *mac) {
        assert(!mac->displays.online && !mac->enables);
        switch (mac->waits) {
            case 1: assert(mac->brightness == 0); mac->brightness = 0.9f; break;
            case 2: assert(mac->brightness == 0); mac->lid = LidClosed; break;
            case 3: assert(mac->brightness == 0.9f && !mac->watching); mac->brightness = 0.2f; break;
            case 4: mac->lid = LidOpen; break; // No close notification, only readings.
        }
    };
    assert(![f run:@"off"]);
    assert(f->waits == 4 && f->disables == 1 && f->enables == 1 && f->stops == 1);
    assert(f->dims == 2 && f->restores == 1 && f->brightness == 0.2f);
}

static void earlyRecovery(void) {
    Fixture *f = [Fixture new];
    f->event = ^(Fixture *mac) {
        if (mac->waits == 1) mac->displays.external = MonitorAsleep;
        else if (mac->waits == 2) mac->displays.external = MonitorReady;
        else mac->sawClose = YES;
    };
    assert(![f run:@"off"] && f->waits == 3 && f->enables == 1);

    f = [Fixture new];
    f->event = ^(Fixture *mac) { mac->displays.external = NoMonitor; };
    assert(![f run:@"off"] && f->enables == 1 && f->restores == 1);

    f = [Fixture new];
    f->event = ^(Fixture *mac) { mac->displays.online = YES; };
    assert(![f run:@"off"] && !f->enables && f->restores == 1);

    f = [Fixture new];
    f->event = ^(Fixture *mac) { mac->interrupted = YES; };
    assert(![f run:@"off"] && f->enables == 1 && f->restores == 1);

    f = [Fixture new];
    f->loseExternal = YES;
    assert([f run:@"off"] && f->enables == 1 && !f->dims && !f->waits);

    // The user closed the lid before WindowServer confirmed the disconnect.
    f = [Fixture new];
    f->delayOff = YES;
    f->event = ^(Fixture *mac) {
        mac->displays.online = NO;
        mac->lid = mac->waits == 1 ? LidClosed : LidOpen;
    };
    assert(![f run:@"off"] && f->enables == 1 && f->waits == 2 && !f->dims);

    // Unplugging the external monitor ends the session even with a closed lid.
    f = [Fixture new];
    f->event = ^(Fixture *mac) {
        if (mac->waits == 1) mac->lid = LidClosed;
        else mac->displays.external = NoMonitor;
    };
    assert(![f run:@"off"] && f->waits == 2 && !f->enables && f->restores == 1);

    // Loss of the lid sensor must not strand the app in its waiting loop.
    f = [Fixture new];
    f->event = ^(Fixture *mac) { mac->lid = LidUnknown; };
    assert(![f run:@"off"] && f->enables == 1 && f->restores == 1);

    f = [Fixture new];
    f->displays.online = NO;
    f->displays.external = NoMonitor;
    assert(![f run:@"on"] && f->enables == 1 && !f->dims && !f->stops);
}

static void keyboard(void) {
    Fixture *f = [Fixture new];
    f->delayOff = YES;
    f->event = ^(Fixture *mac) {
        if (mac->waits == 1) {
            mac->brightness = 0.25f;
            mac->displays.online = NO;
        } else mac->sawClose = YES;
    };
    assert(![f run:@"off"] && f->brightness == 0.625f);

    f = [Fixture new];
    f->noNotifications = YES;
    assert(![f run:@"off"] && f->dims == 1 && f->restores == 1);

    f = [Fixture new];
    f->brightness = 0;
    f->event = ^(Fixture *mac) {
        if (mac->waits == 1) mac->brightness = 0.5f;
        else mac->sawClose = YES;
    };
    assert(![f run:@"off"] && f->dims == 1 && !f->restores && f->brightness == 0);

    f = [Fixture new];
    f->event = ^(Fixture *mac) {
        mac->sawClose = YES;
        mac->brightness = 0.3f; // New automatic level before either callback ran.
    };
    assert(![f run:@"off"] && f->brightness == 0.3f && !f->restores);

    f = [Fixture new];
    f->failedRestores = 1;
    f->event = ^(Fixture *mac) { mac->lid = mac->waits == 1 ? LidClosed : LidOpen; };
    assert(![f run:@"off"] && f->restores == 2 && f->brightness == 0.625f);

    f = [Fixture new];
    f->brightness = NAN;
    assert(![f run:@"off"] && !f->dims && !f->restores);
    f = [Fixture new];
    f->rejectDim = YES;
    assert(![f run:@"off"] && f->dims == 1 && !f->restores);

    f = [Fixture new];
    f->failedRestores = 1;
    assert(![f run:@"off"] && f->restores == 1 && f->stops == 1);
}

int main(void) {
    @autoreleasepool {
        displaySelection();
        preflight();
        lidCycle();
        earlyRecovery();
        keyboard();
        puts("All simulated display and keyboard checks passed.");
    }
}
