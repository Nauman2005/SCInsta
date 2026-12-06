#import <substrate.h>
#import <objc/runtime.h>
#import "../../Utils.h"
#import "../../InstagramHeaders.h"

// Stop story auto-advance (added to this copy of SCInsta on 2026-12-06)
//
// Instagram moves on to the next story by calling
//   -[IGStoryFullscreenSectionController advanceToNextItemWithNavigationAction:]
// both when you tap and when a story's time is up. This rule lets that call
// through only when the screen was touched a moment before, so a story stays
// on screen until you tap or swipe.
//
// Where the call lives is known from BHInstagram's public source (2025), which
// stops it when the action is 5. Instagram renumbers and renames things between
// versions, so this rule does not look at the number, and it installs its hooks
// only when the class and the method exist in the running Instagram. The
// settings screen says which of the two is the case (SCIStoryAutoAdvanceStatus).

NSString *SCIStoryAutoAdvanceStatus(void);

// Time (seconds since start-up) of the last touch event the app received
static NSTimeInterval sciLastTouch = 0;

// How long after a touch an advance still counts as yours
static const NSTimeInterval kSCITouchWindow = 0.6;

static BOOL sciStoryAdvanceHooked = NO;

NSString *SCIStoryAutoAdvanceStatus(void) {
    if (sciStoryAdvanceHooked) {
        return @"Stop story auto-advance: the story screen of this Instagram version was found.";
    }

    return @"Stop story auto-advance: the story screen of this Instagram version was not found, so the switch does nothing here.";
}

// Every touch on the screen passes through here
static void (*orig_sendEvent)(id, SEL, UIEvent *);

static void hooked_sendEvent(id self, SEL _cmd, UIEvent *event) {
    if (event.type == UIEventTypeTouches) {
        sciLastTouch = event.timestamp;
    }

    if (orig_sendEvent) orig_sendEvent(self, _cmd, event);
}

// Next story, by tap or by timer
static void (*orig_advanceToNextItem)(id, SEL, NSInteger);

static void hooked_advanceToNextItem(id self, SEL _cmd, NSInteger action) {
    if ([SCIUtils getBoolPref:@"story_no_auto_advance"]) {
        NSTimeInterval sinceTouch = [NSProcessInfo processInfo].systemUptime - sciLastTouch;

        if (sinceTouch > kSCITouchWindow) {
            NSLog(@"[SCInsta] Stopped story auto-advance (action %ld)", (long)action);

            return;
        }
    }

    if (orig_advanceToNextItem) orig_advanceToNextItem(self, _cmd, action);
}

%ctor {
    Class storyClass = objc_getClass("IGStoryFullscreenSectionController");
    Class appClass = objc_getClass("UIApplication");
    SEL advance = sel_registerName("advanceToNextItemWithNavigationAction:");
    SEL sendEvent = sel_registerName("sendEvent:");

    if (!storyClass || !appClass) return;
    if (!class_getInstanceMethod(storyClass, advance)) return;

    MSHookMessageEx(appClass, sendEvent, (IMP)hooked_sendEvent, (IMP *)&orig_sendEvent);
    MSHookMessageEx(storyClass, advance, (IMP)hooked_advanceToNextItem, (IMP *)&orig_advanceToNextItem);

    sciStoryAdvanceHooked = (orig_advanceToNextItem != NULL);
}
