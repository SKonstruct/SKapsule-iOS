// Host-side tests of how the news card turns. Built and run by `make test`.
// The same cases run on Android (NewsMotionTest.kt).
#import <stdio.h>
#import "SKNewsMotion.h"

static int failures = 0;
#define CHECK(cond, msg)                                   \
    do {                                                   \
        if (!(cond)) {                                     \
            printf("FAIL: %s (line %d)\n", msg, __LINE__); \
            failures++;                                    \
        }                                                  \
    } while (0)

int main(void) {
    @autoreleasepool {
        CHECK(SKNewsMotionOf(NO, NO, YES) == SKNewsMotionWave, "the wave when nothing speaks against it");
        CHECK(SKNewsMotionOf(NO, NO, NO) == SKNewsMotionSlide, "without shaders the plain slide");
        CHECK(SKNewsMotionOf(NO, YES, YES) == SKNewsMotionSlide, "Low Power Mode keeps the plain slide");
        CHECK(SKNewsMotionOf(YES, NO, YES) == SKNewsMotionStill, "under Reduce Motion nothing moves by itself");
        CHECK(SKNewsMotionOf(YES, YES, YES) == SKNewsMotionStill, "Low Power Mode or not");
    }
    printf(failures ? "%d test(s) failed\n" : "all news motion tests passed\n", failures);
    return failures ? 1 : 0;
}
