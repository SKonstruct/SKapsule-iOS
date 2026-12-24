#import "SKTouchControls.h"
#import "SKGfxSettings.h"

// 0.6, not 0.5: at half scale a 1080p-tall device gets a 540 px surface and SK's UI stops laying out (character select
// never appears); 578 px worked, 540 did not.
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
        case SKControlTypeJoystickLeft:
            return @"JOYSTICK_LEFT";
        case SKControlTypeJoystickRight:
            return @"JOYSTICK_RIGHT";
        default:
            return @"BUTTON";
    }
}

static SKControlType SKControlTypeFromString(NSString *string) {
    if ([string isEqualToString:@"JOYSTICK_LEFT"]) return SKControlTypeJoystickLeft;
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

- (BOOL)isFixed {
    return self.fixedBase ? self.fixedBase.boolValue : self.type == SKControlTypeJoystickRight;
}

- (NSDictionary *)toDictionary {
    NSMutableDictionary *dict = [@{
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
        @"aimOnly": @(self.aimOnly),
        @"hapticsOff": @(self.hapticsOff),
    } mutableCopy];
    dict[@"fixedBase"] = self.fixedBase;
    return dict;
}

/// Derived from the id, not persisted, so layouts saved by older builds pick it up.
static BOOL SKIsActionBarNode(NSString *nodeId) {
    return [nodeId hasPrefix:@"btn_ab"] || [nodeId hasPrefix:@"btn_item"];
}

/// Derived like isActionBar: the label is fixed by identity, never user-edited.
static NSString *SKLabelForNode(NSString *nodeId, NSString *persisted) {
    static NSDictionary<NSString *, NSString *> *labels = nil;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
      labels = @{
          @"btn_ab1": @"1",
          @"btn_ab2": @"2",
          @"btn_ab3": @"3",
          @"btn_item1": @"4",
          @"btn_item2": @"5",
          @"btn_item3": @"6",
          @"btn_item4": @"7",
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
    node.aimOnly = [dict[@"aimOnly"] boolValue];
    node.hapticsOff = [dict[@"hapticsOff"] boolValue];
    node.fixedBase = [dict[@"fixedBase"] isKindOfClass:NSNumber.class] ? dict[@"fixedBase"] : nil;
    node.label = SKLabelForNode(nodeId, dict[@"label"]);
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

/// Attack (right trigger): a hold button above Defend, the primary attack for thumbs that skip the stick. Added to
/// older layouts. Keep values identical to Android's (TouchControlModels.kt).
+ (SKControlNode *)defaultAttackNode {
    SKControlNode *attack = [self nodeWithId:@"btn_attack" type:SKControlTypeButton label:@"Attack" x:0.664 y:0.431];
    attack.buttonCode = 5;  // right trigger axis
    attack.isAxisTrigger = YES;
    return attack;
}

/// E, the game's interact key (The Watch objects), below the attacks. Added to older layouts. Keep values identical to
/// Android's (TouchControlModels.kt).
+ (SKControlNode *)defaultInteractNode {
    SKControlNode *interact = [self nodeWithId:@"btn_interact" type:SKControlTypeButton label:@"E" x:0.36 y:0.83];
    interact.keyCode = 69;  // GLFW_KEY_E
    return interact;
}

/// The game's map key (B), top right below the editor's Done button. Keep values identical to Android's.
+ (SKControlNode *)defaultMapNode {
    SKControlNode *map = [self nodeWithId:@"btn_map" type:SKControlTypeButton label:@"Map" x:0.95 y:0.20];
    map.keyCode = 66;  // GLFW_KEY_B
    return map;
}

/// Fills what an earlier version's save lacks and drops the retired Strafe button, moving nothing the player placed.
+ (void)addMissingTo:(NSMutableArray<SKControlNode *> *)nodes {
    [nodes filterUsingPredicate:[NSPredicate predicateWithFormat:@"nodeId != %@", @"btn_strafe"]];
    NSMutableSet<NSString *> *ids = [NSMutableSet set];
    for (SKControlNode *node in nodes) {
        [ids addObject:node.nodeId];
        if (node.type == SKControlTypeButton || node.fixedBase) continue;
        node.fixedBase = @(node.isFixed);
        // The right stick's default grew; a size the player chose stays.
        if (node.type == SKControlTypeJoystickRight && fabs(node.scale - 1.10) < 0.005) node.scale = 1.30;
    }
    if (![ids containsObject:@"btn_attack"]) [nodes addObject:[self defaultAttackNode]];
    if (![ids containsObject:@"btn_interact"]) [nodes addObject:[self defaultInteractNode]];
    if (![ids containsObject:@"btn_map"]) [nodes addObject:[self defaultMapNode]];
}

+ (instancetype)defaultLayout {
    SKTouchLayout *layout = [SKTouchLayout new];
    layout.globalOpacity = SKDefaultOpacity;
    layout.controlsEnabled = YES;
    layout.actionBarVisible = NO;
    layout.defaultVersion = SKDefaultLayoutVersion;
    // Half resolution by default: SK sizes its HUD in raw framebuffer pixels, too small to tap at native retina
    // density.
    layout.renderScale = SKMinRenderScale;
    layout.nodes = [NSMutableArray array];

    void (^add)(SKControlNode *) = ^(SKControlNode *node) { [layout.nodes addObject:node]; };

    // Hand-tuned positions on a grid (Android holds the same numbers, TouchControlModels.kt): mirrored sticks at one
    // height (the left floats, the larger right one is fixed), a right cluster of two columns by four rows, one even
    // pitch along the bottom.
    SKControlNode *moveStick = [self nodeWithId:@"joy_move" type:SKControlTypeJoystickLeft label:@"" x:0.20 y:0.60];
    SKControlNode *faceStick = [self nodeWithId:@"joy_face" type:SKControlTypeJoystickRight label:@"" x:0.80 y:0.60];
    moveStick.scale = 1.10;
    faceStick.scale = 1.30;
    moveStick.fixedBase = @NO;
    faceStick.fixedBase = @YES;
    add(moveStick);
    add(faceStick);

    SKControlNode *esc = [self nodeWithId:@"btn_esc"
                                     type:SKControlTypeButton
                                    label:@"ESC"
                                        x:SKEscXPercent
                                        y:SKEscYPercent];
    esc.keyCode = 256;  // GLFW_KEY_ESCAPE
    add(esc);

    // The Strafe button is retired for now. To bring it back, restore these lines and stop addMissingTo: removing it.
    // SKControlNode *strafe = [self nodeWithId:@"btn_strafe" type:SKControlTypeButton label:@"Strafe" x:0.36 y:0.72];
    // strafe.buttonCode = 10;  // right thumb
    // strafe.isToggle = YES;
    // add(strafe);

    add([self defaultInteractNode]);
    add([self defaultMapNode]);

    SKControlNode *defend = [self nodeWithId:@"btn_defend" type:SKControlTypeButton label:@"Defend" x:0.664 y:0.648];
    defend.buttonCode = 4;  // left trigger axis
    defend.isAxisTrigger = YES;
    add(defend);

    add([self defaultAttackNode]);

    struct {
        NSString *nodeId;
        NSString *label;
        CGFloat x;
        CGFloat y;
        NSInteger button;
    } plain[] = {
        // Right cluster: a column (x 0.664) of Prev Weap, Attack, Defend, Next Weap; Bash beside Prev Weap, Dodge a gap
        // further on.
        {@"btn_shieldbash", @"Bash", 0.664 + 0.0575, 0.312, 3},
        {@"btn_dodge", @"Dodge", 0.664 + 0.0575 * 2.5, 0.312, 9},
        {@"btn_prevweap", @"↑", 0.664, 0.312, 4},
        {@"btn_nextweap", @"↓", 0.664, 0.768, 5},
        // Attacks 1-3: a column right of the left stick. Items 4-7: the bottom row, pitch 0.0575 (identical to
        // Android).
        {@"btn_ab1", @"1", 0.36, 0.39, 0},
        {@"btn_ab2", @"2", 0.36, 0.50, 1},
        {@"btn_ab3", @"3", 0.36, 0.61, 2},
        {@"btn_item1", @"4", 0.4967, 0.90, 11},
        {@"btn_item2", @"5", 0.5542, 0.90, 12},
        {@"btn_item3", @"6", 0.6117, 0.90, 13},
        {@"btn_item4", @"7", 0.6692, 0.90, 14},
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
    [self addMissingTo:nodes];

    SKTouchLayout *layout = [SKTouchLayout new];
    layout.nodes = nodes;
    layout.controlsEnabled = root[@"controlsEnabled"] ? [root[@"controlsEnabled"] boolValue] : YES;
    layout.defaultVersion = [root[@"defaultVersion"] integerValue];
    CGFloat opacity = [root[@"globalOpacity"] doubleValue];
    layout.globalOpacity = (opacity <= 0) ? SKDefaultOpacity : MIN(MAX(opacity, SKMinOpacity), 1.0f);
    // Clamp: a layout from before renderScale decodes as 0, a 1x1 framebuffer.
    CGFloat renderScale = [root[@"renderScale"] doubleValue];
    layout.renderScale = MIN(MAX(renderScale, SKGfxMinRenderScale(SKGfxUnlockLowResolutions())), SKMaxRenderScale);
    if (layout.defaultVersion < SKDefaultLayoutVersion) {
        // Made from an older default: start over from the current one, once. Kept: opacity, Show Controls, resolution,
        // Auto rotate player, the right stick's attack switch and haptics. v1.0.4 layouts have no defaultVersion/holdFacing (0/off, so Auto rotate stays on) and
        // their opacity of 0.4 was that release's default, not a choice, so it takes the current default.
        SKTouchLayout *fresh = [self defaultLayout];
        if (fabs(layout.globalOpacity - 0.4) > 0.005) fresh.globalOpacity = layout.globalOpacity;
        fresh.controlsEnabled = layout.controlsEnabled;
        fresh.renderScale = layout.renderScale;
        BOOL autoRotate = YES, aimOnly = NO;
        NSMutableSet<NSString *> *hapticsOff = [NSMutableSet set];
        for (SKControlNode *node in layout.nodes) {
            if (node.type == SKControlTypeJoystickLeft) autoRotate = node.autoRotate;
            if (node.type == SKControlTypeJoystickRight) aimOnly = node.aimOnly;
            if (node.hapticsOff) [hapticsOff addObject:node.nodeId];
        }
        for (SKControlNode *node in fresh.nodes) {
            if (node.type == SKControlTypeJoystickLeft) node.autoRotate = autoRotate;
            if (node.type == SKControlTypeJoystickRight) node.aimOnly = aimOnly;
            node.hapticsOff = [hapticsOff containsObject:node.nodeId];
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
        out.fixedBase = node.type == SKControlTypeButton ? nil : @(node.isFixed);
        out.aimOnly = node.aimOnly;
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
            node.fixedBase = state.fixedBase ?: fresh.fixedBase;
            node.aimOnly = state.aimOnly;
        } else if (fresh) {
            node.xPercent = fresh.xPercent;
            node.yPercent = fresh.yPercent;
            node.scale = fresh.scale;
            node.visible = fresh.visible;
            node.holdFacing = fresh.holdFacing;
            node.fixedBase = fresh.fixedBase;
            node.aimOnly = fresh.aimOnly;
        }
    }
}

@end
