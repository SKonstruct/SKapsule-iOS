// Host-side tests of where the selected control's dialog goes in the touch editor. Built and run by `make test`.
// The same cases run on Android (DialogDockTest.kt).
#import "SKDockPlacement.h"
#import <stdio.h>

static int failures = 0;
#define CHECK(cond, msg)                                   \
    do {                                                   \
        if (!(cond)) {                                     \
            printf("FAIL: %s (line %d)\n", msg, __LINE__); \
            failures++;                                    \
        }                                                  \
    } while (0)

static const CGFloat W = 2000, H = 900, DW = 480, DH = 360;

static CGRect Place(const CGRect *avoid, const CGRect *reserved, int count, CGFloat dialogHeight) {
    CGPoint p = SKDockPlace(CGSizeMake(W, H), CGSizeMake(DW, dialogHeight), avoid, reserved, count, 24, 24);
    return CGRectMake(p.x, p.y, DW, dialogHeight);
}

int main(void) {
    @autoreleasepool {
        CGRect tabStrip = CGRectMake(W / 2 - 300, 0, 600, 120), done = CGRectMake(W - 260, 0, 260, 150);

        CGRect d = Place(NULL, NULL, 0, DH);
        CHECK(fabs(d.origin.x - (W - DW) / 2) < 0.01 && fabs(d.origin.y - (H - DH) / 2) < 0.01,
              "with nothing in the way it sits in the middle");

        CGRect farControl = CGRectMake(100, 700, 160, 160);
        d = Place(&farControl, NULL, 0, DH);
        CHECK(fabs(d.origin.x - (W - DW) / 2) < 0.01 && fabs(d.origin.y - (H - DH) / 2) < 0.01,
              "a control away from the middle does not move it");

        CGRect middleControl = CGRectMake(W / 2 - 80, H / 2 - 80, 160, 160);
        d = Place(&middleControl, NULL, 0, DH);
        CHECK(!CGRectIntersectsRect(d, middleControl), "a control in the middle is not covered");
        CHECK(fabs(CGRectGetMidX(d) - W / 2) <= DW, "it stays beside the control, not far off");

        CGRect both[2] = {tabStrip, done};
        d = Place(NULL, both, 2, DH);
        CHECK(!CGRectIntersectsRect(d, done), "it never covers the Done button");
        CHECK(!CGRectIntersectsRect(d, tabStrip), "it never covers the tab strip");

        CGRect top = CGRectMake(0, 0, W, 300), doneOnly[1] = {done};
        d = Place(&top, doneOnly, 1, 800);
        CHECK(d.origin.x >= 0 && d.origin.y >= 0 && CGRectGetMaxX(d) <= W && CGRectGetMaxY(d) <= H,
              "it never leaves the screen");
    }
    printf(failures ? "%d test(s) failed\n" : "all dock placement tests passed\n", failures);
    return failures ? 1 : 0;
}
