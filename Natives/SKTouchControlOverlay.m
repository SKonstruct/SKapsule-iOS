#import "SKTouchControlOverlay.h"
#import "NativeBridge.h"
#import "SKDockPlacement.h"
#import "SKGfxSettings.h"

extern void sk_input_push_key(int key, int action, int modifiers);
extern void sk_gamepad_set_virtual_active(BOOL active);
extern void sk_gamepad_set_button(int index, BOOL pressed);
extern void sk_gamepad_set_axis(int index, float value);

/// The app's accent, as in the launcher and Android: UIKit's system green and blue look like a different app bolted on.
static UIColor *SKThemeColor(void) {
    static UIColor *color;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken,
                  ^{ color = [UIColor colorWithRed:171.0 / 255.0 green:74.0 / 255.0 blue:129.0 / 255.0 alpha:1.0]; });
    return color;
}

static const CGFloat SKFloatZoneFactor = 1.5f;
static const CGFloat SKFixedReachFactor = 1.25f;
/// Holding the attack this long starts the charge pulses, then one every tick.
static const NSTimeInterval kChargeDelay = 0.4;
static const NSTimeInterval kChargeTick = 0.22;
static const CGFloat SKButtonSizeFactor = 0.8f;
static const CGFloat kEditMinOpacity = 0.85f;
static const CGFloat kEditHiddenOpacity = 0.3f;
static const CGFloat kResetConfirmWindow = 2.5f;
/// Full deflection at 60% of the visual radius, so the stick need not be pushed to the rim.
static const CGFloat kJoystickTravel = 0.6f;
/// The right stick keeps its last direction after release so the attack fires where it was aimed.
static const NSTimeInterval kAimHold = 0.2;

/// Held, the game keeps the player facing where they are, so the left stick moves them without turning them. Held by
/// the Strafe latch, and for the left stick alone while "Auto rotate player" is off (unless the right stick or a tap is
/// aiming, which must be able to turn the player), or after a tap has had a moment to turn the player, so the stick
/// cannot turn them away from what the tap aimed at. One owner for the button, so none releases what another holds.
static const int kStrafeButton = 10; // what marks the Strafe button's node; never sent
static const int kStrafeKey = 67; // GLFW_KEY_C
static const NSTimeInterval kTapSettle = 0.12;
static const NSTimeInterval kTapLinger = 0.25;
static BOOL sStrafeLatched = NO;
static BOOL sStrafeAutoRotateOff = NO;
static BOOL sStrafeLeftActive = NO;
static BOOL sStrafeRightActive = NO;
static BOOL sStrafeTapDown = NO;
static BOOL sStrafeTapSettled = NO;
static BOOL sStrafePushed = NO;
static NSInteger sStrafeTapGeneration = 0;

static BOOL SKStrafeHolding(void) {
    return sStrafeLatched || (sStrafeLeftActive && !sStrafeRightActive &&
                              ((sStrafeAutoRotateOff && !sStrafeTapDown) || sStrafeTapSettled));
}

/// The key only: a game update gave R3 to Use. PlaceHook binds the key in control schemes that leave Strafe without one.
static void SKStrafeSend(BOOL down) { sk_input_push_key(kStrafeKey, down ? 1 : 0, 0); }

static void SKStrafePush(void) {
    BOOL now = SKStrafeHolding();
    if (now == sStrafePushed) return;
    sStrafePushed = now;
    SKStrafeSend(now);
}

/// Strafe stays off briefly so the tap can turn the player, and is held after it while the left stick moves them.
void SKStrafeSetTapping(BOOL on) {
    NSInteger generation = ++sStrafeTapGeneration;
    if (on) {
        sStrafeTapDown = YES;
        sStrafeTapSettled = NO;
        SKStrafePush();
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(kTapSettle * NSEC_PER_SEC)),
                       dispatch_get_main_queue(), ^{
                         if (generation != sStrafeTapGeneration) return;
                         sStrafeTapSettled = YES;
                         SKStrafePush();
                       });
        return;
    }
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(kTapLinger * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
      if (generation != sStrafeTapGeneration) return;
      sStrafeTapDown = NO;
      sStrafeTapSettled = NO;
      SKStrafePush();
    });
}

/// After a menu interaction the game stops treating Strafe as held but our reported state never changed: release for a
/// moment and hold again.
void SKStrafeReassert(void) {
    if (!SKStrafeHolding()) return;
    SKStrafeSend(NO);
    sStrafePushed = NO;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.06 * NSEC_PER_SEC)), dispatch_get_main_queue(),
                   ^{ SKStrafePush(); });
}

static void SKEmitNode(SKControlNode *node, BOOL pressed) {
    if (node.isToggle && node.buttonCode == kStrafeButton) {
        sStrafeLatched = pressed;
        SKStrafePush();
    } else if (node.keyCode >= 0) {
        sk_input_push_key((int)node.keyCode, pressed ? 1 : 0, 0);
    } else if (node.buttonCode < 0) {
        return;
    } else if (node.isAxisTrigger) {
        sk_gamepad_set_axis((int)node.buttonCode, pressed ? 1.0f : -1.0f);
    } else {
        sk_gamepad_set_button((int)node.buttonCode, pressed);
    }
}

#pragma mark - Button glyphs

/// Vector glyphs on a 24x24 grid; path data and colours identical to Android's ControlGlyphs.kt (keep in step). Colours
/// from the game's HUD icons: attack red, buff-ring cyan for Dodge, stun-star gold for Bash; Defend a deeper blue to
/// read apart from Dodge.
static const CGFloat SKGlyphGrid = 24.0f;

@interface SKGlyph : NSObject
@property (nonatomic, copy) NSString *pathData;
@property (nonatomic, strong) UIColor *color;
@property (nonatomic, assign) BOOL tinted;
@end
@implementation SKGlyph
@end

static SKGlyph *SKGlyphForNode(NSString *nodeId) {
    static NSDictionary<NSString *, SKGlyph *> *glyphs;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
      SKGlyph * (^make)(NSString *, uint32_t, BOOL) = ^SKGlyph *(NSString *path, uint32_t rgb, BOOL tinted) {
        SKGlyph *glyph = [SKGlyph new];
        glyph.pathData = path;
        glyph.color = [UIColor colorWithRed:((rgb >> 16) & 0xFF) / 255.0
                                      green:((rgb >> 8) & 0xFF) / 255.0
                                       blue:(rgb & 0xFF) / 255.0
                                      alpha:1.0];
        glyph.tinted = tinted;
        return glyph;
      };
      glyphs = @{
          @"btn_map": make(@"M3 5.5 L8.6 3 L8.6 18.5 L3 21 Z M9.4 3 L14.6 5.5 L14.6 21 L9.4 18.5 Z "
                           @"M15.4 5.5 L21 3 L21 18.5 L15.4 21 Z",
                           0xFFFFFF, NO),
          @"btn_strafe": make(@"M2 6 L15 6 L15 3.5 L22 7.5 L15 11.5 L15 9 L2 9 Z "
                              @"M22 15 L9 15 L9 12.5 L2 16.5 L9 20.5 L9 18 L22 18 Z",
                              0xFFFFFF, NO),
          @"btn_defend":
              make(@"M12 2 L20 5 L20 11 C20 16.5 16.5 20.5 12 22 C7.5 20.5 4 16.5 4 11 L4 5 Z", 0x3B82F6, YES),
          @"btn_attack": make(@"M19.4 4.6 L18.6 8.7 L11.5 15.7 L8.3 12.5 L15.3 5.4 Z "
                              @"M5.8 10.0 L14.0 18.2 L12.3 19.9 L4.1 11.7 Z "
                              @"M7.3 15.0 L9.0 16.7 L6.5 19.2 L4.8 17.5 Z "
                              @"M4.2 16.9 L7.1 19.8 L6.0 21.0 L3.0 18.0 Z",
                              0xEB2121, YES),
          @"btn_dodge": make(@"M3 5 L10 12 L3 19 L6.6 19 L13.6 12 L6.6 5 Z "
                             @"M11 5 L18 12 L11 19 L14.6 19 L21.6 12 L14.6 5 Z",
                             0x28D9FF, YES),
          @"btn_shieldbash": make(@"M12.0 1.5 L14.6 8.4 L22.0 8.8 L16.2 13.4 L18.2 20.5 L12.0 16.4 "
                                  @"L5.8 20.5 L7.8 13.4 L2.0 8.8 L9.4 8.4 Z",
                                  0xFEB200, YES),
      };
    });
    return glyphs[nodeId];
}

static UIBezierPath *SKGlyphPath(NSString *data) {
    UIBezierPath *path = [UIBezierPath bezierPath];
    NSRegularExpression *token = [NSRegularExpression regularExpressionWithPattern:@"[MLCZ]|-?[0-9]*\\.?[0-9]+"
                                                                           options:0
                                                                             error:nil];
    NSMutableArray<NSString *> *tokens = [NSMutableArray array];
    for (NSTextCheckingResult *match in [token matchesInString:data options:0 range:NSMakeRange(0, data.length)]) {
        [tokens addObject:[data substringWithRange:match.range]];
    }
    __block NSUInteger i = 0;
    CGFloat (^num)(void) = ^CGFloat { return i < tokens.count ? tokens[i++].doubleValue : 0; };
    while (i < tokens.count) {
        NSString *cmd = tokens[i++];
        if ([cmd isEqualToString:@"M"]) {
            CGFloat x = num(), y = num();
            [path moveToPoint:CGPointMake(x, y)];
        } else if ([cmd isEqualToString:@"L"]) {
            CGFloat x = num(), y = num();
            [path addLineToPoint:CGPointMake(x, y)];
        } else if ([cmd isEqualToString:@"C"]) {
            CGFloat x1 = num(), y1 = num(), x2 = num(), y2 = num(), x = num(), y = num();
            [path addCurveToPoint:CGPointMake(x, y)
                    controlPoint1:CGPointMake(x1, y1)
                    controlPoint2:CGPointMake(x2, y2)];
        } else if ([cmd isEqualToString:@"Z"]) {
            [path closePath];
        }
    }
    return path;
}

#pragma mark - Base control

@interface SKControlView : UIView
@property (nonatomic, strong) SKControlNode *node;
@property (nonatomic, assign) BOOL selectedForEdit;
@property (nonatomic, strong) CAShapeLayer *outline;
- (instancetype)initWithNode:(SKControlNode *)node;
- (void)releaseInput;
@end

@implementation SKControlView

- (instancetype)initWithNode:(SKControlNode *)node {
    self = [super initWithFrame:CGRectZero];
    if (!self) return nil;
    _node = node;
    self.opaque = NO;
    self.backgroundColor = UIColor.clearColor;
    self.multipleTouchEnabled = NO;

    _outline = [CAShapeLayer layer];
    _outline.fillColor = UIColor.clearColor.CGColor;
    _outline.lineWidth = 4.0f;
    _outline.lineDashPattern = @[@10, @10];
    _outline.hidden = YES;
    [self.layer addSublayer:_outline];
    return self;
}

- (void)setSelectedForEdit:(BOOL)selectedForEdit {
    _selectedForEdit = selectedForEdit;
    self.outline.strokeColor = (selectedForEdit ? UIColor.yellowColor : UIColor.grayColor).CGColor;
}

- (void)layoutSubviews {
    [super layoutSubviews];
    self.outline.frame = self.bounds;
    self.outline.path = [UIBezierPath bezierPathWithRect:self.bounds].CGPath;
}

- (void)releaseInput {
}

@end

#pragma mark - Haptics

static void SKHaptic(SKControlNode *node, UIImpactFeedbackStyle style) {
    if (node.hapticsOff || !SKHapticsEnabled() || SKLowPowerMode()) return;
    static NSMutableDictionary<NSNumber *, UIImpactFeedbackGenerator *> *generators;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ generators = [NSMutableDictionary new]; });
    UIImpactFeedbackGenerator *generator = generators[@(style)];
    if (!generator) generators[@(style)] = generator = [[UIImpactFeedbackGenerator alloc] initWithStyle:style];
    [generator impactOccurred];
    [generator prepare];
}

static BOOL SKInCombat(void) { return [SKNativeBridge combatState] != 0; }

#pragma mark - Button

@interface SKButtonControl : SKControlView
@end

@implementation SKButtonControl {
    UILabel *_label;
    SKGlyph *_glyph;
    CAShapeLayer *_glyphLayer;
    UIBezierPath *_glyphPath;
    BOOL _pressed;
    BOOL _toggledOn;
}

- (instancetype)initWithNode:(SKControlNode *)node {
    self = [super initWithNode:node];
    if (!self) return nil;
    self.layer.borderWidth = 1.0f;
    self.layer.borderColor = [UIColor colorWithWhite:1 alpha:0.28].CGColor;

    _glyph = SKGlyphForNode(node.nodeId);
    if (_glyph) {
        _glyphPath = SKGlyphPath(_glyph.pathData);
        _glyphLayer = [CAShapeLayer layer];
        _glyphLayer.fillColor = _glyph.color.CGColor;
        _glyphLayer.fillRule = kCAFillRuleNonZero;
        [self.layer addSublayer:_glyphLayer];
        if (_glyph.tinted) self.layer.borderColor = [_glyph.color colorWithAlphaComponent:0.6].CGColor;
    }

    _label = [[UILabel alloc] initWithFrame:CGRectZero];
    _label.hidden = _glyph != nil;
    _label.text = node.label;
    _label.textColor = UIColor.whiteColor;
    _label.textAlignment = NSTextAlignmentCenter;
    _label.numberOfLines = 2;
    _label.adjustsFontSizeToFitWidth = YES;
    _label.minimumScaleFactor = 0.65f;
    _label.font = [UIFont systemFontOfSize:13 weight:UIFontWeightSemibold];
    [self addSubview:_label];
    [self refreshFill];
    return self;
}

- (void)layoutSubviews {
    [super layoutSubviews];
    _label.frame = self.bounds;
    CGFloat size = MIN(self.bounds.size.width, self.bounds.size.height);
    self.layer.cornerRadius = size * 0.24f;
    if (_glyphLayer) {
        CGFloat glyphSize = size * 0.56f;
        CGFloat scale = glyphSize / SKGlyphGrid;
        UIBezierPath *placed = [_glyphPath copy];
        [placed applyTransform:CGAffineTransformMakeScale(scale, scale)];
        [placed applyTransform:CGAffineTransformMakeTranslation((self.bounds.size.width - glyphSize) * 0.5f,
                                                                (self.bounds.size.height - glyphSize) * 0.5f)];
        [CATransaction begin];
        [CATransaction setDisableActions:YES];
        _glyphLayer.frame = self.bounds;
        _glyphLayer.path = placed.CGPath;
        [CATransaction commit];
    }
}

- (void)refreshFill {
    BOOL lit = _pressed || _toggledOn;
    if (_glyph.tinted) {
        CGFloat r, g, b, a;
        [_glyph.color getRed:&r green:&g blue:&b alpha:&a];
        CGFloat wash = lit ? 0.50 : 0.20, base = 0.12;
        self.backgroundColor = [UIColor colorWithRed:base * (1 - wash) + r * wash
                                               green:base * (1 - wash) + g * wash
                                                blue:base * (1 - wash) + b * wash
                                               alpha:lit ? 0.85 : 0.65];
        return;
    }
    self.backgroundColor = [UIColor colorWithWhite:(lit ? 0.48 : 0.12) alpha:(lit ? 0.80 : 0.60)];
}

- (void)touchesBegan:(NSSet<UITouch *> *)touches withEvent:(UIEvent *)event {
    _pressed = YES;
    if (self.node.isToggle) {
        _toggledOn = !_toggledOn;
        SKHaptic(self.node, _toggledOn ? UIImpactFeedbackStyleMedium : UIImpactFeedbackStyleLight);
        SKEmitNode(self.node, _toggledOn);
    } else {
        SKHaptic(self.node, UIImpactFeedbackStyleLight);
        SKEmitNode(self.node, YES);
    }
    [self refreshFill];
}

- (void)touchesEnded:(NSSet<UITouch *> *)touches withEvent:(UIEvent *)event {
    _pressed = NO;
    if (!self.node.isToggle) SKEmitNode(self.node, NO);
    [self refreshFill];
}

- (void)touchesCancelled:(NSSet<UITouch *> *)touches withEvent:(UIEvent *)event {
    [self touchesEnded:touches withEvent:event];
}

- (void)releaseInput {
    if (_pressed || _toggledOn) {
        _pressed = _toggledOn = NO;
        SKEmitNode(self.node, NO);
        [self refreshFill];
    }
}

@end

#pragma mark - Joystick

@interface SKJoystickControl : SKControlView
/// The view is the larger zone the stick moves in, so the overlay says how big the stick inside it is.
@property (nonatomic, assign) CGFloat stickRadius;
@end

@implementation SKJoystickControl {
    CGPoint _knob;
    CGPoint _base;
    BOOL _dragging;
    NSInteger _aimGeneration;
    int _axisX;
    int _axisY;
    /// Right stick: this press holds the trigger, so its release must let go of it.
    BOOL _charging;
    BOOL _charged;
    NSInteger _chargeGeneration;
}

- (void)setStickRadius:(CGFloat)stickRadius {
    _stickRadius = stickRadius;
    [self setNeedsDisplay];
}

- (CGFloat)radius {
    if (_stickRadius > 0) return _stickRadius;
    return MIN(self.bounds.size.width, self.bounds.size.height) * 0.5f;
}

- (CGPoint)middle {
    return CGPointMake(CGRectGetMidX(self.bounds), CGRectGetMidY(self.bounds));
}

- (CGPoint)placeBase:(CGPoint)point {
    CGFloat r = [self radius];
    CGFloat x = MIN(MAX(point.x, r), MAX(r, self.bounds.size.width - r));
    CGFloat y = MIN(MAX(point.y, r), MAX(r, self.bounds.size.height - r));
    CGPoint moved = CGPointMake(x - _base.x, y - _base.y);
    _base = CGPointMake(x, y);
    return moved;
}

- (instancetype)initWithNode:(SKControlNode *)node {
    self = [super initWithNode:node];
    if (!self) return nil;
    BOOL right = (node.type == SKControlTypeJoystickRight);
    _axisX = right ? 2 : 0;
    _axisY = right ? 3 : 1;
    return self;
}

- (BOOL)isRightStick {
    return self.node.type == SKControlTypeJoystickRight;
}

/// A fixed stick takes a touch a little outside its circle, not in the corners of its box.
- (BOOL)pointInside:(CGPoint)point withEvent:(UIEvent *)event {
    if (!self.node.isFixed) return [super pointInside:point withEvent:event];
    CGPoint middle = [self middle];
    return hypot(point.x - middle.x, point.y - middle.y) <= self.bounds.size.width * 0.5f;
}

- (void)layoutSubviews {
    [super layoutSubviews];
    if (!_dragging) {
        _base = [self middle];
        _knob = _base;
    }
    [self setNeedsDisplay];
}

- (void)drawRect:(CGRect)rect {
    CGFloat radius = [self radius];
    BOOL fixed = self.node.isFixed;

    // The zone a floating stick may start in, always shown so the player knows where to put a thumb.
    if (!fixed) {
        CGRect zone = CGRectInset(self.bounds, 0.5f, 0.5f);
        UIBezierPath *square = [UIBezierPath bezierPathWithRoundedRect:zone
                                                          cornerRadius:MIN(zone.size.width, zone.size.height) * 0.12f];
        [[UIColor colorWithWhite:0.12 alpha:0.40] setFill];
        [square fill];
        [[UIColor colorWithWhite:1 alpha:0.28] setStroke];
        square.lineWidth = 1;
        [square stroke];
    }

    UIBezierPath *base = [UIBezierPath bezierPathWithArcCenter:_base
                                                        radius:radius - 2
                                                    startAngle:0
                                                      endAngle:M_PI * 2
                                                     clockwise:YES];
    BOOL ghost = !fixed && !_dragging;
    [[UIColor colorWithWhite:0.12 alpha:ghost ? 0.19 : 0.40] setFill];
    [base fill];

    if (ghost) return;
    UIBezierPath *knob = [UIBezierPath bezierPathWithArcCenter:_knob
                                                        radius:radius * 0.40f
                                                    startAngle:0
                                                      endAngle:M_PI * 2
                                                     clockwise:YES];
    [[UIColor colorWithWhite:0.62 alpha:0.80] setFill];
    [knob fill];
}

- (void)updateForTouch:(UITouch *)touch {
    CGFloat radius = [self radius];
    CGFloat maxDistance = radius * kJoystickTravel;
    CGPoint point = [touch locationInView:self];

    // Past its travel the base is dragged along so the thumb never runs out of room; kept inside the zone.
    if (maxDistance > 0 && !self.node.isFixed) {
        CGFloat ex = point.x - _base.x, ey = point.y - _base.y;
        CGFloat d = hypot(ex, ey);
        if (d > maxDistance) {
            CGFloat pull = (d - maxDistance) / d;
            [self placeBase:CGPointMake(_base.x + ex * pull, _base.y + ey * pull)];
        }
    }

    CGPoint centre = _base;

    CGFloat dx = point.x - centre.x;
    CGFloat dy = point.y - centre.y;
    CGFloat distance = hypot(dx, dy);
    if (distance > maxDistance && distance > 0) {
        CGFloat angle = atan2(dy, dx);
        dx = cos(angle) * maxDistance;
        dy = sin(angle) * maxDistance;
    }
    _knob = CGPointMake(centre.x + dx, centre.y + dy);
    [self setNeedsDisplay];

    if (maxDistance <= 0) return;  // degenerate bounds would push NaN into the axis

    // No deadzone: the stick rests exactly at centre untouched, and one would eat small deliberate movements.
    sk_gamepad_set_axis(_axisX, (float)(dx / maxDistance));
    sk_gamepad_set_axis(_axisY, (float)(dy / maxDistance));
}

- (void)touchesBegan:(NSSet<UITouch *> *)touches withEvent:(UIEvent *)event {
    _dragging = YES;
    SKHaptic(self.node, UIImpactFeedbackStyleSoft);
    _aimGeneration++;
    if (self.isRightStick) {
        sStrafeRightActive = YES;
    } else {
        sStrafeLeftActive = YES;
    }
    SKStrafePush();
    if (self.node.isFixed) {
        _base = [self middle];
    } else {
        [self placeBase:[touches.anyObject locationInView:self]];
    }
    [self updateForTouch:touches.anyObject];
    // Right stick doubles as attack: holding it charges, a tap fires. Aim first, so the first attack goes where the
    // thumb landed.
    if (self.isRightStick && !self.node.aimOnly) {
        _charging = YES;
        _charged = NO;
        sk_gamepad_set_axis(5, 1.0f);
        if (SKInCombat()) [self schedulePulse:++_chargeGeneration after:kChargeDelay];
    }
}

- (void)schedulePulse:(NSInteger)generation after:(NSTimeInterval)delay {
    __weak typeof(self) weakSelf = self;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(delay * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
      typeof(self) strongSelf = weakSelf;
      if (!strongSelf || strongSelf->_chargeGeneration != generation || !strongSelf.window || !SKInCombat() ||
          UIApplication.sharedApplication.applicationState != UIApplicationStateActive)
          return;
      SKHaptic(strongSelf.node, strongSelf->_charged ? UIImpactFeedbackStyleLight : UIImpactFeedbackStyleHeavy);
      strongSelf->_charged = YES;
      [strongSelf schedulePulse:generation after:kChargeTick];
    });
}

/// Lets go of the trigger if this stick holds it: an aim-only press must not cancel the Attack button's charge.
- (void)endCharge {
    if (!_charging) return;
    _charging = _charged = NO;
    _chargeGeneration++;
    sk_gamepad_set_axis(5, -1.0f);
}

- (void)touchesMoved:(NSSet<UITouch *> *)touches withEvent:(UIEvent *)event {
    if (_dragging) [self updateForTouch:touches.anyObject];
}

- (void)touchesEnded:(NSSet<UITouch *> *)touches withEvent:(UIEvent *)event {
    if (!_dragging) return;
    if (_charged) SKHaptic(self.node, UIImpactFeedbackStyleRigid);
    [self finishTouch];
}

- (void)finishTouch {
    _dragging = NO;
    _base = [self middle];
    _knob = _base;
    [self setNeedsDisplay];

    if (self.isRightStick) {
        [self endCharge];
        NSInteger generation = ++_aimGeneration;
        __weak typeof(self) weakSelf = self;
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(kAimHold * NSEC_PER_SEC)), dispatch_get_main_queue(),
                       ^{
                         typeof(self) strongSelf = weakSelf;
                         if (strongSelf && strongSelf->_aimGeneration == generation) [strongSelf zeroAxes];
                       });
    } else {
        [self zeroAxes];
    }
}

- (void)touchesCancelled:(NSSet<UITouch *> *)touches withEvent:(UIEvent *)event {
    if (_dragging) [self finishTouch];
}

- (void)zeroAxes {
    sk_gamepad_set_axis(_axisX, 0.0f);
    sk_gamepad_set_axis(_axisY, 0.0f);
    // The right stick zeroes after its aim hold, so Strafe stays off until the released attack has gone where it was
    // aimed.
    if (self.isRightStick) {
        sStrafeRightActive = NO;
    } else {
        sStrafeLeftActive = NO;
    }
    SKStrafePush();
}

- (void)releaseInput {
    _dragging = NO;
    _aimGeneration++;
    [self zeroAxes];
    [self endCharge];
    _base = [self middle];
    _knob = _base;
    [self setNeedsDisplay];
}

@end


#pragma mark - Overlay

@implementation SKTouchControlOverlay {
    NSMutableArray<SKControlView *> *_controls;
    SKControlView *_selected;

    UIView *_panel;
    UISwitch *_enableSwitch;
    UISlider *_opacitySlider;
    UILabel *_opacityLabel;
    UISlider *_resolutionSlider;
    UILabel *_resolutionLabel;
    UISwitch *_autoRotateSwitch;
    UIView *_autoRotateRow;
    UISwitch *_floatingSwitch;
    UIView *_floatingRow;
    UISwitch *_attackSwitch;
    UISwitch *_hapticsSwitch;
    UIView *_attackRow;
    UILabel *_scaleLabel;
    UIButton *_resetButton;
    UIButton *_layoutsButton;
    UIView *_resetDot;
    UIStackView *_panelStack;
    UISwitch *_fpsSwitch;
    UISwitch *_cursorSwitch;
    UISwitch *_avoidEdgesSwitch;
    UISlider *_sharpenSlider;
    UILabel *_sharpenLabel;
    UISwitch *_hudSwitch;
    UISwitch *_unlockSwitch;
    UISwitch *_fxSwitch;
    UISlider *_fxQualitySlider;
    UILabel *_fxQualityLabel;
    UIView *_nodeSection;
    UILabel *_nodeTitle;
    UISwitch *_visibleSwitch;
    UISlider *_scaleSlider;
    UIStackView *_nodeStack;
    UISegmentedControl *_tabs;
    NSInteger _page;

    BOOL _resetArmed;
    CGPoint _dragOffset;
    SKControlView *_dragging;
}

- (instancetype)initWithFrame:(CGRect)frame {
    self = [super initWithFrame:frame];
    if (!self) return nil;
    _layout = [SKTouchLayout loadLayout];
    _layout.actionBarVisible = [SKNativeBridge combatState] != 0;
    _controls = [NSMutableArray array];
    self.opaque = NO;

    for (SKControlNode *node in _layout.nodes) {
        SKControlView *view = (node.type == SKControlTypeButton) ? [[SKButtonControl alloc] initWithNode:node]
                                                                 : [[SKJoystickControl alloc] initWithNode:node];
        [_controls addObject:view];
        [self addSubview:view];
    }
    [self buildPanel];
    [self applyAppearance];
    return self;
}

/// Play mode: transparent to touches so taps in the gaps reach the GL surface; edit mode: swallows everything to drag.
- (UIView *)hitTest:(CGPoint)point withEvent:(UIEvent *)event {
    UIView *hit = [super hitTest:point withEvent:event];
    if (self.editing) return hit ?: self;
    // A stick's view is its zone, hit like any control; buttons are added after, so one over the zone wins. Else it
    // falls through.
    return hit == self ? nil : hit;
}

- (void)layoutSubviews {
    [super layoutSubviews];
    CGFloat width = self.bounds.size.width;
    CGFloat height = self.bounds.size.height;
    CGFloat baseJoystick = width * 0.135f;
    CGFloat baseButton = width * SKButtonWidthPercent;

    for (SKControlView *view in _controls) {
        SKControlNode *node = view.node;
        CGFloat base = (node.type == SKControlTypeButton) ? baseButton * SKButtonSizeFactor : baseJoystick;
        CGFloat size = base * node.scale;
        if ([view isKindOfClass:SKJoystickControl.class]) {
            // A fixed stick's box is only a little larger than its circle.
            CGFloat factor = node.isFixed ? SKFixedReachFactor : SKFloatZoneFactor;
            CGFloat zone = MIN(MIN(size * factor, height * 0.62f), width * 0.36f);
            CGFloat half = zone * 0.5f;
            ((SKJoystickControl *)view).stickRadius = MIN(size * 0.5f, half);
            view.bounds = CGRectMake(0, 0, zone, zone);
            view.center = CGPointMake(MIN(MAX(width * node.xPercent, half), MAX(half, width - half)),
                                      MIN(MAX(height * node.yPercent, half), MAX(half, height - half)));
            continue;
        }
        view.bounds = CGRectMake(0, 0, size, size);
        view.center = CGPointMake(width * node.xPercent, height * node.yPercent);
    }

    // Centred, clear of the chrome row (its right edge is kChromeKeyboardX plus half a 44 pt button, then a gap).
    CGFloat tabsWidth = MIN(210.0f, width - 180.0f);
    CGFloat tabsLeft = MAX((width - tabsWidth) * 0.5f, width * 0.3563f + 22.0f + 12.0f);
    _tabs.frame = CGRectMake(MIN(tabsLeft, width - tabsWidth - 150.0f), 10, tabsWidth, 32);
    CGFloat top = CGRectGetMaxY(_tabs.frame) + 10;

    // Height comes from its stack's constraints; sizeToFit returns the frame unchanged for an autoresizing-sized panel.
    CGFloat panelWidth = MIN(320.0f, width - 40.0f);
    CGFloat contentHeight = [_panelStack systemLayoutSizeFittingSize:CGSizeMake(panelWidth - 32.0f, 0)
                                       withHorizontalFittingPriority:UILayoutPriorityRequired
                                             verticalFittingPriority:UILayoutPriorityFittingSizeLevel]
                                .height +
                            32.0f;
    CGFloat room = height - top - 12.0f;
    CGFloat panelHeight = MIN(contentHeight, room);
    _panel.frame = CGRectMake((width - panelWidth) * 0.5f, top + (room - panelHeight) * 0.5f, panelWidth, panelHeight);

    [self dockNodePanel];
}

- (void)dockNodePanel {
    if (_nodeSection.hidden || !_selected) return;
    CGFloat width = self.bounds.size.width, height = self.bounds.size.height;
    CGFloat dialogWidth = MIN(240.0f, width - 24.0f);
    CGFloat dialogHeight = [_nodeStack systemLayoutSizeFittingSize:CGSizeMake(dialogWidth - 24.0f, 0)
                                     withHorizontalFittingPriority:UILayoutPriorityRequired
                                           verticalFittingPriority:UILayoutPriorityFittingSizeLevel]
                               .height +
                           24.0f;
    CGRect reserved[2] = {CGRectInset(_tabs.frame, -8, -8), CGRectMake(width - 150, 0, 150, 64)};
    CGRect control = _selected.frame;
    CGPoint origin =
        SKDockPlace(CGSizeMake(width, height), CGSizeMake(dialogWidth, dialogHeight), &control, reserved, 2, 12, 16);
    _nodeSection.frame = CGRectMake(origin.x, origin.y, dialogWidth, dialogHeight);
}

/** Outside a level only the sticks and ESC stay (the only way out of a menu without a keyboard); the editor shows every
 * button. */
- (BOOL)isHiddenByShowButtons:(SKControlNode *)node {
    return !_layout.actionBarVisible && !self.editing && node.type == SKControlTypeButton &&
           ![node.nodeId isEqualToString:@"btn_esc"];
}

- (void)applyCombatState:(int)state {
    BOOL show = state != 0;
    if (_layout.actionBarVisible == show) return;
    _layout.actionBarVisible = show;
    // Strafe's latch has no later tap to release it once its button is hidden.
    if (!show) {
        for (SKControlView *view in _controls) {
            if (view.node.type == SKControlTypeButton) [view releaseInput];
        }
    }
    [self applyAppearance];
}

- (BOOL)controlsEnabled {
    return _layout.controlsEnabled;
}

- (void)showSettingsPage {
    if (_editing) [self showPage:1];
}

- (BOOL)toggleControlsEnabled {
    _layout.controlsEnabled = !_layout.controlsEnabled;
    _enableSwitch.on = _layout.controlsEnabled;
    [self applyAppearance];
    return _layout.controlsEnabled;
}

- (void)alwaysShowControls {
    _layout.controlsEnabled = YES;
    _enableSwitch.superview.hidden = YES;
    [self applyAppearance];
}

- (void)applyAppearance {
    BOOL editLook = self.editing && _page == 0;
    for (SKControlView *view in _controls) {
        SKControlNode *node = view.node;
        if (editLook) {
            view.hidden = NO;
            BOOL shown = node.visible && ![self isHiddenByShowButtons:node];
            view.alpha = shown ? MAX(_layout.globalOpacity, kEditMinOpacity) : kEditHiddenOpacity;
            view.outline.hidden = NO;
        } else {
            BOOL up = _layout.controlsEnabled || [node.nodeId isEqualToString:@"btn_esc"];
            view.hidden = !(up && node.visible && ![self isHiddenByShowButtons:node]);
            view.alpha = _layout.globalOpacity;
            view.outline.hidden = YES;
        }
        view.userInteractionEnabled = !self.editing;
    }
    // SK reads the virtual pad only while it reports connected: this gate disables the controls rather than hiding
    // them.
    sk_gamepad_set_virtual_active(_layout.controlsEnabled);
    [self syncFacingLock];

    if ([self.delegate respondsToSelector:@selector(touchOverlayDidChangeAppearance:)]) {
        [self.delegate touchOverlayDidChangeAppearance:self];
    }
    if (!_layout.controlsEnabled) {
        for (SKControlView *view in _controls) [view releaseInput];
    }
}

#pragma mark Edit mode

- (CGFloat)effectiveOpacity {
    BOOL arranging = self.editing && _page == 0;
    return arranging ? MAX(_layout.globalOpacity, kEditMinOpacity) : _layout.globalOpacity;
}

- (void)toggleEditMode {
    // A control held when the mode flips stops receiving touches: release it or its input stays latched in the gamepad
    // mailbox.
    for (SKControlView *view in _controls) [view releaseInput];
    _editing = !_editing;
    _tabs.hidden = !_editing;
    if (!_editing) {
        [self selectControl:nil];
        [_layout save];
    }
    [self showPage:0];
}

/// 0 = Edit, 1 = Settings; the panel and the selected control's dialog are never up together.
- (void)showPage:(NSInteger)page {
    [self refreshGfxPanel];  // Low Power Mode may have changed since
    _page = page;
    _tabs.selectedSegmentIndex = page;
    [self updateResetButton];
    _panel.hidden = !(_editing && page == 1);
    if (page == 1) [self selectControl:nil];
    _nodeSection.hidden = !(_editing && page == 0 && _selected);
    [self applyAppearance];
    [self setNeedsLayout];
}

- (void)onTabChanged {
    [self showPage:_tabs.selectedSegmentIndex];
}

- (void)selectControl:(SKControlView *)control {
    _selected.selectedForEdit = NO;
    _selected = control;
    _selected.selectedForEdit = YES;

    _nodeSection.hidden = !(_editing && _page == 0 && control);
    if (control) {
        _nodeTitle.text = [NSString
            stringWithFormat:@"Settings: %@", control.node.label.length ? control.node.label : control.node.nodeId];
        _visibleSwitch.on = control.node.visible;
        _autoRotateRow.hidden = control.node.type != SKControlTypeJoystickLeft;
        _autoRotateSwitch.on = control.node.autoRotate;
        _floatingRow.hidden = control.node.type == SKControlTypeButton;
        _floatingSwitch.on = !control.node.isFixed;
        _attackRow.hidden = control.node.type != SKControlTypeJoystickRight;
        _attackSwitch.on = !control.node.aimOnly;
        _hapticsSwitch.on = !control.node.hapticsOff;
        _scaleSlider.value = control.node.scale;
        [self refreshScaleLabel];
    }
    [self setNeedsLayout];
}

- (SKControlView *)controlAtPoint:(CGPoint)point {
    for (SKControlView *view in _controls.reverseObjectEnumerator) {
        if (CGRectContainsPoint(view.frame, point)) return view;
    }
    return nil;
}

- (void)touchesBegan:(NSSet<UITouch *> *)touches withEvent:(UIEvent *)event {
    if (!self.editing || _page != 0) return;
    CGPoint point = [touches.anyObject locationInView:self];
    // Only panels on screen swallow a tap: a hidden one keeps its frame, and the Settings panel's is where most
    // bottom-row buttons sit.
    if (!_panel.hidden && CGRectContainsPoint(_panel.frame, point)) return;
    if (!_nodeSection.hidden && CGRectContainsPoint(_nodeSection.frame, point)) return;

    SKControlView *hit = [self controlAtPoint:point];
    [self selectControl:hit];
    _dragging = hit;
    if (hit) _dragOffset = CGPointMake(point.x - hit.center.x, point.y - hit.center.y);
}

- (void)touchesMoved:(NSSet<UITouch *> *)touches withEvent:(UIEvent *)event {
    if (!self.editing || !_dragging) return;
    CGPoint point = [touches.anyObject locationInView:self];
    CGFloat halfWidth = _dragging.bounds.size.width * 0.5f;
    CGFloat halfHeight = _dragging.bounds.size.height * 0.5f;
    CGFloat x = MIN(MAX(point.x - _dragOffset.x, halfWidth), self.bounds.size.width - halfWidth);
    CGFloat y = MIN(MAX(point.y - _dragOffset.y, halfHeight), self.bounds.size.height - halfHeight);
    _dragging.center = CGPointMake(x, y);
    _dragging.node.xPercent = x / self.bounds.size.width;
    _dragging.node.yPercent = y / self.bounds.size.height;
}

- (void)touchesEnded:(NSSet<UITouch *> *)touches withEvent:(UIEvent *)event {
    _dragging = nil;
    [self setNeedsLayout];  // re-dock the dialog for the control's new spot
}

- (void)touchesCancelled:(NSSet<UITouch *> *)touches withEvent:(UIEvent *)event {
    _dragging = nil;
    [self setNeedsLayout];
}

#pragma mark Panel

- (UILabel *)panelLabel:(NSString *)text {
    UILabel *label = [[UILabel alloc] initWithFrame:CGRectZero];
    label.text = text;
    label.textColor = UIColor.whiteColor;
    label.font = [UIFont systemFontOfSize:14 weight:UIFontWeightMedium];
    return label;
}

- (UIView *)rowWithLabel:(NSString *)text control:(UIView *)control {
    UILabel *label = [self panelLabel:text];
    label.adjustsFontSizeToFitWidth = YES;  // some translations are wider than the panel leaves beside a switch
    label.minimumScaleFactor = 0.75;
    [label setContentCompressionResistancePriority:UILayoutPriorityDefaultLow forAxis:UILayoutConstraintAxisHorizontal];
    UIStackView *row = [[UIStackView alloc] initWithArrangedSubviews:@[label, control]];
    row.axis = UILayoutConstraintAxisHorizontal;
    row.distribution = UIStackViewDistributionFill;
    row.spacing = 12;
    return row;
}

/// Title (with the value) and a reset-to-default icon above a full-width slider.
- (UIView *)sliderBlockWithLabel:(UILabel *)label slider:(UISlider *)slider reset:(SEL)reset {
    UIButton *button = [UIButton buttonWithType:UIButtonTypeSystem];
    [button setImage:[UIImage systemImageNamed:@"arrow.counterclockwise"] forState:UIControlStateNormal];
    button.tintColor = UIColor.whiteColor;
    button.accessibilityLabel = NSLocalizedString(@"Reset to default", nil);
    [button addTarget:self action:reset forControlEvents:UIControlEventTouchUpInside];
    button.translatesAutoresizingMaskIntoConstraints = NO;
    [NSLayoutConstraint activateConstraints:@[
        [button.widthAnchor constraintEqualToConstant:36],
        [button.heightAnchor constraintEqualToConstant:36],
    ]];
    [label setContentHuggingPriority:UILayoutPriorityDefaultLow forAxis:UILayoutConstraintAxisHorizontal];
    UIStackView *header = [[UIStackView alloc] initWithArrangedSubviews:@[label, button]];
    header.axis = UILayoutConstraintAxisHorizontal;
    header.alignment = UIStackViewAlignmentCenter;
    header.spacing = 8;
    UIStackView *block = [[UIStackView alloc] initWithArrangedSubviews:@[header, slider]];
    block.axis = UILayoutConstraintAxisVertical;
    block.spacing = 2;
    return block;
}

- (void)styleBrandButton:(UIButton *)button filled:(BOOL)filled {
    UIColor *pink = SKThemeColor();
    button.backgroundColor = filled ? pink : UIColor.clearColor;
    button.layer.cornerRadius = 8;
    button.layer.borderWidth = 1;
    button.layer.borderColor = pink.CGColor;
    [button setTitleColor:filled ? UIColor.whiteColor
                                 : [UIColor colorWithRed:0xE0 / 255.0 green:0x8B / 255.0 blue:0xBB / 255.0 alpha:1]
                 forState:UIControlStateNormal];
    button.titleLabel.font = [UIFont systemFontOfSize:13 weight:UIFontWeightMedium];
    button.titleLabel.numberOfLines = 2;
    button.titleLabel.textAlignment = NSTextAlignmentCenter;
    button.contentEdgeInsets = UIEdgeInsetsMake(10, 8, 10, 8);
}

- (void)refreshSliderLabels {
    _opacityLabel.text = [NSString stringWithFormat:@"Opacity: %d%%", (int)lround(_layout.globalOpacity * 100)];
    _resolutionLabel.text = [NSString stringWithFormat:@"Resolution: %d%%", (int)lround(_resolutionSlider.value * 100)];
}

- (void)refreshScaleLabel {
    _scaleLabel.text = [NSString stringWithFormat:@"Scale: %.1fx", _scaleSlider.value];
}

- (void)buildPanel {
    _panel = [[UIView alloc] initWithFrame:CGRectZero];
    _panel.backgroundColor = [UIColor colorWithWhite:0 alpha:0.70];
    _panel.layer.cornerRadius = 12;
    _panel.hidden = YES;

    _enableSwitch = [UISwitch new];
    _enableSwitch.onTintColor = SKThemeColor();
    _enableSwitch.on = _layout.controlsEnabled;
    [_enableSwitch addTarget:self action:@selector(onEnableChanged) forControlEvents:UIControlEventValueChanged];

    _opacitySlider = [UISlider new];
    _opacitySlider.minimumTrackTintColor = SKThemeColor();
    _opacitySlider.minimumValue = SKMinOpacity;
    _opacitySlider.maximumValue = 1.0f;
    _opacitySlider.value = _layout.globalOpacity;
    [_opacitySlider addTarget:self action:@selector(onOpacityChanged) forControlEvents:UIControlEventValueChanged];

    _resolutionSlider = [UISlider new];
    _resolutionSlider.minimumTrackTintColor = SKThemeColor();
    _resolutionSlider.minimumValue = SKGfxMinRenderScale(SKGfxUnlockLowResolutions());
    _resolutionSlider.maximumValue = SKMaxRenderScale;
    _resolutionSlider.value = _layout.renderScale;
    // On release, not per step: each rebuilds the drawable and makes SK re-lay out its HUD.
    [_resolutionSlider addTarget:self
                          action:@selector(onResolutionCommitted)
                forControlEvents:UIControlEventTouchUpInside | UIControlEventTouchUpOutside];

    [_resolutionSlider addTarget:self action:@selector(onResolutionMoved) forControlEvents:UIControlEventValueChanged];

    _opacityLabel = [self panelLabel:@""];
    _resolutionLabel = [self panelLabel:@""];
    [self refreshSliderLabels];

    _fpsSwitch = [UISwitch new];
    _fpsSwitch.onTintColor = SKThemeColor();
    _fpsSwitch.on = SKGfxShowFps();
    [_fpsSwitch addTarget:self action:@selector(onFpsChanged) forControlEvents:UIControlEventValueChanged];

    _avoidEdgesSwitch = [UISwitch new];
    _avoidEdgesSwitch.onTintColor = SKThemeColor();
    _avoidEdgesSwitch.on = [[NSUserDefaults.standardUserDefaults objectForKey:@"avoid_screen_edges"] boolValue];
    [_avoidEdgesSwitch addTarget:self
                          action:@selector(onAvoidEdgesChanged)
                forControlEvents:UIControlEventValueChanged];

    _cursorSwitch = [UISwitch new];
    _cursorSwitch.onTintColor = SKThemeColor();
    _cursorSwitch.on = SKShowMouseCursor();
    [_cursorSwitch addTarget:self action:@selector(onCursorChanged) forControlEvents:UIControlEventValueChanged];

    _sharpenLabel = [self panelLabel:@""];
    _sharpenSlider = [UISlider new];
    _sharpenSlider.minimumTrackTintColor = SKThemeColor();
    _sharpenSlider.minimumValue = 0;
    _sharpenSlider.maximumValue = 100;
    _sharpenSlider.value = SKGfxSharpenPercent();
    [_sharpenSlider addTarget:self action:@selector(onSharpenMoved) forControlEvents:UIControlEventValueChanged];
    [_sharpenSlider addTarget:self
                       action:@selector(onSharpenCommitted)
             forControlEvents:UIControlEventTouchUpInside | UIControlEventTouchUpOutside];

    _unlockSwitch = [UISwitch new];
    _unlockSwitch.onTintColor = SKThemeColor();
    _unlockSwitch.on = SKGfxUnlockLowResolutions();
    [_unlockSwitch addTarget:self action:@selector(onUnlockChanged) forControlEvents:UIControlEventValueChanged];

    _hudSwitch = [UISwitch new];
    _hudSwitch.onTintColor = SKThemeColor();
    _hudSwitch.on = SKGfxSharpHud();
    [_hudSwitch addTarget:self action:@selector(onHudChanged) forControlEvents:UIControlEventValueChanged];

    _fxSwitch = [UISwitch new];
    _fxSwitch.onTintColor = SKThemeColor();
    _fxSwitch.on = SKGfxShaderEffects();
    [_fxSwitch addTarget:self action:@selector(onFxChanged) forControlEvents:UIControlEventValueChanged];
    _fxQualityLabel = [self panelLabel:@""];
    _fxQualitySlider = [UISlider new];
    _fxQualitySlider.minimumTrackTintColor = SKThemeColor();
    _fxQualitySlider.maximumValue = 3;
    _fxQualitySlider.value = SKGfxFxQuality();
    _fxQualitySlider.accessibilityLabel = NSLocalizedString(@"Shader quality", nil);
    [_fxQualitySlider addTarget:self action:@selector(onFxQualityMoved) forControlEvents:UIControlEventValueChanged];
    [_fxQualitySlider addTarget:self
                         action:@selector(onFxQualityCommitted)
               forControlEvents:UIControlEventTouchUpInside | UIControlEventTouchUpOutside];

    [self refreshGfxPanel];

    // The host provides the layout library (it presents the file pickers); the button stays hidden until one is set.
    _layoutsButton = [UIButton buttonWithType:UIButtonTypeCustom];
    [_layoutsButton setTitle:NSLocalizedString(@"Layouts…", nil) forState:UIControlStateNormal];
    [self styleBrandButton:_layoutsButton filled:NO];
    [_layoutsButton addTarget:self action:@selector(onLayoutsTapped) forControlEvents:UIControlEventTouchUpInside];
    _layoutsButton.hidden = (self.layoutLibraryHandler == nil);

    _resetButton = [UIButton buttonWithType:UIButtonTypeCustom];
    [_resetButton addTarget:self action:@selector(onResetTapped) forControlEvents:UIControlEventTouchUpInside];
    [self updateResetButton];

    _nodeTitle = [self panelLabel:@""];
    _visibleSwitch = [UISwitch new];
    _visibleSwitch.onTintColor = SKThemeColor();
    [_visibleSwitch addTarget:self action:@selector(onVisibleChanged) forControlEvents:UIControlEventValueChanged];
    _scaleSlider = [UISlider new];
    _scaleSlider.minimumTrackTintColor = SKThemeColor();
    _scaleSlider.minimumValue = SKMinNodeScale;
    _scaleSlider.maximumValue = SKMaxNodeScale;
    [_scaleSlider addTarget:self action:@selector(onScaleChanged) forControlEvents:UIControlEventValueChanged];
    _scaleLabel = [self panelLabel:@""];
    _autoRotateSwitch = [UISwitch new];
    _autoRotateSwitch.onTintColor = SKThemeColor();
    [_autoRotateSwitch addTarget:self
                          action:@selector(onAutoRotateChanged)
                forControlEvents:UIControlEventValueChanged];
    _autoRotateRow = [self rowWithLabel:@"Auto rotate player" control:_autoRotateSwitch];
    _autoRotateRow.hidden = YES;
    _floatingSwitch = [UISwitch new];
    _floatingSwitch.onTintColor = SKThemeColor();
    [_floatingSwitch addTarget:self action:@selector(onFloatingChanged) forControlEvents:UIControlEventValueChanged];
    _floatingRow = [self rowWithLabel:@"Floating" control:_floatingSwitch];
    _floatingRow.hidden = YES;
    _attackSwitch = [UISwitch new];
    _attackSwitch.onTintColor = SKThemeColor();
    [_attackSwitch addTarget:self action:@selector(onAttackChanged) forControlEvents:UIControlEventValueChanged];
    _attackRow = [self rowWithLabel:@"Attack when held" control:_attackSwitch];
    _attackRow.hidden = YES;
    _hapticsSwitch = [UISwitch new];
    _hapticsSwitch.onTintColor = SKThemeColor();
    [_hapticsSwitch addTarget:self action:@selector(onHapticsChanged) forControlEvents:UIControlEventValueChanged];

    _nodeStack = [[UIStackView alloc] initWithArrangedSubviews:@[
        _nodeTitle,
        [self rowWithLabel:@"Visible" control:_visibleSwitch],
        _autoRotateRow,
        _floatingRow,
        _attackRow,
        [self rowWithLabel:NSLocalizedString(@"Haptic feedback", nil) control:_hapticsSwitch],
        [self sliderBlockWithLabel:_scaleLabel slider:_scaleSlider reset:@selector(onScaleReset)],
    ]];
    _nodeStack.axis = UILayoutConstraintAxisVertical;
    _nodeStack.spacing = 8;
    _nodeStack.frame = CGRectMake(12, 12, 216, 100);
    _nodeSection = [[UIView alloc] initWithFrame:CGRectMake(0, 0, 240, 124)];
    _nodeSection.backgroundColor = [UIColor colorWithWhite:0 alpha:0.70];
    _nodeSection.layer.cornerRadius = 12;
    _nodeStack.translatesAutoresizingMaskIntoConstraints = NO;
    [_nodeSection addSubview:_nodeStack];
    [NSLayoutConstraint activateConstraints:@[
        [_nodeStack.leadingAnchor constraintEqualToAnchor:_nodeSection.leadingAnchor constant:12],
        [_nodeStack.trailingAnchor constraintEqualToAnchor:_nodeSection.trailingAnchor constant:-12],
        [_nodeStack.topAnchor constraintEqualToAnchor:_nodeSection.topAnchor constant:12],
    ]];
    _nodeSection.hidden = YES;

    _tabs = [[UISegmentedControl alloc]
        initWithItems:@[NSLocalizedString(@"Edit", nil), NSLocalizedString(@"Settings", nil)]];
    _tabs.selectedSegmentIndex = 0;
    _tabs.selectedSegmentTintColor = SKThemeColor();
    [_tabs setTitleTextAttributes:@{NSForegroundColorAttributeName: UIColor.whiteColor} forState:UIControlStateNormal];
    [_tabs setTitleTextAttributes:@{NSForegroundColorAttributeName: UIColor.whiteColor}
                         forState:UIControlStateSelected];
    _tabs.backgroundColor = [UIColor colorWithWhite:0 alpha:0.70];
    _tabs.hidden = YES;
    [_tabs addTarget:self action:@selector(onTabChanged) forControlEvents:UIControlEventValueChanged];

    UIStackView *actions = [[UIStackView alloc] initWithArrangedSubviews:@[_layoutsButton, _resetButton]];
    actions.axis = UILayoutConstraintAxisHorizontal;
    actions.distribution = UIStackViewDistributionFillEqually;
    actions.spacing = 8;

    UIStackView *stack = [[UIStackView alloc] initWithArrangedSubviews:@[
        [self rowWithLabel:@"Show Controls" control:_enableSwitch],
        [self rowWithLabel:NSLocalizedString(@"Show mouse cursor", nil) control:_cursorSwitch],
        [self rowWithLabel:@"Show FPS counter" control:_fpsSwitch],
        [self rowWithLabel:NSLocalizedString(@"Avoid screen edges", nil) control:_avoidEdgesSwitch],
        [self rowWithLabel:NSLocalizedString(@"Unlock lower resolutions", nil) control:_unlockSwitch],
        [self rowWithLabel:NSLocalizedString(@"Sharp HUD", nil) control:_hudSwitch],
        [self rowWithLabel:NSLocalizedString(@"Shader effects (experimental)", nil) control:_fxSwitch],
        [self sliderBlockWithLabel:_opacityLabel slider:_opacitySlider reset:@selector(onOpacityReset)],
        [self sliderBlockWithLabel:_resolutionLabel slider:_resolutionSlider reset:@selector(onResolutionReset)],
        [self sliderBlockWithLabel:_sharpenLabel slider:_sharpenSlider reset:@selector(onSharpenReset)],
        [self sliderBlockWithLabel:_fxQualityLabel slider:_fxQualitySlider reset:@selector(onFxQualityReset)],
        actions,
    ]];
    stack.axis = UILayoutConstraintAxisVertical;
    stack.spacing = 10;
    stack.translatesAutoresizingMaskIntoConstraints = NO;
    _panelStack = stack;
    UIScrollView *scroll = [UIScrollView new];
    scroll.translatesAutoresizingMaskIntoConstraints = NO;
    scroll.alwaysBounceVertical = NO;
    scroll.delaysContentTouches = NO;  // sliders in here must respond at once
    [_panel addSubview:scroll];
    [scroll addSubview:stack];
    [NSLayoutConstraint activateConstraints:@[
        [scroll.leadingAnchor constraintEqualToAnchor:_panel.leadingAnchor],
        [scroll.trailingAnchor constraintEqualToAnchor:_panel.trailingAnchor],
        [scroll.topAnchor constraintEqualToAnchor:_panel.topAnchor],
        [scroll.bottomAnchor constraintEqualToAnchor:_panel.bottomAnchor],
        [stack.leadingAnchor constraintEqualToAnchor:scroll.contentLayoutGuide.leadingAnchor constant:16],
        [stack.trailingAnchor constraintEqualToAnchor:scroll.contentLayoutGuide.trailingAnchor constant:-16],
        [stack.topAnchor constraintEqualToAnchor:scroll.contentLayoutGuide.topAnchor constant:16],
        [stack.bottomAnchor constraintEqualToAnchor:scroll.contentLayoutGuide.bottomAnchor constant:-16],
        [stack.widthAnchor constraintEqualToAnchor:scroll.frameLayoutGuide.widthAnchor constant:-32],
    ]];
    [self addSubview:_panel];
    [self addSubview:_nodeSection];
    [self addSubview:_tabs];
}

- (BOOL)defaultIsNewer {
    return _layout.defaultVersion < SKDefaultLayoutVersion;
}

- (void)updateResetDot {
    if (!_resetDot) {
        _resetDot = [[UIView alloc] init];
        _resetDot.backgroundColor = UIColor.whiteColor;
        _resetDot.layer.cornerRadius = 4;
        _resetDot.userInteractionEnabled = NO;
        _resetDot.translatesAutoresizingMaskIntoConstraints = NO;
        [_resetButton addSubview:_resetDot];
        [NSLayoutConstraint activateConstraints:@[
            [_resetDot.widthAnchor constraintEqualToConstant:8],
            [_resetDot.heightAnchor constraintEqualToConstant:8],
            [_resetDot.topAnchor constraintEqualToAnchor:_resetButton.topAnchor constant:6],
            [_resetDot.trailingAnchor constraintEqualToAnchor:_resetButton.trailingAnchor constant:-6],
        ]];
    }
    BOOL newer = [self defaultIsNewer];
    _resetDot.hidden = !newer;
    if (!newer) {
        [_resetDot.layer removeAllAnimations];
    } else if (![_resetDot.layer animationForKey:@"flash"]) {
        CABasicAnimation *flash = [CABasicAnimation animationWithKeyPath:@"opacity"];
        flash.fromValue = @1.0;
        flash.toValue = @0.15;
        flash.duration = 0.7;
        flash.autoreverses = YES;
        flash.repeatCount = HUGE_VALF;
        [_resetDot.layer addAnimation:flash forKey:@"flash"];
    }
}

- (void)updateResetButton {
    if (_resetArmed) return;
    BOOL newer = [self defaultIsNewer];
    [_resetButton setTitle:@"Reset Layout" forState:UIControlStateNormal];
    [self styleBrandButton:_resetButton filled:newer];
    [self updateResetDot];
}

- (void)onEnableChanged {
    _layout.controlsEnabled = _enableSwitch.on;
    [self applyAppearance];
}

- (void)onOpacityChanged {
    _layout.globalOpacity = _opacitySlider.value;
    [self refreshSliderLabels];
    [self applyAppearance];
}

- (void)onOpacityReset {
    _opacitySlider.value = _layout.globalOpacity = [SKTouchLayout defaultLayout].globalOpacity;
    [self refreshSliderLabels];
    [self applyAppearance];
}

/// Locking again lifts a scale below the floor back up and tells the game; otherwise the scale stays and only the range
/// moves.
- (void)onUnlockChanged {
    SKGfxSetUnlockLowResolutions(_unlockSwitch.on);
    float floor = SKGfxMinRenderScale(_unlockSwitch.on);
    CGFloat before = _layout.renderScale;
    _resolutionSlider.minimumValue = floor;
    if (_layout.renderScale < floor) _layout.renderScale = floor;
    _resolutionSlider.value = _layout.renderScale;
    [self refreshGfxPanel];
    if (_layout.renderScale != before) [self onResolutionCommitted];
}

- (void)onResolutionReset {
    CGFloat before = _layout.renderScale;
    _resolutionSlider.value = [SKTouchLayout defaultLayout].renderScale;
    [self refreshGfxPanel];
    if (_resolutionSlider.value != before) [self onResolutionCommitted];
}

- (void)syncFacingLock {
    BOOL lock = NO;
    for (SKControlNode *node in _layout.nodes) {
        if (node.type == SKControlTypeJoystickLeft && node.holdFacing) lock = YES;
    }
    sStrafeAutoRotateOff = lock && _layout.controlsEnabled;
    SKStrafePush();
}

- (void)onAutoRotateChanged {
    _selected.node.autoRotate = _autoRotateSwitch.on;
    [self syncFacingLock];
}

- (void)onFloatingChanged {
    _selected.node.fixedBase = _floatingSwitch.on ? @NO : @YES;
    [_selected setNeedsDisplay];
    [self setNeedsLayout];
}

- (void)onAttackChanged {
    _selected.node.aimOnly = !_attackSwitch.on;
}

- (void)onHapticsChanged {
    _selected.node.hapticsOff = !_hapticsSwitch.on;
}

- (void)onScaleReset {
    if (!_selected) return;
    CGFloat scale = 1.0f;
    for (SKControlNode *fresh in [SKTouchLayout defaultLayout].nodes) {
        if ([fresh.nodeId isEqualToString:_selected.node.nodeId]) scale = fresh.scale;
    }
    _scaleSlider.value = _selected.node.scale = scale;
    [self refreshScaleLabel];
    [self setNeedsLayout];
}

- (void)onResolutionCommitted {
    _layout.renderScale =
        MIN(MAX(_resolutionSlider.value, SKGfxMinRenderScale(SKGfxUnlockLowResolutions())), SKMaxRenderScale);
    [_layout save];
    [self.delegate touchOverlay:self didChangeRenderScale:_layout.renderScale];
}

#pragma mark Graphics

/// Greyed out at 100% resolution (needs a scene smaller than the window); the hint says what to change and what the
/// offscreen features share.
- (void)refreshGfxPanel {
    int percent = (int)lround(_sharpenSlider.value);
    _sharpenLabel.text = percent > 0 ? [NSString stringWithFormat:@"Sharpening: %d%%", percent] : @"Sharpening: off";
    [self refreshSliderLabels];
    float scale = _resolutionSlider ? _resolutionSlider.value : _layout.renderScale;
    BOOL applies = SKGfxSharpHudApplies(scale);
    _hudSwitch.enabled = applies;
    _hudSwitch.alpha = applies ? 1.0f : 0.4f;

    // Low Power Mode holds the effects back.
    _fxSwitch.enabled = !SKLowPowerMode();
    _fxSwitch.alpha = _fxSwitch.enabled ? 1.0f : 0.4f;
    _fxQualitySlider.enabled = _fxSwitch.enabled && _fxSwitch.on;
    _fxQualityLabel.alpha = _fxQualitySlider.enabled ? 1.0f : 0.4f;
    NSArray<NSString *> *names = @[
        NSLocalizedString(@"Low", @"shader quality"), NSLocalizedString(@"Medium", @"shader quality"),
        NSLocalizedString(@"High", @"shader quality"), NSLocalizedString(@"Ultra", @"shader quality")
    ];
    NSString *name = names[(NSUInteger)lroundf(_fxQualitySlider.value)];
    _fxQualityLabel.text = [NSString stringWithFormat:@"%@: %@", NSLocalizedString(@"Shader quality", nil), name];
    _fxQualitySlider.accessibilityValue = name;
}

- (void)gfxChanged {
    if ([self.delegate respondsToSelector:@selector(touchOverlayDidChangeGfx:)])
        [self.delegate touchOverlayDidChangeGfx:self];
}

- (void)onFpsChanged {
    SKGfxSetShowFps(_fpsSwitch.on);
    if ([self.delegate respondsToSelector:@selector(touchOverlay:didChangeFpsVisible:)])
        [self.delegate touchOverlay:self didChangeFpsVisible:_fpsSwitch.on];
}

- (void)onAvoidEdgesChanged {
    [NSUserDefaults.standardUserDefaults setBool:_avoidEdgesSwitch.on forKey:@"avoid_screen_edges"];
    if ([self.delegate respondsToSelector:@selector(touchOverlay:didChangeAvoidEdges:)])
        [self.delegate touchOverlay:self didChangeAvoidEdges:_avoidEdgesSwitch.on];
}

- (void)onCursorChanged {
    SKSetShowMouseCursor(_cursorSwitch.on);
    if ([self.delegate respondsToSelector:@selector(touchOverlay:didChangeCursorVisible:)])
        [self.delegate touchOverlay:self didChangeCursorVisible:_cursorSwitch.on];
}

- (void)onSharpenMoved {
    [self refreshGfxPanel];
}

- (void)onSharpenCommitted {
    SKGfxSetSharpenPercent((int)lround(_sharpenSlider.value));
    [self gfxChanged];
}

- (void)onSharpenReset {
    _sharpenSlider.value = 0;
    [self refreshGfxPanel];
    [self onSharpenCommitted];
}

- (void)onHudChanged {
    SKGfxSetSharpHud(_hudSwitch.on);
    [self gfxChanged];
}

- (void)onFxChanged {
    SKGfxSetShaderEffects(_fxSwitch.on);
    [self refreshGfxPanel];
    [self gfxChanged];
}

- (void)onFxQualityMoved {
    _fxQualitySlider.value = roundf(_fxQualitySlider.value);  // four steps
    [self refreshGfxPanel];
}

- (void)onFxQualityCommitted {
    SKGfxSetFxQuality((int)lroundf(_fxQualitySlider.value));
    [self gfxChanged];
}

- (void)onFxQualityReset {
    _fxQualitySlider.value = SKGfxDefaultFxQuality;
    [self refreshGfxPanel];
    [self onFxQualityCommitted];
}

- (void)onResolutionMoved {
    [self refreshGfxPanel];
}

- (void)onVisibleChanged {
    _selected.node.visible = _visibleSwitch.on;
    [self applyAppearance];
}

- (void)onScaleChanged {
    _selected.node.scale = _scaleSlider.value;
    [self refreshScaleLabel];
    [self setNeedsLayout];
}

- (void)onResetTapped {
    if (!_resetArmed) {
        _resetArmed = YES;
        [_resetButton setTitle:@"Tap again to confirm" forState:UIControlStateNormal];
        [self styleBrandButton:_resetButton filled:YES];
        __weak typeof(self) weakSelf = self;
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(kResetConfirmWindow * NSEC_PER_SEC)),
                       dispatch_get_main_queue(), ^{
                         typeof(self) strongSelf = weakSelf;
                         if (strongSelf && strongSelf->_resetArmed) {
                             strongSelf->_resetArmed = NO;
                             [strongSelf updateResetButton];
                         }
                       });
        return;
    }
    _resetArmed = NO;

    SKTouchLayout *defaults = [SKTouchLayout defaultLayout];
    _layout.globalOpacity = defaults.globalOpacity;
    _layout.defaultVersion = defaults.defaultVersion;
    _layout.renderScale = defaults.renderScale;
    for (SKControlNode *fresh in defaults.nodes) {
        for (SKControlView *view in _controls) {
            if (![view.node.nodeId isEqualToString:fresh.nodeId]) continue;
            view.node.xPercent = fresh.xPercent;
            view.node.yPercent = fresh.yPercent;
            view.node.scale = fresh.scale;
            view.node.visible = fresh.visible;
            view.node.holdFacing = fresh.holdFacing;
            view.node.fixedBase = fresh.fixedBase;
            view.node.aimOnly = fresh.aimOnly;
        }
    }
    [_layout save];
    [self updateResetButton];

    _opacitySlider.value = _layout.globalOpacity;
    _resolutionSlider.value = _layout.renderScale;
    [self refreshGfxPanel];
    [self selectControl:nil];
    [self applyAppearance];
    [self setNeedsLayout];
    [self.delegate touchOverlay:self didChangeRenderScale:_layout.renderScale];
}

- (void)setLayoutLibraryHandler:(void (^)(void))handler {
    _layoutLibraryHandler = [handler copy];
    _layoutsButton.hidden = (_layoutLibraryHandler == nil);
}

- (void)onLayoutsTapped {
    if (self.layoutLibraryHandler) self.layoutLibraryHandler();
}

- (void)applySharedLayout:(SKSharedLayout *)shared {
    [_layout applySharedLayout:shared];  // mutates the nodes the control views hold; the combat buttons keep following
                                         // the game
    [_layout save];

    _opacitySlider.value = _layout.globalOpacity;
    [self refreshSliderLabels];
    [self updateResetButton];
    [self selectControl:nil];
    [self applyAppearance];
    [self setNeedsLayout];
}

@end
