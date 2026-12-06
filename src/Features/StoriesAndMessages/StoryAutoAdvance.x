#import <substrate.h>
#import <objc/runtime.h>
#import "../../Utils.h"
#import "../../InstagramHeaders.h"

// Stop story auto-advance (added to this copy of SCInsta on 2026-12-06)
//
// A story stays on screen until you tap or swipe. It is stopped in two places of the story
// screen (the class IGStoryFullscreenSectionController):
//
//   1. storyPlayerMediaViewDidPlayToEnd:  The photo's timer or the video tells the story
//      screen "this one has played to its end". With the switch on, that message is dropped,
//      so the story screen never hears that it is time to move on.
//
//   2. advanceToNextItemWithNavigationAction:  "Go to the next story", by tap or by timer.
//      It is let through only when the screen was touched a moment before. This is the place
//      BHInstagram's public source uses (it tests the action number for 5; this rule does
//      not look at the number, which may have changed).
//
// In Instagram 457.1 the story screen is a Swift class. There, place 2 is most likely called
// from inside the class without passing through the Objective-C runtime, so a hook does not
// see it; place 1 arrives from other classes through a protocol and is seen. Older versions
// have an Objective-C class of the same bare name, where place 2 is the proven one. Both are
// hooked when they exist. The settings screen says what was found and how often each place
// has stopped a story since the app started.

// From Features/General/ThreeFingerSettings.x: time of the last touch event
extern NSTimeInterval SCILastTouchTime;

NSString *SCIStoryAutoAdvanceStatus(void);

// How long after a touch an advance still counts as yours
static const NSTimeInterval kSCITouchWindow = 0.6;

static BOOL sciStoryEndHooked = NO;
static BOOL sciStoryAdvanceHooked = NO;
static NSUInteger sciStoryEndStopped = 0;
static NSUInteger sciStoryAdvanceStopped = 0;

NSString *SCIStoryAutoAdvanceStatus(void) {
    if (!sciStoryEndHooked && !sciStoryAdvanceHooked) {
        return @"Stop story auto-advance: the story screen of this Instagram version was not found, so the switch does nothing here.";
    }

    return [NSString stringWithFormat:@"Stop story auto-advance: story screen found (end-of-story signal: %@, next-story call: %@). Stopped since the app started: %lu at the end of a story, %lu at the next-story call.",
        sciStoryEndHooked ? @"yes" : @"no",
        sciStoryAdvanceHooked ? @"yes" : @"no",
        (unsigned long)sciStoryEndStopped,
        (unsigned long)sciStoryAdvanceStopped];
}

// Place 1: this story has played to its end
static void (*orig_storyDidPlayToEnd)(id, SEL, id);

static void hooked_storyDidPlayToEnd(id self, SEL _cmd, id mediaView) {
    if ([SCIUtils getBoolPref:@"story_no_auto_advance"]) {
        sciStoryEndStopped++;

        NSLog(@"[SCInsta] Stopped story auto-advance (end of story)");

        return;
    }

    if (orig_storyDidPlayToEnd) orig_storyDidPlayToEnd(self, _cmd, mediaView);
}

// Place 2: next story, by tap or by timer
static void (*orig_advanceToNextItem)(id, SEL, NSInteger);

static void hooked_advanceToNextItem(id self, SEL _cmd, NSInteger action) {
    if ([SCIUtils getBoolPref:@"story_no_auto_advance"]) {
        NSTimeInterval sinceTouch = [NSProcessInfo processInfo].systemUptime - SCILastTouchTime;

        if (sinceTouch > kSCITouchWindow) {
            sciStoryAdvanceStopped++;

            NSLog(@"[SCInsta] Stopped story auto-advance (action %ld)", (long)action);

            return;
        }
    }

    if (orig_advanceToNextItem) orig_advanceToNextItem(self, _cmd, action);
}

// The story screen, under the name this Instagram version gives it
static Class sciStoryScreenClass(void) {
    const char *names[] = {
        // Objective-C class (older versions)
        "IGStoryFullscreenSectionController",

        // Swift class (seen in 457.1), by its readable and by its stored name
        "IGStoryFullscreenSectionController.IGStoryFullscreenSectionController",
        "_TtC34IGStoryFullscreenSectionController34IGStoryFullscreenSectionController"
    };

    for (size_t i = 0; i < sizeof(names) / sizeof(names[0]); i++) {
        Class found = objc_getClass(names[i]);

        if (found) return found;
    }

    return Nil;
}

%ctor {
    Class storyClass = sciStoryScreenClass();

    if (!storyClass) return;

    SEL didPlayToEnd = sel_registerName("storyPlayerMediaViewDidPlayToEnd:");
    SEL advance = sel_registerName("advanceToNextItemWithNavigationAction:");

    if (class_getInstanceMethod(storyClass, didPlayToEnd)) {
        MSHookMessageEx(storyClass, didPlayToEnd, (IMP)hooked_storyDidPlayToEnd, (IMP *)&orig_storyDidPlayToEnd);

        sciStoryEndHooked = (orig_storyDidPlayToEnd != NULL);
    }

    if (class_getInstanceMethod(storyClass, advance)) {
        MSHookMessageEx(storyClass, advance, (IMP)hooked_advanceToNextItem, (IMP *)&orig_advanceToNextItem);

        sciStoryAdvanceHooked = (orig_advanceToNextItem != NULL);
    }
}
