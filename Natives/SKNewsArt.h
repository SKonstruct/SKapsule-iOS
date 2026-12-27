#ifndef SKNEWSART_H
#define SKNEWSART_H

#import <UIKit/UIKit.h>

#import "SKNewsMotion.h"

/// The picture behind the news card's pages, which carry only the text. Both follow the strip's position and nothing else, so
/// the timer and a finger play the same change. The wave is SKradle's (its `eventart.frag`): it pushes the old event ahead of
/// it and lets the new one settle behind it. An event without a picture leaves the card's ground.
@interface SKNewsArtView : UIView
/// How a change that starts now would look.
@property (nonatomic, readonly) SKNewsMotion motion;
/// The strip of pages; hidden while the wave draws their text.
@property (nonatomic, weak) UIView *strip;
/// The page on the left and the one after it with their pictures' addresses (nil for none), and how far the strip is
/// between them (0 until 1).
- (void)placePage:(UIView *)page picture:(NSString *)url next:(UIView *)next picture:(NSString *)nextURL progress:(CGFloat)progress;
- (void)setImage:(UIImage *)image forURL:(NSString *)url;
/// Lets go of every picture until it is set again.
- (void)purge;
@end

#endif /* SKNEWSART_H */
