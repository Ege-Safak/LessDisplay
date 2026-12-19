#import <AppKit/AppKit.h>
#import "Display.h"

int main(int argc, char **argv) {
    @autoreleasepool {
        BOOL gui = argc == 1 || !strncmp(argv[1], "-psn_", 5);
        NSString *action = gui ? @"off" : @(argv[1]);
        if (argc > 2 || ![@[@"on", @"off", @"status"] containsObject:action]) {
            fputs("Usage: LessDisplay [off|status|on]\n", stderr);
            return 2;
        }
        KeyboardBacklight *keyboard = [action isEqual:@"on"] ? nil : [KeyboardBacklight new];
        NSString *error = RunDisplayCommand(action, [MacDisplay new], keyboard);
        if (!error) return 0;
        fprintf(stderr, "%s\n", error.UTF8String);
        if (gui) {
            [NSApplication sharedApplication];
            // A modal alert on a missing screen would prevent process exit
            // and delay the release of the temporary display configuration.
            if (!NSScreen.screens.count) return 1;
            [NSApp setActivationPolicy:NSApplicationActivationPolicyAccessory];
            NSAlert *alert = [[NSAlert alloc] init];
            alert.messageText = @"LessDisplay";
            alert.informativeText = error;
            [NSApp activate];
            [alert runModal];
        }
        return 1;
    }
}
