#import "Display.h"

static BOOL reconnect(id<DisplayHardware> mac, CGConfigureOption scope) {
    int attempt = 0;
    for (;;) {
        while (mac.lid == LidClosed) {
            if (scope == kCGConfigureForSession) return NO; // Manual on has no observer.
            if (mac.interrupted) return YES; // Exit releases the app-scoped override.
            [mac waitForChange];
            attempt = 0;
        }
        if (attempt == 5) return NO;
        // Give WindowServer a chance to restore the panel itself after wake.
        [mac settle:0.25 + attempt * 0.2];
        if (mac.lid == LidClosed) continue;
        attempt++;
        Displays state = [mac displaysVerbose:NO];
        if (state.online) return YES;
        if (!state.panel || [mac setPanel:state.panel enabled:YES scope:scope]) continue;
        for (int i = 0; i < 8 && mac.lid != LidClosed; i++) {
            [mac settle:0.15];
            if ([mac displaysVerbose:NO].online) return YES;
        }
    }
}

static BOOL confirmDisconnect(id<DisplayHardware> mac, CGDirectDisplayID panel) {
    for (int i = 0; i < 24; i++) {
        [mac settle:0.15];
        if (mac.interrupted || mac.sawClose || mac.lid != LidOpen) break;
        Displays now = [mac displaysVerbose:NO];
        if (now.panel == panel && !now.online && now.external == MonitorReady) return YES;
        if (!now.external && i >= 2) break;
    }
    return NO;
}

static void holdWhileOpen(id<DisplayHardware> mac, KeyboardBacklight *keyboard) {
    if (!keyboard) fputs("Built-in keyboard backlight control is unavailable.\n", stderr);
    [keyboard watch:^{ [mac noteChange]; }];
    BOOL warned = NO, missing = NO;
    while (!mac.interrupted && !mac.sawClose && mac.lid == LidOpen) {
        @autoreleasepool {
            Displays state = [mac displaysVerbose:NO];
            if (state.online) break;
            if (!state.panel || state.external == NoMonitor) {
                if (missing) break;
                missing = YES;
                [mac settle:0.4]; // Allow a transient display reconfiguration to finish.
                continue;
            }
            missing = NO;
            if (keyboard && ![keyboard keepDark] && !warned) {
                fputs("macOS declined the keyboard brightness override.\n", stderr);
                warned = YES;
            }
            [mac waitForChange];
        }
    }
}

static NSString *disconnect(id<DisplayHardware> mac, KeyboardBacklight *keyboard, CGDirectDisplayID panel) {
    CGError error = [mac setPanel:panel enabled:NO scope:kCGConfigureForAppOnly];
    if (error) return [NSString stringWithFormat:@"macOS declined the display change (error %d).", error];

    NSString *result = nil;
    if (confirmDisconnect(mac, panel)) {
        puts("MacBook display off.");
        holdWhileOpen(mac, keyboard);
    } else if (!mac.interrupted && !mac.sawClose && mac.lid != LidClosed) {
        result = @"Could not confirm the disconnect. Check Displays in System Settings.";
    }

    // Always try both restorations, even when the first one fails.
    if (!reconnect(mac, kCGConfigureForAppOnly))
        result = @"Could not reconnect the screen. Open the lid and run LessDisplay with the on option.";
    for (int i = 0; i < 3; i++) {
        if (i) [mac settle:0.2];
        if (!keyboard || [keyboard restore]) return result;
    }
    NSString *warning = @"Could not restore the keyboard backlight. Adjust it in Keyboard settings.";
    return result ? [NSString stringWithFormat:@"%@ %@", result, warning] : warning;
}

NSString *RunDisplayCommand(NSString *action, id<DisplayHardware> mac, KeyboardBacklight *keyboard) {
    BOOL status = [action isEqual:@"status"];
    LidState lid = mac.lid;
    Displays state = [mac displaysVerbose:status];
    if (status) {
        printf("Lid %s. MacBook display %s. Keyboard backlight %s.\n",
               lid == LidClosed ? "closed" : lid == LidOpen ? "open" : "unknown",
               !state.panel ? "unavailable" : state.online ? "on" : "off",
               keyboard ? "readable" : "unavailable");
    }
    if (lid == LidClosed) return nil;
    if (!state.panel) return @"macOS could not identify the built-in display. Check Displays in System Settings.";
    if (status) return nil;
    if ([action isEqual:@"on"]) {
        if (state.online) return nil;
        if (!reconnect(mac, kCGConfigureForSession)) return @"macOS could not reconnect the built-in display.";
        puts("MacBook display on.");
        return nil;
    }
    if (![action isEqual:@"off"]) return @"Unknown display command.";
    if (!state.online) return nil;
    if (state.external != MonitorReady) return @"Connect and wake an external monitor first. If mirroring, make it the main display.";
    if (lid != LidOpen) return @"Could not read the lid state. The display was left on.";

    NSString *result = [mac startMonitoring] ? disconnect(mac, keyboard, state.panel)
                                              : @"Could not watch for the lid reopening. The display was left on.";
    [mac stopMonitoring];
    return result;
}
