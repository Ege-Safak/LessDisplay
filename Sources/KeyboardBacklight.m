#import "Display.h"
#include <dlfcn.h>

@implementation KeyboardBacklight {
    id<KeyboardLightClient> _client;
    uint64_t _key;
    float _initial;
    BOOL _watching, _changed;
}

- (instancetype)init {
    if (!dlopen("/System/Library/PrivateFrameworks/CoreBrightness.framework/CoreBrightness", RTLD_LAZY)) return nil;
    return [self initWithClient:[[NSClassFromString(@"KeyboardBrightnessClient") alloc] init]];
}

- (instancetype)initWithClient:(id<KeyboardLightClient>)client {
    self = [super init];
    if (!self || ![client respondsToSelector:@selector(copyKeyboardBacklightIDs)] ||
        ![client respondsToSelector:@selector(isKeyboardBuiltIn:)] ||
        ![client respondsToSelector:@selector(brightnessForKeyboard:)] ||
        ![client respondsToSelector:@selector(setBrightness:fadeSpeed:commit:forKeyboard:)]) return nil;

    for (NSNumber *number in [client copyKeyboardBacklightIDs]) {
        if (![number isKindOfClass:NSNumber.class]) continue;
        _key = number.unsignedLongLongValue;
        if (![client isKeyboardBuiltIn:_key]) continue;
        // Capture the normalized setting before the display transition can change it.
        _initial = [client brightnessForKeyboard:_key];
        if (!(_initial >= 0 && _initial <= 1)) return nil;
        _client = client;
        return self;
    }
    return nil;
}

- (void)watch:(dispatch_block_t)onChange {
    // The session also checks periodically on macOS versions without notifications.
    if (![_client respondsToSelector:@selector(registerNotificationForKeys:keyboardID:block:)] ||
        ![_client respondsToSelector:@selector(unregisterKeyboardNotificationBlock)]) return;
    _watching = YES;
    [_client registerNotificationForKeys:@[@"KeyboardBacklightBrightness", @"KeyboardBacklightLevel"]
                              keyboardID:_key block:^{ dispatch_async(dispatch_get_main_queue(), onChange); }];
}

- (BOOL)keepDark {
    float value = [_client brightnessForKeyboard:_key];
    if (value == 0) return YES; // Ignore notifications caused by our own write.
    if (!(value > 0 && value <= 1)) return NO;
    if (![_client setBrightness:0 fadeSpeed:0 commit:NO forKeyboard:_key]) return NO;
    _changed = YES;
    return YES;
}

- (BOOL)restore {
    if (_watching) [_client unregisterKeyboardNotificationBlock];
    _watching = NO;
    if (_changed && ![_client setBrightness:_initial fadeSpeed:0 commit:NO forKeyboard:_key]) return NO;
    _changed = NO;
    return YES;
}
@end
