#import <CoreFoundation/CoreFoundation.h>
#import "Display.h"

int main(int argc, char **argv) {
    @autoreleasepool {
        BOOL gui = argc == 1 || !strncmp(argv[1], "-psn_", 5);
        NSString *action = gui ? @"off" : @(argv[1]);
        if (argc > 2 || ![@[@"on", @"off", @"status"] containsObject:action]) {
            fputs("Usage: LessDisplay [off|status|on]\n", stderr);
            return 2;
        }
        NSString *error = RunDisplayCommand(action, [MacDisplay new]);
        if (!error) return 0;
        fprintf(stderr, "%s\n", error.UTF8String);
        if (gui) {
            NSBundle *bundle = NSBundle.mainBundle;
            NSString *iconName = [bundle objectForInfoDictionaryKey:@"CFBundleIconFile"];
            NSURL *icon = [bundle URLForResource:iconName withExtension:nil];
            // macOS owns the notice. Exit without waiting for a response.
            CFUserNotificationDisplayNotice(0, kCFUserNotificationCautionAlertLevel,
                (__bridge CFURLRef)icon, NULL, NULL, CFSTR("LessDisplay"),
                (__bridge CFStringRef)error, CFSTR("OK"));
        }
        return 1;
    }
}
