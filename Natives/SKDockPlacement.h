#pragma once

#import <CoreGraphics/CoreGraphics.h>
#import <Foundation/Foundation.h>

// Where the selected control's small dialog goes in the touch editor. Header-only and Foundation-only so
// `make test` runs it; the same rule and the same cases as Android's DialogDock.kt (keep them in step).
//
// The middle of the screen, or the nearest spot to it that clears the selected control (`avoid`, may be NULL) and
// the reserved areas (the tab strip, the standalone editor's Done button), `gap` away from each and `margin` in
// from the screen edges. If nothing is clear it takes the spot that covers the least.

static inline CGFloat SKDockClamp(CGFloat v, CGFloat lo, CGFloat hi) { return MIN(MAX(v, lo), hi); }

static inline CGFloat SKDockCover(CGRect a, CGRect b) {
    CGRect i = CGRectIntersection(a, b);
    return CGRectIsNull(i) ? 0 : i.size.width * i.size.height;
}

static inline CGPoint SKDockPlace(CGSize screen, CGSize dialog, const CGRect *avoid, const CGRect *reserved,
                                  int reservedCount, CGFloat margin, CGFloat gap) {
    enum { kMax = 9 };
    CGRect obstacles[kMax];
    int count = 0;
    for (int i = 0; i < reservedCount && count < kMax - 1; i++)
        obstacles[count++] = CGRectInset(reserved[i], -gap, -gap);
    if (avoid) obstacles[count++] = CGRectInset(*avoid, -gap, -gap);

    CGFloat maxX = MAX(margin, screen.width - dialog.width - margin);
    CGFloat maxY = MAX(margin, screen.height - dialog.height - margin);
    CGFloat homeX = SKDockClamp((screen.width - dialog.width) / 2, margin, maxX);
    CGFloat homeY = SKDockClamp((screen.height - dialog.height) / 2, margin, maxY);

    // The middle, and the spots flush against each obstacle's four sides.
    CGFloat xs[1 + 2 * kMax], ys[1 + 2 * kMax];
    int nx = 0, ny = 0;
    xs[nx++] = homeX;
    ys[ny++] = homeY;
    for (int i = 0; i < count; i++) {
        xs[nx++] = SKDockClamp(CGRectGetMinX(obstacles[i]) - dialog.width, margin, maxX);
        xs[nx++] = SKDockClamp(CGRectGetMaxX(obstacles[i]), margin, maxX);
        ys[ny++] = SKDockClamp(CGRectGetMinY(obstacles[i]) - dialog.height, margin, maxY);
        ys[ny++] = SKDockClamp(CGRectGetMaxY(obstacles[i]), margin, maxY);
    }

    CGPoint best = CGPointMake(homeX, homeY);
    CGFloat bestCover = CGFLOAT_MAX, bestDistance = CGFLOAT_MAX;
    for (int a = 0; a < nx; a++) {
        for (int b = 0; b < ny; b++) {
            CGRect box = CGRectMake(xs[a], ys[b], dialog.width, dialog.height);
            CGFloat cover = 0;
            for (int i = 0; i < count; i++) cover += SKDockCover(box, obstacles[i]);
            CGFloat dx = xs[a] - homeX, dy = ys[b] - homeY;
            CGFloat distance = dx * dx + dy * dy;
            if (cover < bestCover || (cover == bestCover && distance < bestDistance)) {
                best = CGPointMake(xs[a], ys[b]);
                bestCover = cover;
                bestDistance = distance;
            }
        }
    }
    return best;
}
