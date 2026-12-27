#pragma once

#import <Foundation/Foundation.h>

// How the news card turns from one event to the next. Header-only and Foundation-only so `make test` runs it; the same rule
// and cases as Android's NewsMotion (NewsArtView.kt), which also fades on systems without shaders.

typedef NS_ENUM(NSInteger, SKNewsMotion) {
    SKNewsMotionWave,   // one wave carries picture and text
    SKNewsMotionSlide,  // the plain slide, to spare the battery
    SKNewsMotionStill,  // at once; only a finger still slides the pages
};

static inline SKNewsMotion SKNewsMotionOf(BOOL reduceMotion, BOOL lowPower, BOOL shaders) {
    if (reduceMotion) return SKNewsMotionStill;
    return lowPower || !shaders ? SKNewsMotionSlide : SKNewsMotionWave;
}
