#import "Display.h"

static NSString *disconnect(id<DisplayHardware> mac, KeyboardBacklight *keyboard, CGDirectDisplayID panel) {
    @autoreleasepool {
        CGError error = [mac setPanel:panel enabled:NO scope:kCGConfigureForAppOnly];
        if (error) return [NSString stringWithFormat:@"macOS declined the display change (error %d).", error];
    }

    // Only the initial transition has a deadline. Once offline, sleep until a callback.
    CFAbsoluteTime deadline = CFAbsoluteTimeGetCurrent() + 3;
    BOOL closed = NO;
    NSString *result = nil;
    while (!mac.interrupted) {
        @autoreleasepool {
            LidState lid = mac.lid;
            Displays state = [mac displaysVerbose:NO];
            if (lid == LidUnknown || state.panel != panel || state.external == NoMonitor) {
                if (deadline) result = @"Could not confirm the disconnect. Check Displays in System Settings.";
                break;
            }
            if (lid == LidClosed) {
                // End our override before macOS samples the light on reopening.
                // If the keyboard is unavailable while closed, retry on exit.
                if (!closed) [keyboard restore];
                closed = YES;
            } else if (closed || mac.sawClose) {
                break;
            } else if (state.online) {
                if (!deadline) break; // Another command restored the display.
                if (CFAbsoluteTimeGetCurrent() >= deadline) {
                    result = @"macOS did not disconnect the built-in display.";
                    break;
                }
                [mac waitForChangeUntil:deadline];
                continue;
            } else {
                if (deadline) {
                    puts("MacBook display off.");
                    [keyboard watch:^{ [mac noteChange]; }];
                }
                if (keyboard && ![keyboard keepDark])
                    fputs("Could not dim the keyboard backlight.\n", stderr);
            }
            deadline = 0;
        }
        [mac waitForChangeUntil:0];
    }

    // Exiting releases the app-only configuration even if WindowServer declines
    // the explicit reconnect or the lid is still closed.
    Displays state = [mac displaysVerbose:NO];
    if (mac.lid != LidClosed && state.panel == panel && !state.online)
        [mac setPanel:panel enabled:YES scope:kCGConfigureForAppOnly];
    if (keyboard && ![keyboard restore])
        fputs("Could not restore the keyboard backlight. Adjust it in Keyboard settings.\n", stderr);
    return result;
}

NSString *RunDisplayCommand(NSString *action, id<DisplayHardware> mac) {
    BOOL status = [action isEqual:@"status"];
    BOOL off = [action isEqual:@"off"];
    LidState lid = mac.lid;
    if (off && lid == LidClosed) return @"The lid is already closed. Open it before launching LessDisplay.";
    Displays state = [mac displaysVerbose:status];
    if (status) {
        printf("Lid %s. MacBook display %s. Keyboard backlight %s.\n",
               lid == LidClosed ? "closed" : lid == LidOpen ? "open" : "unknown",
               !state.panel ? "unavailable" : state.online ? "on" : "off",
               [mac newKeyboardBacklight] ? "readable" : "unavailable");
    }
    if (lid == LidClosed) return nil;
    if (!state.panel) return @"No built-in display was detected. Check Displays in System Settings.";
    if (status) return nil;
    if ([action isEqual:@"on"]) {
        if (state.online) return nil;
        if ([mac setPanel:state.panel enabled:YES scope:kCGConfigureForSession])
            return @"macOS could not reconnect the built-in display.";
        puts("MacBook display on.");
        return nil;
    }
    if (!off) return @"Unknown display command.";
    if (!state.online) return @"The built-in display is already disconnected.";
    if (lid != LidOpen) return @"Could not read the lid state. The display was left on.";
    if (state.external == MonitorAsleep) return @"The external monitor is asleep. Wake it and try again.";
    if (state.external != MonitorReady) return @"Connect an external monitor first. If mirroring, make it the main display.";

    KeyboardBacklight *keyboard;
    @autoreleasepool {
        keyboard = [mac newKeyboardBacklight];
    }
    NSString *result = [mac startMonitoring] ? disconnect(mac, keyboard, state.panel)
                                              : @"Could not watch for the lid reopening. The display was left on.";
    [mac stopMonitoring];
    return result;
}
