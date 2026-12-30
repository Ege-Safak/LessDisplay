#import "Display.h"
#include <dlfcn.h>

@implementation KeyboardBacklight {
    id<KeyboardLightClient> _client;
    uint64_t _key;
    float _previous;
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
        _previous = [client brightnessForKeyboard:_key];
        if (!(_previous >= 0 && _previous <= 1)) return nil;
        _client = client;
        return self;
    }
    return nil;
}

- (void)watch:(dispatch_block_t)onChange {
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
    // Remember a newer brightness selected while the lid was open.
    if (_changed) _previous = value;
    if (![_client setBrightness:0 fadeSpeed:0 commit:NO forKeyboard:_key]) return NO;
    _changed = YES;
    return YES;
}

- (BOOL)restore {
    if (_watching) [_client unregisterKeyboardNotificationBlock];
    _watching = NO;
    if (!_changed) return YES;
    // Only undo our own zero. Leave newer system or user adjustments alone.
    float current = [_client brightnessForKeyboard:_key];
    if (!(current >= 0 && current <= 1)) return NO;
    if (current == 0 && _previous > 0 &&
        ![_client setBrightness:_previous fadeSpeed:0 commit:NO forKeyboard:_key]) return NO;
    _changed = NO;
    return YES;
}
@end
