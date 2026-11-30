#import "SKTouchControls.h"
#import "SKGfxSettings.h"

// 0.6, not 0.5: at half scale a 1080p-tall device renders a 540 px surface and SK's
// own UI stops laying out -- character select never appears. 578 px worked, 540 did
// not, so the floor sits above that with room to spare.
// Fully transparent controls are unusable and there is no way back except Reset.
const CGFloat SKMinOpacity = 0.2f;
const CGFloat SKDefaultOpacity = 0.6f;
const NSInteger SKDefaultLayoutVersion = 3;

const CGFloat SKMinRenderScale = 0.6f;
const CGFloat SKMaxRenderScale = 1.0f;
const CGFloat SKMinNodeScale = 0.5f;
const CGFloat SKMaxNodeScale = 2.5f;

const CGFloat SKEscXPercent = 0.197f;
const CGFloat SKEscYPercent = 0.05f;
const CGFloat SKButtonWidthPercent = 0.067f;

static NSString *const kDefaultsKey = @"touch_controls_layout";

static NSString *SKControlTypeToString(SKControlType type) {
    switch (type) {
        case SKControlTypeJoystickLeft:  return @"JOYSTICK_LEFT";
        case SKControlTypeJoystickRight: return @"JOYSTICK_RIGHT";
        default:                         return @"BUTTON";
    }
}

static SKControlType SKControlTypeFromString(NSString *string) {
    if ([string isEqualToString:@"JOYSTICK_LEFT"])  return SKControlTypeJoystickLeft;
    if ([string isEqualToString:@"JOYSTICK_RIGHT"]) return SKControlTypeJoystickRight;
    return SKControlTypeButton;
}

@implementation SKControlNode

- (instancetype)init {
    self = [super init];
    if (self) {
        _scale = 1.0f;
        _visible = YES;
        _buttonCode = -1;
        _keyCode = -1;
        _label = @"";
    }
    return self;
}

- (BOOL)autoRotate {
    return !_holdFacing;
}

- (void)setAutoRotate:(BOOL)autoRotate {
    _holdFacing = !autoRotate;
}

- (NSDictionary *)toDictionary {
    return @{
        @"id": self.nodeId ?: @"",
        @"type": SKControlTypeToString(self.type),
        @"xPercent": @(self.xPercent),
        @"yPercent": @(self.yPercent),
        @"scale": @(self.scale),
        @"visible": @(self.visible),
        @"buttonCode": @(self.buttonCode),
        @"keyCode": @(self.keyCode),
        @"isAxisTrigger": @(self.isAxisTrigger),
        @"isToggle": @(self.isToggle),
        @"holdFacing": @(self.holdFacing),
        @"label": self.label ?: @"",
    };
}

/// Membership of the bottom action row is a property of the control, not of user state, so
/// derive it from the id instead of persisting it -- layouts saved by older builds then pick
/// it up for free.
static BOOL SKIsActionBarNode(NSString *nodeId) {
    return [nodeId hasPrefix:@"btn_ab"] || [nodeId hasPrefix:@"btn_item"];
}

/// Same reasoning as isActionBar: a control's label is fixed by its identity, never edited
/// by the user, so re-derive it rather than trusting whatever an older build persisted.
static NSString *SKLabelForNode(NSString *nodeId, NSString *persisted) {
    static NSDictionary<NSString *, NSString *> *labels = nil;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
      labels = @{
          @"btn_ab1" : @"1",   @"btn_ab2" : @"2",   @"btn_ab3" : @"3",
          @"btn_item1" : @"4", @"btn_item2" : @"5", @"btn_item3" : @"6", @"btn_item4" : @"7",
      };
    });
    return labels[nodeId] ?: (persisted ?: @"");
}

+ (instancetype)fromDictionary:(NSDictionary *)dict {
    if (![dict isKindOfClass:NSDictionary.class]) return nil;
    NSString *nodeId = dict[@"id"];
    if (![nodeId isKindOfClass:NSString.class] || nodeId.length == 0) return nil;
    SKControlNode *node = [SKControlNode new];
    node.nodeId = nodeId;
    node.isActionBar = SKIsActionBarNode(nodeId);
    node.type = SKControlTypeFromString(dict[@"type"]);
    node.xPercent = [dict[@"xPercent"] doubleValue];
    node.yPercent = [dict[@"yPercent"] doubleValue];
    node.visible = [dict[@"visible"] boolValue];
    node.buttonCode = [dict[@"buttonCode"] ?: @(-1) integerValue];
    node.keyCode = [dict[@"keyCode"] ?: @(-1) integerValue];
    node.isAxisTrigger = [dict[@"isAxisTrigger"] boolValue];
    node.isToggle = [dict[@"isToggle"] boolValue];
    node.holdFacing = [dict[@"holdFacing"] boolValue];
    node.label = SKLabelForNode(nodeId, dict[@"label"]);
    // A layout saved before `scale` existed would decode as 0 and lay out at zero size.
    CGFloat scale = [dict[@"scale"] doubleValue];
    node.scale = (scale <= 0) ? 1.0f : MIN(MAX(scale, SKMinNodeScale), SKMaxNodeScale);
    return node;
}

@end

@implementation SKTouchLayout

+ (SKControlNode *)nodeWithId:(NSString *)nodeId
                         type:(SKControlType)type
                        label:(NSString *)label
                            x:(CGFloat)x
                            y:(CGFloat)y {
    SKControlNode *node = [SKControlNode new];
    node.nodeId = nodeId;
    node.isActionBar = SKIsActionBarNode(nodeId);
    node.type = type;
    node.label = label;
    node.xPercent = x;
    node.yPercent = y;
    return node;
}

/// Attack (right trigger): a hold button straight above Defend, the same primary attack as tapping the
/// right stick, for a thumb that would rather not use the stick. Also added to layouts saved before it existed.
/// Keep these values identical to Android's (TouchControlModels.kt).
+ (SKControlNode *)defaultAttackNode {
    SKControlNode *attack = [self nodeWithId:@"btn_attack" type:SKControlTypeButton label:@"Attack" x:0.664 y:0.431];
    attack.buttonCode = 5;  // right trigger axis
    attack.isAxisTrigger = YES;
    return attack;
}

+ (instancetype)defaultLayout {
    SKTouchLayout *layout = [SKTouchLayout new];
    layout.globalOpacity = SKDefaultOpacity;
    layout.controlsEnabled = YES;
    layout.actionBarVisible = NO;
    layout.defaultVersion = SKDefaultLayoutVersion;
    // Half resolution by default: SK sizes its HUD in raw framebuffer pixels, so at native
    // retina density the UI is too small to read or tap.
    layout.renderScale = SKMinRenderScale;
    layout.nodes = [NSMutableArray array];

    void (^add)(SKControlNode *) = ^(SKControlNode *node) { [layout.nodes addObject:node]; };

    // Positions are the author's hand-tuned layout, snapped to a grid (Android holds the same numbers,
    // TouchControlModels.kt): the sticks mirror each other, the right cluster is two columns by four rows, and
    // the bottom row is one even pitch with a wider gap between the attacks and the items.
    // Both sticks float: each appears under the thumb inside its pad. They share one size and height, so the pads
    // mirror each other and reach the buttons above them.
    SKControlNode *moveStick = [self nodeWithId:@"joy_move" type:SKControlTypeJoystickLeft label:@"" x:0.20 y:0.60];
    SKControlNode *faceStick = [self nodeWithId:@"joy_face" type:SKControlTypeJoystickRight label:@"" x:0.80 y:0.60];
    moveStick.scale = faceStick.scale = 1.10;
    add(moveStick);
    add(faceStick);

    SKControlNode *esc = [self nodeWithId:@"btn_esc"
                                     type:SKControlTypeButton
                                    label:@"ESC"
                                        x:SKEscXPercent
                                        y:SKEscYPercent];
    esc.keyCode = 256;  // GLFW_KEY_ESCAPE
    add(esc);

    SKControlNode *strafe = [self nodeWithId:@"btn_strafe" type:SKControlTypeButton label:@"Strafe" x:0.36 y:0.72];
    strafe.buttonCode = 10;  // right thumb
    strafe.isToggle = YES;
    add(strafe);

    SKControlNode *defend = [self nodeWithId:@"btn_defend" type:SKControlTypeButton label:@"Defend" x:0.664 y:0.648];
    defend.buttonCode = 4;  // left trigger axis
    defend.isAxisTrigger = YES;
    add(defend);

    add([self defaultAttackNode]);

    struct { NSString *nodeId; NSString *label; CGFloat x; CGFloat y; NSInteger button; } plain[] = {
        // Right cluster: Prev and Next Weap join Attack and Defend in a column (x 0.664); Bash sits right beside Prev
        // Weap and Dodge a gap further on.
        {@"btn_shieldbash", @"Bash",  0.664 + 0.0575, 0.312,  3},
        {@"btn_dodge",      @"Dodge", 0.664 + 0.0575 * 2.5, 0.312,  9},
        {@"btn_prevweap",   @"↑", 0.664, 0.312, 4},
        {@"btn_nextweap",   @"↓", 0.664, 0.768, 5},
        // Attacks 1-3: a column right of the left stick. Items 4-7: the bottom row, one even pitch (0.0575). Keep these
        // numbers identical to Android's (TouchControlModels.kt).
        {@"btn_ab1",        @"1",     0.36, 0.39,  0},
        {@"btn_ab2",        @"2",     0.36, 0.50,  1},
        {@"btn_ab3",        @"3",     0.36, 0.61,  2},
        {@"btn_item1",      @"4",     0.4967, 0.90, 11},
        {@"btn_item2",      @"5",     0.5542, 0.90, 12},
        {@"btn_item3",      @"6",     0.6117, 0.90, 13},
        {@"btn_item4",      @"7",     0.6692, 0.90, 14},
    };
    for (size_t i = 0; i < sizeof(plain) / sizeof(plain[0]); i++) {
        SKControlNode *node = [self nodeWithId:plain[i].nodeId
                                          type:SKControlTypeButton
                                         label:plain[i].label
                                             x:plain[i].x
                                             y:plain[i].y];
        node.buttonCode = plain[i].button;
        add(node);
    }
    return layout;
}

+ (instancetype)loadLayout {
    NSString *json = [NSUserDefaults.standardUserDefaults stringForKey:kDefaultsKey];
    if (json.length == 0) return [self defaultLayout];

    NSError *error = nil;
    id root = [NSJSONSerialization JSONObjectWithData:[json dataUsingEncoding:NSUTF8StringEncoding]
                                              options:0
                                                error:&error];
    if (![root isKindOfClass:NSDictionary.class]) {
        NSLog(@"[touch] layout unreadable (%@), using defaults", error.localizedDescription);
        return [self defaultLayout];
    }

    NSMutableArray<SKControlNode *> *nodes = [NSMutableArray array];
    for (NSDictionary *dict in root[@"nodes"]) {
        SKControlNode *node = [SKControlNode fromDictionary:dict];
        if (node) [nodes addObject:node];
    }
    if (nodes.count == 0) return [self defaultLayout];
    // A layout saved before the Attack button existed gets it at its default spot.
    BOOL hasAttack = NO;
    for (SKControlNode *node in nodes) hasAttack |= [node.nodeId isEqualToString:@"btn_attack"];
    if (!hasAttack) [nodes addObject:[self defaultAttackNode]];

    SKTouchLayout *layout = [SKTouchLayout new];
    layout.nodes = nodes;
    layout.controlsEnabled = root[@"controlsEnabled"] ? [root[@"controlsEnabled"] boolValue] : YES;
    layout.defaultVersion = [root[@"defaultVersion"] integerValue];
    CGFloat opacity = [root[@"globalOpacity"] doubleValue];
    layout.globalOpacity =
        (opacity <= 0) ? SKDefaultOpacity : MIN(MAX(opacity, SKMinOpacity), 1.0f);
    // Clamp rather than trust: a layout written before renderScale existed decodes as 0,
    // which would size the framebuffer to 1x1.
    CGFloat renderScale = [root[@"renderScale"] doubleValue];
    layout.renderScale = MIN(MAX(renderScale, SKGfxMinRenderScale(SKGfxUnlockLowResolutions())), SKMaxRenderScale);
    if (layout.defaultVersion < SKDefaultLayoutVersion) {
        // Made from an older default: start over from the current one, once. What the player chose about how the
        // controls behave is kept: opacity, Show Controls, the resolution and Auto rotate player. Layouts of the last
        // release (v1.0.4) have no defaultVersion and no holdFacing (both read as 0 / off, so Auto rotate stays on), and
        // their opacity of 0.4 was that release's default, not a choice, so it takes the current default.
        SKTouchLayout *fresh = [self defaultLayout];
        if (fabs(layout.globalOpacity - 0.4) > 0.005) fresh.globalOpacity = layout.globalOpacity;
        fresh.controlsEnabled = layout.controlsEnabled;
        fresh.renderScale = layout.renderScale;
        BOOL autoRotate = YES;
        for (SKControlNode *node in layout.nodes) {
            if (node.type == SKControlTypeJoystickLeft) autoRotate = node.autoRotate;
        }
        for (SKControlNode *node in fresh.nodes) {
            if (node.type == SKControlTypeJoystickLeft) node.autoRotate = autoRotate;
        }
        [fresh save];
        return fresh;
    }
    return layout;
}

- (void)save {
    NSMutableArray *nodeDicts = [NSMutableArray arrayWithCapacity:self.nodes.count];
    for (SKControlNode *node in self.nodes) [nodeDicts addObject:[node toDictionary]];

    NSDictionary *root = @{
        @"globalOpacity": @(self.globalOpacity),
        @"controlsEnabled": @(self.controlsEnabled),
        @"defaultVersion": @(self.defaultVersion),
        @"renderScale": @(self.renderScale),
        @"nodes": nodeDicts,
    };
    NSData *data = [NSJSONSerialization dataWithJSONObject:root options:0 error:nil];
    if (!data) return;
    [NSUserDefaults.standardUserDefaults setObject:[[NSString alloc] initWithData:data encoding:NSUTF8StringEncoding]
                                            forKey:kDefaultsKey];
}

@end

@implementation SKTouchLayout (Sharing)

+ (NSSet<NSString *> *)knownNodeIds {
    NSMutableSet *ids = [NSMutableSet set];
    for (SKControlNode *node in [self defaultLayout].nodes) [ids addObject:node.nodeId];
    return ids;
}

- (SKSharedLayout *)sharedLayoutNamed:(NSString *)name {
    SKSharedLayout *shared = [SKSharedLayout new];
    shared.name = [SKSharedLayout cleanName:name];
    shared.globalOpacity = self.globalOpacity;
    shared.actionBarVisible = self.actionBarVisible;
    NSMutableArray<SKSharedNode *> *nodes = [NSMutableArray arrayWithCapacity:self.nodes.count];
    for (SKControlNode *node in self.nodes) {
        SKSharedNode *out = [SKSharedNode new];
        out.nodeId = node.nodeId;
        out.xPercent = node.xPercent;
        out.yPercent = node.yPercent;
        out.scale = node.scale;
        out.visible = node.visible;
        out.autoRotate = node.autoRotate;
        [nodes addObject:out];
    }
    shared.nodes = nodes;
    return shared;
}

- (void)applySharedLayout:(SKSharedLayout *)shared {
    SKTouchLayout *defaults = [SKTouchLayout defaultLayout];
    self.globalOpacity = shared ? shared.globalOpacity : defaults.globalOpacity;
    self.defaultVersion = SKDefaultLayoutVersion;
    for (SKControlNode *node in self.nodes) {
        SKSharedNode *state = [shared nodeForId:node.nodeId];
        SKControlNode *fresh = nil;
        for (SKControlNode *candidate in defaults.nodes) {
            if ([candidate.nodeId isEqualToString:node.nodeId]) fresh = candidate;
        }
        if (state) {
            node.xPercent = state.xPercent;
            node.yPercent = state.yPercent;
            node.scale = state.scale;
            node.visible = state.visible;
            node.autoRotate = state.autoRotate;
        } else if (fresh) {
            node.xPercent = fresh.xPercent;
            node.yPercent = fresh.yPercent;
            node.scale = fresh.scale;
            node.visible = fresh.visible;
            node.holdFacing = fresh.holdFacing;
        }
    }
}

@end
