#import <CoreGraphics/CoreGraphics.h>
#import <Foundation/Foundation.h>

typedef NS_ENUM(NSInteger, LidState) { LidUnknown, LidOpen, LidClosed };
typedef NS_ENUM(NSInteger, MonitorState) { NoMonitor, MonitorAsleep, MonitorReady };

typedef struct {
    CGDirectDisplayID panel;
    BOOL online;
    MonitorState external;
} Displays;

typedef struct {
    CGDirectDisplayID display, mirrors;
    uint32_t vendor, model;
    bool builtin, online, active, asleep;
} DisplayInfo;

Displays SelectDisplays(const DisplayInfo *info, size_t count);

@class KeyboardBacklight;

@protocol DisplayHardware <NSObject>
- (KeyboardBacklight *)newKeyboardBacklight;
@property (readonly) LidState lid;
@property (readonly) BOOL sawClose, interrupted;
- (Displays)displaysVerbose:(BOOL)verbose;
- (CGError)setPanel:(CGDirectDisplayID)panel enabled:(BOOL)enabled scope:(CGConfigureOption)scope;
- (BOOL)startMonitoring;
- (void)stopMonitoring;
- (void)noteChange;
- (void)waitForChangeUntil:(CFAbsoluteTime)deadline;
@end

@interface MacDisplay : NSObject <DisplayHardware>
@end

// Private CoreBrightness interface. A Mac without backlight controls can still use the display.
@protocol KeyboardLightClient <NSObject>
- (NSArray<NSNumber *> *)copyKeyboardBacklightIDs;
- (BOOL)isKeyboardBuiltIn:(uint64_t)key;
- (float)brightnessForKeyboard:(uint64_t)key;
- (BOOL)setBrightness:(float)brightness fadeSpeed:(int)fade commit:(BOOL)commit forKeyboard:(uint64_t)key;
- (void)registerNotificationForKeys:(NSArray *)keys keyboardID:(uint64_t)key block:(dispatch_block_t)block;
- (void)unregisterKeyboardNotificationBlock;
@end

@interface KeyboardBacklight : NSObject
- (instancetype)initWithClient:(id<KeyboardLightClient>)client;
- (void)watch:(dispatch_block_t)onChange;
- (BOOL)keepDark;
- (BOOL)restore;
@end

NSString *RunDisplayCommand(NSString *action, id<DisplayHardware> mac);
