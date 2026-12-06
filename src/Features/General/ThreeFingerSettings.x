#import <substrate.h>
#import <objc/runtime.h>
#import "../../Utils.h"
#import "../../Settings/SCISettingsViewController.h"

// Open the tweak settings by holding three fingers on the screen
// (added to this copy of SCInsta on 2026-12-06)
//
// From about Instagram 432 on, the button SCInsta hangs its settings on (the three lines on
// the profile page) is another class, so holding it no longer opens the settings (SCInsta
// issues 281 and 308). This way in uses none of Instagram's own classes: it watches the touch
// events the app receives and puts a three-finger long press on the window they arrive in.
//
// The same hook notes when the screen was last touched. StoryAutoAdvance.x reads that.

// Time (seconds since start-up) of the last touch event the app received
NSTimeInterval SCILastTouchTime = 0;

// How long the three fingers have to stay down
static const NSTimeInterval kSCIHoldSeconds = 1.5;

@interface SCIThreeFingerTarget : NSObject
+ (instancetype)shared;
- (void)held:(UILongPressGestureRecognizer *)sender;
@end

@implementation SCIThreeFingerTarget

+ (instancetype)shared {
    static SCIThreeFingerTarget *one = nil;
    static dispatch_once_t once;

    dispatch_once(&once, ^{
        one = [SCIThreeFingerTarget new];
    });

    return one;
}

- (void)held:(UILongPressGestureRecognizer *)sender {
    if (sender.state != UIGestureRecognizerStateBegan) return;
    if (![sender.view isKindOfClass:[UIWindow class]]) return;

    // The screen on top, whatever Instagram is showing
    UIViewController *top = [(UIWindow *)sender.view rootViewController];
    while (top.presentedViewController) top = top.presentedViewController;
    if (!top) return;

    // The settings are open already
    if ([top isKindOfClass:[UINavigationController class]]) {
        UIViewController *first = [(UINavigationController *)top viewControllers].firstObject;

        if ([first isKindOfClass:[SCISettingsViewController class]]) return;
    }

    NSLog(@"[SCInsta] Three-finger hold: opening tweak settings");

    SCISettingsViewController *settings = [SCISettingsViewController new];
    UINavigationController *navigation = [[UINavigationController alloc] initWithRootViewController:settings];

    [top presentViewController:navigation animated:YES completion:nil];
}

@end

// Windows that have the three-finger hold already (held weakly)
static NSHashTable *sciWindowsWithHold = nil;

// When a window was last looked at
static NSTimeInterval sciLastWindowCheck = 0;

static void sciAddHoldToWindowOf(UIEvent *event) {
    UIWindow *window = [[event allTouches] anyObject].window;

    if (!window) return;
    if (window.windowLevel != UIWindowLevelNormal) return;
    if ([sciWindowsWithHold containsObject:window]) return;

    UILongPressGestureRecognizer *hold = [[UILongPressGestureRecognizer alloc] initWithTarget:[SCIThreeFingerTarget shared] action:@selector(held:)];
    hold.numberOfTouchesRequired = 3;
    hold.minimumPressDuration = kSCIHoldSeconds;
    hold.cancelsTouchesInView = NO;

    [window addGestureRecognizer:hold];
    [sciWindowsWithHold addObject:window];

    NSLog(@"[SCInsta] Three-finger hold for tweak settings added to a window");
}

// Every touch on the screen passes through here
static void (*orig_sendEvent)(id, SEL, UIEvent *);

static void hooked_sendEvent(id self, SEL _cmd, UIEvent *event) {
    if (event.type == UIEventTypeTouches) {
        SCILastTouchTime = event.timestamp;

        // At most once a second: has this window got the hold yet?
        if (event.timestamp - sciLastWindowCheck > 1.0) {
            sciLastWindowCheck = event.timestamp;

            sciAddHoldToWindowOf(event);
        }
    }

    if (orig_sendEvent) orig_sendEvent(self, _cmd, event);
}

%ctor {
    Class appClass = objc_getClass("UIApplication");

    if (!appClass) return;

    sciWindowsWithHold = [NSHashTable weakObjectsHashTable];

    MSHookMessageEx(appClass, sel_registerName("sendEvent:"), (IMP)hooked_sendEvent, (IMP *)&orig_sendEvent);
}
