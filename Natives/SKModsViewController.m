#import "SKModsViewController.h"
#import <UniformTypeIdentifiers/UniformTypeIdentifiers.h>
#import "SKModManager.h"
#import "SKModOrder.h"
#import "SKModsImport.h"
#import "SKModsList.h"
#import "SKModsScan.h"
#import "SKModsState.h"
#import "SKReporter.h"
#import "utils.h"

#import "SKEventTheme.h"
#import "SKGround.h"

#define T(s) NSLocalizedString(s, nil)

static UIColor *Hex(uint32_t rgb) {
    return [UIColor colorWithRed:((rgb >> 16) & 255) / 255.0 green:((rgb >> 8) & 255) / 255.0 blue:(rgb & 255) / 255.0 alpha:1];
}
static UIColor *Pink(void) { return Hex(0xAB4A81); }
static UIColor *PinkText(void) { return Hex(0xE08BBB); }
static UIColor *Surface(void) { return Hex(0x262626); }
static UIColor *Elevated(void) { return Hex(0x303030); }
static UIColor *Secondary(void) { return Hex(0xA6A6A6); }
static UIColor *Warning(void) { return Hex(0xF2BF3A); }
static UIColor *ErrorColor(void) { return Hex(0xFF7B72); }
static UIColor *Hairline(void) { return [UIColor colorWithWhite:1 alpha:0.14]; }


#pragma mark - model

@interface SKModEntry : NSObject
@property (nonatomic, copy) NSString *file;
@property (nonatomic) unsigned long long size;
@property (nonatomic, strong) NSDate *modified;
@property (nonatomic) BOOL enabled;
@property (nonatomic, strong, nullable) SKModsScanned *scanned;
@property (nonatomic, strong, nullable) NSArray<SKModsWarning *> *notes;
@property (nonatomic, readonly) NSString *title;
@property (nonatomic, readonly) NSArray<SKModsWarning *> *warnings;
@property (nonatomic, readonly) BOOL hasWarning;
@end
@implementation SKModEntry
- (NSString *)title { return _scanned ? _scanned.title : [SKModsScan stemOfFileName:_file]; }
- (NSArray<SKModsWarning *> *)warnings { return [(_scanned.warnings ?: @[]) arrayByAddingObjectsFromArray:_notes ?: @[]]; }
- (BOOL)hasWarning { return _scanned == nil || self.warnings.count > 0; }
@end

@interface SKModsLoaded : NSObject
@property (nonatomic, strong) SKModsState *state;
@property (nonatomic) BOOL damaged;
@property (nonatomic, copy) NSArray<SKModEntry *> *entries;
@property (nonatomic, copy) NSArray<SKModsPreset *> *presets;
@property (nonatomic, copy, nullable) NSString *current;
@property (nonatomic, copy) NSArray<NSString *> *order;
@property (nonatomic, copy) NSDictionary<NSString *, UIImage *> *icons;
@property (nonatomic, copy) NSSet<NSString *> *present, *synced;
@end
@implementation SKModsLoaded
@end

#pragma mark - views

@interface SKChip : UILabel
@end
@implementation SKChip
- (void)drawTextInRect:(CGRect)rect { [super drawTextInRect:UIEdgeInsetsInsetRect(rect, UIEdgeInsetsMake(2, 6, 2, 6))]; }
- (CGSize)intrinsicContentSize {
    CGSize s = [super intrinsicContentSize];
    return CGSizeMake(s.width + 12, s.height + 4);
}
@end

@interface SKModCell : UITableViewCell
@property (nonatomic, strong) UIView *card;
@property (nonatomic, strong) UIImageView *tile;
@property (nonatomic, strong) UIView *tileBox;
@property (nonatomic, strong) NSLayoutConstraint *namesAfterTile, *namesFlush;
@property (nonatomic, strong) UILabel *titleLabel, *metaLabel, *descLabel, *detailLabel;
@property (nonatomic, strong) UIStackView *chips, *warnings, *text;
@property (nonatomic, strong) UISwitch *toggle;
@property (nonatomic, strong) UIButton *up, *down;
@property (nonatomic, copy) void (^onToggle)(BOOL on);
@property (nonatomic, copy) void (^onMove)(NSInteger by);
@end

@implementation SKModCell
- (instancetype)initWithStyle:(UITableViewCellStyle)style reuseIdentifier:(NSString *)reuse {
    if (!(self = [super initWithStyle:style reuseIdentifier:reuse])) return nil;
    self.backgroundColor = UIColor.clearColor;
    self.selectionStyle = UITableViewCellSelectionStyleNone;
    _card = [UIView new];
    _card.backgroundColor = Surface();
    _card.layer.cornerRadius = 12;
    _card.layer.borderWidth = 1;
    _card.layer.borderColor = Hairline().CGColor;
    _card.translatesAutoresizingMaskIntoConstraints = NO;
    [self.contentView addSubview:_card];

    UIView *tileBox = _tileBox = [UIView new];
    tileBox.backgroundColor = Elevated();
    tileBox.layer.cornerRadius = 8;
    tileBox.clipsToBounds = YES;
    tileBox.translatesAutoresizingMaskIntoConstraints = NO;
    _tile = [UIImageView new];
    _tile.contentMode = UIViewContentModeScaleAspectFill;
    _tile.translatesAutoresizingMaskIntoConstraints = NO;
    [tileBox addSubview:_tile];
    [NSLayoutConstraint activateConstraints:@[
        [_tile.topAnchor constraintEqualToAnchor:tileBox.topAnchor], [_tile.bottomAnchor constraintEqualToAnchor:tileBox.bottomAnchor],
        [_tile.leadingAnchor constraintEqualToAnchor:tileBox.leadingAnchor], [_tile.trailingAnchor constraintEqualToAnchor:tileBox.trailingAnchor],
    ]];

    _titleLabel = [self labelStyle:UIFontTextStyleHeadline color:UIColor.whiteColor lines:0];
    _metaLabel = [self labelStyle:UIFontTextStyleSubheadline color:Secondary() lines:1];
    _descLabel = [self labelStyle:UIFontTextStyleSubheadline color:UIColor.whiteColor lines:4];
    _detailLabel = [self labelStyle:UIFontTextStyleFootnote color:Secondary() lines:0];
    _chips = [UIStackView new];
    _chips.spacing = 6;
    _chips.alignment = UIStackViewAlignmentLeading;
    _up = [self moveButton:@"chevron.up" by:-1];
    _down = [self moveButton:@"chevron.down" by:1];
    UIStackView *footer = [[UIStackView alloc] initWithArrangedSubviews:@[ _chips, [UIView new], _up, _down ]];
    footer.alignment = UIStackViewAlignmentCenter;
    _warnings = [UIStackView new];
    _warnings.axis = UILayoutConstraintAxisVertical;
    _warnings.spacing = 4;
    // Header: tile, name and switch share one centre line; the rest uses the card's full width below it.
    UIStackView *names = [[UIStackView alloc] initWithArrangedSubviews:@[ _titleLabel, _metaLabel ]];
    names.axis = UILayoutConstraintAxisVertical;
    names.spacing = 1;
    names.translatesAutoresizingMaskIntoConstraints = NO;
    _text = [[UIStackView alloc] initWithArrangedSubviews:@[ _descLabel, _detailLabel, footer, _warnings ]];
    _text.axis = UILayoutConstraintAxisVertical;
    _text.spacing = 4;
    _text.translatesAutoresizingMaskIntoConstraints = NO;

    _toggle = [UISwitch new];
    _toggle.onTintColor = Pink();
    _toggle.translatesAutoresizingMaskIntoConstraints = NO;
    [_toggle addTarget:self action:@selector(toggled) forControlEvents:UIControlEventValueChanged];
    UIView *header = [UIView new];
    header.translatesAutoresizingMaskIntoConstraints = NO;

    [header addSubview:tileBox];
    [header addSubview:names];
    [header addSubview:_toggle];
    [_card addSubview:header];
    [_card addSubview:_text];
    [NSLayoutConstraint activateConstraints:@[
        [_card.topAnchor constraintEqualToAnchor:self.contentView.topAnchor constant:4],
        [_card.bottomAnchor constraintEqualToAnchor:self.contentView.bottomAnchor constant:-4],
        [_card.leadingAnchor constraintEqualToAnchor:self.contentView.leadingAnchor constant:16],
        [_card.trailingAnchor constraintEqualToAnchor:self.contentView.trailingAnchor constant:-16],
        [header.topAnchor constraintEqualToAnchor:_card.topAnchor constant:12],
        [header.leadingAnchor constraintEqualToAnchor:_card.leadingAnchor constant:12],
        [header.trailingAnchor constraintEqualToAnchor:_card.trailingAnchor constant:-12],
        [tileBox.leadingAnchor constraintEqualToAnchor:header.leadingAnchor],
        [tileBox.centerYAnchor constraintEqualToAnchor:header.centerYAnchor],
        [tileBox.widthAnchor constraintEqualToConstant:48], [tileBox.heightAnchor constraintEqualToConstant:48],
        [header.heightAnchor constraintGreaterThanOrEqualToConstant:48],
        [names.topAnchor constraintEqualToAnchor:header.topAnchor],
        [names.bottomAnchor constraintEqualToAnchor:header.bottomAnchor],
        [names.trailingAnchor constraintEqualToAnchor:_toggle.leadingAnchor constant:-8],
        [_toggle.trailingAnchor constraintEqualToAnchor:header.trailingAnchor],
        [_toggle.centerYAnchor constraintEqualToAnchor:header.centerYAnchor],
        [_text.topAnchor constraintEqualToAnchor:header.bottomAnchor constant:8],
        [_text.leadingAnchor constraintEqualToAnchor:_card.leadingAnchor constant:12],
        [_text.trailingAnchor constraintEqualToAnchor:_card.trailingAnchor constant:-12],
        [_text.bottomAnchor constraintEqualToAnchor:_card.bottomAnchor constant:-12],
    ]];
    _namesAfterTile = [names.leadingAnchor constraintEqualToAnchor:tileBox.trailingAnchor constant:12];
    _namesFlush = [names.leadingAnchor constraintEqualToAnchor:header.leadingAnchor];
    _namesAfterTile.active = YES;
    [_toggle setContentHuggingPriority:UILayoutPriorityRequired forAxis:UILayoutConstraintAxisHorizontal];
    [_toggle setContentCompressionResistancePriority:UILayoutPriorityRequired forAxis:UILayoutConstraintAxisHorizontal];
    [names setContentCompressionResistancePriority:UILayoutPriorityDefaultLow forAxis:UILayoutConstraintAxisHorizontal];
    return self;
}

- (UILabel *)labelStyle:(UIFontTextStyle)style color:(UIColor *)color lines:(NSInteger)lines {
    UILabel *l = [UILabel new];
    l.font = [UIFont preferredFontForTextStyle:style];
    l.adjustsFontForContentSizeCategory = YES;
    l.textColor = color;
    l.numberOfLines = lines;
    return l;
}

- (UIButton *)moveButton:(NSString *)symbol by:(NSInteger)by {
    UIButton *b = [UIButton buttonWithType:UIButtonTypeSystem];
    [b setImage:[UIImage systemImageNamed:symbol] forState:UIControlStateNormal];
    b.tintColor = UIColor.whiteColor;
    b.tag = by;
    [b addTarget:self action:@selector(moved:) forControlEvents:UIControlEventTouchUpInside];
    [b.widthAnchor constraintEqualToConstant:40].active = YES;
    [b.heightAnchor constraintEqualToConstant:30].active = YES;
    return b;
}

- (void)toggled { if (self.onToggle) self.onToggle(self.toggle.isOn); }
- (void)moved:(UIButton *)b { if (self.onMove) self.onMove(b.tag); }

- (void)prepareForReuse {
    [super prepareForReuse];
    self.onToggle = nil;
    self.onMove = nil;
}
@end

#pragma mark - controller

@interface SKModsViewController () <UITableViewDataSource, UITableViewDelegate, UISearchBarDelegate, UIDocumentPickerDelegate>
@property (nonatomic, strong) UITableView *table;
@property (nonatomic) BOOL glass;
@property (nonatomic, strong) UILabel *titleLabel, *subtitleLabel;
@property (nonatomic, strong) UIView *header, *selectionBar;
@property (nonatomic, strong) UILabel *errorText, *packStatus, *orderHint, *emptyTitle, *emptyText, *selCount;
@property (nonatomic, strong) UIView *errorCard, *packCard, *emptyBox;
@property (nonatomic, strong) UIButton *packAction, *packCancel, *presetButton, *presetMore, *emptyAction, *selEnable, *selDisable, *selRemove;
@property (nonatomic, strong) UIProgressView *packProgress;
@property (nonatomic, strong) UISearchBar *search;
@property (nonatomic, strong) UISwitch *autoOrder;
@property (nonatomic, strong) UIStackView *statusRow, *typeRow;
@property (nonatomic, strong) UIScrollView *typeScroll;

@property (nonatomic, strong) SKModsLoaded *data;
@property (nonatomic, copy) NSArray<SKModEntry *> *rows;
@property (nonatomic) SKModsStatus status;
@property (nonatomic, copy) NSString *tag;
@property (nonatomic, copy) NSString *query;
@property (nonatomic, strong) NSMutableOrderedSet<NSString *> *selected;
@property (nonatomic) BOOL busy, canMove, packRunning, packCancelFlag;
@property (nonatomic, copy) NSString *packText;
@property (nonatomic) NSInteger packState;  // 0 checking, 1 not installed, 2 update, 3 current, 4 failed, 5 limited
@property (nonatomic) NSInteger packFiles;
@property (nonatomic, strong) NSMutableDictionary<NSString *, NSArray *> *scanCache;
@property (nonatomic, strong) NSMutableDictionary<NSString *, UIImage *> *imageCache;
@property (nonatomic, strong) dispatch_queue_t work;
@end

@implementation SKModsViewController

- (UIStatusBarStyle)preferredStatusBarStyle { return UIStatusBarStyleLightContent; }

- (NSString *)modsDir { return [SKModManager modsDirectory]; }

- (BOOL)animates { return !UIAccessibilityIsReduceMotionEnabled(); }

- (void)viewDidLoad {
    [super viewDidLoad];
    __weak typeof(self) weakSelf = self;
    [NSNotificationCenter.defaultCenter addObserverForName:NSProcessInfoPowerStateDidChangeNotification
                                                    object:nil
                                                     queue:NSOperationQueue.mainQueue
                                                usingBlock:^(NSNotification *note) {
                                                  if (weakSelf.view.window) [weakSelf applyEventTheme];
                                                }];
    SKInstallGround(self.view);
    self.status = SKModsStatusAll;
    self.tag = @"";
    self.query = @"";
    self.selected = [NSMutableOrderedSet orderedSet];
    self.scanCache = [NSMutableDictionary dictionary];
    self.imageCache = [NSMutableDictionary dictionary];
    self.rows = @[];
    self.work = dispatch_queue_create("skapsule.mods", DISPATCH_QUEUE_SERIAL);

    UIButton *back = [self iconButton:@"chevron.backward" label:T(@"Back") action:@selector(onBack)];
    UIButton *add = [self iconButton:@"plus" label:T(@"Add mods") action:@selector(onAdd)];
    add.tintColor = PinkText();
    self.titleLabel = [UILabel new];
    self.titleLabel.text = T(@"Mods");
    self.titleLabel.textColor = UIColor.whiteColor;
    self.titleLabel.font = SKTitleFont(17);
    self.titleLabel.accessibilityTraits |= UIAccessibilityTraitHeader;
    self.subtitleLabel = [UILabel new];
    self.subtitleLabel.textColor = Secondary();
    self.subtitleLabel.font = [UIFont preferredFontForTextStyle:UIFontTextStyleFootnote];
    UIStackView *titles = [[UIStackView alloc] initWithArrangedSubviews:@[ self.titleLabel, self.subtitleLabel ]];
    titles.axis = UILayoutConstraintAxisVertical;
    UIStackView *bar = [[UIStackView alloc] initWithArrangedSubviews:@[ back, titles, add ]];
    bar.spacing = 8;
    bar.alignment = UIStackViewAlignmentCenter;
    bar.translatesAutoresizingMaskIntoConstraints = NO;
    [self.view addSubview:bar];

    self.table = [[UITableView alloc] initWithFrame:CGRectZero style:UITableViewStylePlain];
    self.table.backgroundColor = UIColor.clearColor;
    self.table.separatorStyle = UITableViewCellSeparatorStyleNone;
    self.table.dataSource = self;
    self.table.delegate = self;
    self.table.estimatedRowHeight = 120;
    self.table.rowHeight = UITableViewAutomaticDimension;
    self.table.keyboardDismissMode = UIScrollViewKeyboardDismissModeOnDrag;
    self.table.translatesAutoresizingMaskIntoConstraints = NO;
    [self.table registerClass:SKModCell.class forCellReuseIdentifier:@"mod"];
    [self.table registerClass:UITableViewCell.class forCellReuseIdentifier:@"header"];
    [self.view addSubview:self.table];
    UILongPressGestureRecognizer *press = [[UILongPressGestureRecognizer alloc] initWithTarget:self action:@selector(onLongPress:)];
    [self.table addGestureRecognizer:press];

    [self buildHeader];
    [self buildSelectionBar];

    UILayoutGuide *safe = self.view.safeAreaLayoutGuide;
    [NSLayoutConstraint activateConstraints:@[
        [bar.topAnchor constraintEqualToAnchor:safe.topAnchor constant:8],
        [bar.leadingAnchor constraintEqualToAnchor:safe.leadingAnchor constant:8],
        [bar.trailingAnchor constraintEqualToAnchor:safe.trailingAnchor constant:-8],
        [self.table.topAnchor constraintEqualToAnchor:bar.bottomAnchor constant:8],
        [self.table.leadingAnchor constraintEqualToAnchor:safe.leadingAnchor],
        [self.table.trailingAnchor constraintEqualToAnchor:safe.trailingAnchor],
        [self.table.bottomAnchor constraintEqualToAnchor:self.view.bottomAnchor],
        [self.selectionBar.leadingAnchor constraintEqualToAnchor:self.view.leadingAnchor],
        [self.selectionBar.trailingAnchor constraintEqualToAnchor:self.view.trailingAnchor],
        [self.selectionBar.bottomAnchor constraintEqualToAnchor:self.view.bottomAnchor],
    ]];

    SKModPackStatus *known = SKModManager.sharedManager.modpackStatus;
    [self adoptPackStatus:known];
    [self refresh];
    if (!known) [self checkPack];
}

// A border drawn with a radius above half the height turns pointed, so the pill radius follows the height.
- (void)viewDidLayoutSubviews {
    [super viewDidLayoutSubviews];
    for (UIView *pill in @[ self.packCard, self.presetButton ]) pill.layer.cornerRadius = floor(pill.bounds.size.height / 2);
}

- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];
    [self applyEventTheme];
    if (self.data && !self.busy) [self refresh];
}

- (void)applyEventTheme {
    BOOL glass = [SKEventTheme syncOnHost:self.view];
    if (glass != self.glass) {
        self.glass = glass;
        [SKEventTheme setGlass:glass onCard:self.packCard restoreColor:Surface()];
        [SKEventTheme setGlass:glass onCard:self.search.searchTextField restoreColor:Surface()];
        [SKEventTheme setGlass:glass onCard:self.presetButton restoreColor:UIColor.clearColor];
        [self render];
        [self.table reloadData];
    }
}

- (void)viewWillDisappear:(BOOL)animated {
    [super viewWillDisappear:animated];
    [SKEventTheme pauseOnHost:self.view];
}

- (UIButton *)iconButton:(NSString *)symbol label:(NSString *)label action:(SEL)action {
    UIButton *b = [UIButton buttonWithType:UIButtonTypeSystem];
    [b setImage:[UIImage systemImageNamed:symbol] forState:UIControlStateNormal];
    b.tintColor = UIColor.whiteColor;
    b.accessibilityLabel = label;
    [b addTarget:self action:action forControlEvents:UIControlEventTouchUpInside];
    [b.widthAnchor constraintEqualToConstant:44].active = YES;
    [b.heightAnchor constraintEqualToConstant:44].active = YES;
    return b;
}

- (UILabel *)label:(UIFontTextStyle)style color:(UIColor *)color {
    UILabel *l = [UILabel new];
    l.font = [UIFont preferredFontForTextStyle:style];
    l.adjustsFontForContentSizeCategory = YES;
    l.textColor = color;
    l.numberOfLines = 0;
    return l;
}

- (UIButton *)textButton:(NSString *)title filled:(BOOL)filled action:(SEL)action {
    UIButtonConfiguration *c = filled ? [UIButtonConfiguration filledButtonConfiguration] : [UIButtonConfiguration plainButtonConfiguration];
    c.title = title;
    c.baseBackgroundColor = Pink();
    c.baseForegroundColor = filled ? UIColor.whiteColor : PinkText();
    c.cornerStyle = UIButtonConfigurationCornerStyleMedium;
    UIButton *b = [UIButton buttonWithConfiguration:c primaryAction:nil];
    [b addTarget:self action:action forControlEvents:UIControlEventTouchUpInside];
    return b;
}

- (UIView *)card:(UIView *)content {
    UIView *card = [UIView new];
    card.backgroundColor = Surface();
    card.layer.cornerRadius = 12;
    card.layer.borderWidth = 1;
    card.layer.borderColor = Hairline().CGColor;
    content.translatesAutoresizingMaskIntoConstraints = NO;
    [card addSubview:content];
    [NSLayoutConstraint activateConstraints:@[
        [content.topAnchor constraintEqualToAnchor:card.topAnchor constant:14], [content.bottomAnchor constraintEqualToAnchor:card.bottomAnchor constant:-14],
        [content.leadingAnchor constraintEqualToAnchor:card.leadingAnchor constant:14], [content.trailingAnchor constraintEqualToAnchor:card.trailingAnchor constant:-14],
    ]];
    return card;
}

- (UIScrollView *)scrollRow:(UIStackView *)row {
    UIScrollView *scroll = [UIScrollView new];
    scroll.showsHorizontalScrollIndicator = NO;
    scroll.clipsToBounds = NO;
    row.translatesAutoresizingMaskIntoConstraints = NO;
    [scroll addSubview:row];
    [NSLayoutConstraint activateConstraints:@[
        [row.topAnchor constraintEqualToAnchor:scroll.contentLayoutGuide.topAnchor], [row.bottomAnchor constraintEqualToAnchor:scroll.contentLayoutGuide.bottomAnchor],
        [row.leadingAnchor constraintEqualToAnchor:scroll.contentLayoutGuide.leadingAnchor], [row.trailingAnchor constraintEqualToAnchor:scroll.contentLayoutGuide.trailingAnchor],
        [row.heightAnchor constraintEqualToAnchor:scroll.frameLayoutGuide.heightAnchor],
        [scroll.heightAnchor constraintEqualToConstant:40],
    ]];
    return scroll;
}

- (void)buildHeader {
    self.errorText = [self label:UIFontTextStyleSubheadline color:ErrorColor()];
    self.errorText.text = T(@"The mods settings file is damaged, so switches, presets and order cannot be read. Nothing was changed.");
    UIButton *reset = [self textButton:T(@"Reset mod settings") filled:NO action:@selector(onResetState)];
    UIStackView *errStack = [[UIStackView alloc] initWithArrangedSubviews:@[ self.errorText, reset ]];
    errStack.axis = UILayoutConstraintAxisVertical;
    errStack.alignment = UIStackViewAlignmentLeading;
    errStack.spacing = 8;
    self.errorCard = [self card:errStack];

    UILabel *packTitle = [self label:UIFontTextStyleHeadline color:UIColor.whiteColor];
    packTitle.text = T(@"SirDank's Modpack");
    self.packStatus = [self label:UIFontTextStyleSubheadline color:Secondary()];
    self.packProgress = [UIProgressView new];
    self.packProgress.progressTintColor = Pink();
    self.packProgress.trackTintColor = Elevated();
    self.packAction = [self textButton:T(@"Install") filled:YES action:@selector(onPackAction)];
    self.packCancel = [self textButton:T(@"Cancel") filled:NO action:@selector(onPackCancel)];
    UIStackView *packButtons = [[UIStackView alloc] initWithArrangedSubviews:@[ self.packCancel, self.packAction ]];
    packButtons.spacing = 8;
    self.packStatus.numberOfLines = 1;
    self.packStatus.lineBreakMode = NSLineBreakByTruncatingTail;
    [self.packStatus setContentCompressionResistancePriority:UILayoutPriorityDefaultLow forAxis:UILayoutConstraintAxisHorizontal];
    [packTitle setContentCompressionResistancePriority:UILayoutPriorityRequired forAxis:UILayoutConstraintAxisHorizontal];
    [packButtons setContentCompressionResistancePriority:UILayoutPriorityRequired forAxis:UILayoutConstraintAxisHorizontal];
    UIStackView *packRow = [[UIStackView alloc] initWithArrangedSubviews:@[ packTitle, self.packStatus, packButtons ]];
    packRow.alignment = UIStackViewAlignmentCenter;
    packRow.spacing = 8;
    UIStackView *packStack = [[UIStackView alloc] initWithArrangedSubviews:@[ packRow, self.packProgress ]];
    packStack.axis = UILayoutConstraintAxisVertical;
    packStack.spacing = 6;
    packStack.layoutMarginsRelativeArrangement = YES;
    packStack.layoutMargins = UIEdgeInsetsMake(0, 8, 0, 8);
    self.packCard = [self card:packStack];
    
    self.search = [UISearchBar new];
    self.search.searchBarStyle = UISearchBarStyleMinimal;
    self.search.placeholder = T(@"Search mods");
    self.search.delegate = self;
    self.search.barStyle = UIBarStyleBlack;
    self.search.searchTextField.textColor = UIColor.whiteColor;
    self.search.searchTextField.backgroundColor = Surface();
    self.search.searchTextField.layer.cornerRadius = 999;
    self.search.searchTextField.clipsToBounds = YES;
    self.search.autocapitalizationType = UITextAutocapitalizationTypeNone;

    self.presetButton = [UIButton buttonWithType:UIButtonTypeSystem];
    self.presetButton.showsMenuAsPrimaryAction = YES;
    self.presetButton.contentHorizontalAlignment = UIControlContentHorizontalAlignmentLeading;
    self.presetButton.layer.cornerRadius = 999;
    self.presetButton.layer.borderWidth = 1;
    self.presetButton.layer.borderColor = Hairline().CGColor;
    self.presetButton.tintColor = UIColor.whiteColor;
    UIImageView *chevron = [[UIImageView alloc] initWithImage:[UIImage systemImageNamed:@"chevron.down"]];
    chevron.tintColor = UIColor.whiteColor;
    chevron.translatesAutoresizingMaskIntoConstraints = NO;
    [self.presetButton addSubview:chevron];
    [NSLayoutConstraint activateConstraints:@[
        [chevron.trailingAnchor constraintEqualToAnchor:self.presetButton.trailingAnchor constant:-18],
        [chevron.centerYAnchor constraintEqualToAnchor:self.presetButton.centerYAnchor],
    ]];
    self.presetMore = [UIButton buttonWithType:UIButtonTypeSystem];
    [self.presetMore setImage:[UIImage systemImageNamed:@"ellipsis.circle"] forState:UIControlStateNormal];
    self.presetMore.showsMenuAsPrimaryAction = YES;
    self.presetMore.tintColor = UIColor.whiteColor;
    self.presetMore.accessibilityLabel = T(@"Preset options");
    [self.presetMore.widthAnchor constraintEqualToConstant:44].active = YES;
    UIStackView *presetRow = [[UIStackView alloc] initWithArrangedSubviews:@[ self.presetButton, self.presetMore ]];
    presetRow.spacing = 8;

    UILabel *autoLabel = [self label:UIFontTextStyleBody color:UIColor.whiteColor];
    autoLabel.text = T(@"Automatic order");
    self.autoOrder = [UISwitch new];
    self.autoOrder.onTintColor = Pink();
    [self.autoOrder addTarget:self action:@selector(onAutoOrder) forControlEvents:UIControlEventValueChanged];
    UIStackView *autoRow = [[UIStackView alloc] initWithArrangedSubviews:@[ autoLabel, self.autoOrder ]];
    autoRow.alignment = UIStackViewAlignmentCenter;
    self.orderHint = [self label:UIFontTextStyleFootnote color:Secondary()];

    self.statusRow = [UIStackView new];
    self.statusRow.spacing = 8;
    self.typeRow = [UIStackView new];
    self.typeRow.spacing = 8;
    UIScrollView *statusScroll = [self scrollRow:self.statusRow];
    self.typeScroll = [self scrollRow:self.typeRow];

    self.emptyTitle = [self label:UIFontTextStyleHeadline color:UIColor.whiteColor];
    self.emptyTitle.textAlignment = NSTextAlignmentCenter;
    self.emptyText = [self label:UIFontTextStyleSubheadline color:Secondary()];
    self.emptyText.textAlignment = NSTextAlignmentCenter;
    self.emptyAction = [self textButton:T(@"Clear filters") filled:NO action:@selector(onClearFilters)];
    UIStackView *emptyStack = [[UIStackView alloc] initWithArrangedSubviews:@[ self.emptyTitle, self.emptyText, self.emptyAction ]];
    emptyStack.axis = UILayoutConstraintAxisVertical;
    emptyStack.alignment = UIStackViewAlignmentCenter;
    emptyStack.spacing = 6;
    emptyStack.layoutMargins = UIEdgeInsetsMake(24, 0, 24, 0);
    emptyStack.layoutMarginsRelativeArrangement = YES;
    self.emptyBox = emptyStack;

    UIStackView *stack = [[UIStackView alloc] initWithArrangedSubviews:@[ self.errorCard, self.packCard, self.search, presetRow, autoRow, self.orderHint,
                                                                         statusScroll, self.typeScroll, self.emptyBox ]];
    stack.axis = UILayoutConstraintAxisVertical;
    stack.spacing = 10;
    stack.layoutMargins = UIEdgeInsetsMake(0, 16, 8, 16);
    stack.layoutMarginsRelativeArrangement = YES;
    self.header = stack;
}

- (void)buildSelectionBar {
    self.selectionBar = [UIView new];
    self.selectionBar.backgroundColor = Elevated();
    self.selectionBar.hidden = YES;
    self.selectionBar.translatesAutoresizingMaskIntoConstraints = NO;
    UIButton *close = [self iconButton:@"xmark" label:T(@"Clear selection") action:@selector(onClearSelection)];
    self.selCount = [self label:UIFontTextStyleBody color:UIColor.whiteColor];
    self.selEnable = [self textButton:T(@"Enable") filled:NO action:@selector(onBulkEnable)];
    self.selDisable = [self textButton:T(@"Disable") filled:NO action:@selector(onBulkDisable)];
    self.selRemove = [self textButton:T(@"Remove") filled:NO action:@selector(onBulkRemove)];
    self.selRemove.tintColor = ErrorColor();
    UIButtonConfiguration *c = self.selRemove.configuration;
    c.baseForegroundColor = ErrorColor();
    self.selRemove.configuration = c;
    UIStackView *row = [[UIStackView alloc] initWithArrangedSubviews:@[ close, self.selCount, self.selEnable, self.selDisable, self.selRemove ]];
    row.alignment = UIStackViewAlignmentCenter;
    row.spacing = 4;
    row.translatesAutoresizingMaskIntoConstraints = NO;
    [self.selectionBar addSubview:row];
    [self.view addSubview:self.selectionBar];
    [NSLayoutConstraint activateConstraints:@[
        [row.topAnchor constraintEqualToAnchor:self.selectionBar.topAnchor constant:4],
        [row.leadingAnchor constraintEqualToAnchor:self.selectionBar.safeAreaLayoutGuide.leadingAnchor constant:8],
        [row.trailingAnchor constraintEqualToAnchor:self.selectionBar.safeAreaLayoutGuide.trailingAnchor constant:-8],
        [row.bottomAnchor constraintEqualToAnchor:self.selectionBar.safeAreaLayoutGuide.bottomAnchor constant:-4],
    ]];
}

#pragma mark - loading

- (void)refresh {
    NSString *dir = [self modsDir];
    dispatch_async(self.work, ^{
      SKModsLoaded *loaded = [self loadFrom:dir];
      dispatch_async(dispatch_get_main_queue(), ^{
        self.data = loaded;
        NSSet *files = [NSSet setWithArray:[loaded.entries valueForKey:@"file"]];
        for (NSString *s in self.selected.array) if (![files containsObject:s]) [self.selected removeObject:s];
        [self render];
      });
    });
}

- (SKModsLoaded *)loadFrom:(NSString *)dir {
    SKModsLoaded *out = [SKModsLoaded new];
    NSError *err = nil;
    SKModsState *state = [SKModsStore readFromDirectory:dir error:&err];
    out.damaged = state == nil;
    out.state = state ?: [[SKModsState alloc] init];
    NSArray<NSString *> *names = [SKModsStore modFileNamesInDirectory:dir];
    NSString *game = [SKModManager gameVersion];
    NSSet *prot = [SKModManager protectedFiles];
    NSFileManager *fm = NSFileManager.defaultManager;
    NSMutableDictionary<NSString *, SKModEntry *> *byName = [NSMutableDictionary dictionary];
    for (NSString *n in names) {
        NSString *path = [dir stringByAppendingPathComponent:n];
        NSDictionary *attrs = [fm attributesOfItemAtPath:path error:nil];
        SKModEntry *e = [SKModEntry new];
        e.file = n;
        e.size = attrs.fileSize;
        e.modified = attrs.fileModificationDate;
        e.enabled = ![out.state.disabled containsObject:n];
        NSString *key = [NSString stringWithFormat:@"%@|%llu|%.0f|%@", n, e.size, e.modified.timeIntervalSince1970, game ?: @""];
        NSArray *hit = self.scanCache[n];
        if (hit && [hit[0] isEqual:key]) {
            e.scanned = hit[1] == NSNull.null ? nil : hit[1];
        } else {
            SKModsScanned *m = [SKModsScan scanFile:path gameVersion:game protectedFiles:prot problem:nil];
            e.scanned = m;
            self.scanCache[n] = @[ key, m ?: NSNull.null ];
        }
        byName[n] = e;
    }
    NSArray<NSString *> *order = out.state.isAuto
        ? [SKModOrder optimalOrderOfNames:names filesChanged:^NSInteger(NSString *n) { return byName[n].scanned.files; }]
        : [SKModsStore names:names inChosenOrder:out.state.order];
    NSMutableArray<SKModsScanned *> *usable = [NSMutableArray array];
    for (NSString *n in order) if (byName[n].enabled && byName[n].scanned) [usable addObject:byName[n].scanned];
    NSDictionary *notes = [SKModsScan conflictWarningsForMods:usable conflicts:[SKModsScan conflicts:usable]];
    NSMutableArray *entries = [NSMutableArray array];
    for (NSString *n in order) {
        byName[n].notes = notes[n];
        [entries addObject:byName[n]];
    }
    out.entries = entries;
    out.order = order;
    out.present = [NSSet setWithArray:names];
    out.synced = [SKModManager packFileNames];
    out.presets = [out.state presetListPresent:out.present synced:out.synced];
    out.current = [out.state currentPresetPresent:out.present synced:out.synced];
    NSMutableDictionary *icons = [NSMutableDictionary dictionary];
    for (SKModEntry *e in entries) {
        if (!e.scanned.imageEntry) continue;
        NSString *key = [NSString stringWithFormat:@"%@|%llu|%.0f", e.file, e.size, e.modified.timeIntervalSince1970];
        UIImage *img = self.imageCache[key];
        if (!img) {
            NSData *bytes = [SKModsScan readImageFromFile:[dir stringByAppendingPathComponent:e.file] mod:e.scanned];
            UIImage *full = bytes ? [UIImage imageWithData:bytes] : nil;
            if (full) {
                UIGraphicsImageRenderer *r = [[UIGraphicsImageRenderer alloc] initWithSize:CGSizeMake(112, 112)];
                img = [r imageWithActions:^(UIGraphicsImageRendererContext *c) { [full drawInRect:CGRectMake(0, 0, 112, 112)]; }];
                self.imageCache[key] = img;
            }
        }
        if (img) icons[e.file] = img;
    }
    out.icons = icons;
    return out;
}

#pragma mark - drawing

- (NSArray<SKModsItem *> *)items {
    NSMutableArray *items = [NSMutableArray array];
    for (SKModEntry *e in self.data.entries) {
        SKModsScanned *m = e.scanned;
        [items addObject:[SKModsItem itemWithFile:e.file enabled:e.enabled warning:e.hasWarning tags:[NSSet setWithArray:m.tags ?: @[]]
                                           search:[SKModsList searchTextWithTitle:e.title file:e.file author:m.info.author ?: @""
                                                                      description:m.info.modDescription ?: @"" tags:m.tags ?: @[]]]];
    }
    return items;
}

- (NSString *)tagLabel:(NSString *)tag {
    if ([tag isEqual:@"modpack"]) return T(@"Modpack");
    if ([tag isEqual:@"code"]) return T(@"Code");
    if ([tag isEqual:@"textures"]) return T(@"Textures");
    if ([tag isEqual:@"audio"]) return T(@"Audio");
    if ([tag isEqual:@"text"]) return T(@"Text");
    return T(@"Game files");
}

- (UIButton *)pill:(NSString *)title on:(BOOL)on action:(void (^)(void))action {
    UIButtonConfiguration *c = [UIButtonConfiguration plainButtonConfiguration];
    c.title = title;
    c.baseForegroundColor = UIColor.whiteColor;
    c.background.backgroundColor = on ? Pink() : UIColor.clearColor;
    c.background.strokeColor = on ? Pink() : Hairline();
    c.background.strokeWidth = 1;
    c.background.cornerRadius = 999;
    c.contentInsets = NSDirectionalEdgeInsetsMake(8, 14, 8, 14);
    UIButton *b = [UIButton buttonWithConfiguration:c primaryAction:[UIAction actionWithHandler:^(UIAction *a) { action(); }]];
    b.selected = on;
    b.accessibilityTraits |= on ? UIAccessibilityTraitSelected : 0;
    if (self.glass && !on) [SKEventTheme setGlass:YES onCard:b restoreColor:nil];
    [SKEventTheme setSnowCap:self.glass && on onView:b];
    return b;
}

- (void)render {
    SKModsLoaded *d = self.data;
    if (!d) return;
    NSArray<SKModsItem *> *all = self.items;
    SKModsStatus st = [SKModsList effectiveStatus:all status:self.status];
    NSString *tg = [SKModsList effectiveTag:all tag:self.tag];
    NSArray<SKModsItem *> *shown = [SKModsList shown:all status:st tag:tg query:self.query];
    NSSet *shownFiles = [NSSet setWithArray:[shown valueForKey:@"file"]];
    BOOL filtering = [SKModsList isFilteringStatus:st tag:tg query:self.query];
    NSInteger on = 0;
    for (SKModsItem *i in all) if (i.enabled) on++;
    self.canMove = !d.state.isAuto && !filtering && !d.damaged && !self.busy && d.entries.count > 1;
    NSMutableArray *rows = [NSMutableArray array];
    for (SKModEntry *e in d.entries) if ([shownFiles containsObject:e.file]) [rows addObject:e];
    self.rows = rows;

    self.subtitleLabel.text = [NSString stringWithFormat:T(@"%1$ld of %2$ld shown · %3$ld on"), (long)shown.count, (long)all.count, (long)on];
    self.errorCard.hidden = !d.damaged;

    for (UIView *v in self.statusRow.arrangedSubviews) [v removeFromSuperview];
    NSMutableArray *statuses = [NSMutableArray arrayWithArray:@[ @[ @(SKModsStatusAll), T(@"All") ], @[ @(SKModsStatusEnabled), T(@"Enabled") ], @[ @(SKModsStatusDisabled), T(@"Disabled") ]]];
    for (SKModsItem *i in all) if (i.warning) { [statuses addObject:@[ @(SKModsStatusWarnings), T(@"Warnings") ]]; break; }
    for (NSArray *pair in statuses) {
        SKModsStatus s = [pair[0] integerValue];
        NSInteger n = [SKModsList shown:all status:s tag:tg query:self.query].count;
        [self.statusRow addArrangedSubview:[self pill:[NSString stringWithFormat:T(@"%1$@ (%2$ld)"), pair[1], (long)n] on:s == st
                                                action:^{ self.status = s; [self render]; }]];
    }
    for (UIView *v in self.typeRow.arrangedSubviews) [v removeFromSuperview];
    NSArray<NSString *> *types = [SKModsList tagsPresent:all];
    self.typeScroll.hidden = types.count == 0;
    if (types.count) {
        [self.typeRow addArrangedSubview:[self pill:T(@"All types") on:tg.length == 0 action:^{ self.tag = @""; [self render]; }]];
        for (NSString *t in types) {
            NSInteger n = [SKModsList shown:all status:st tag:t query:self.query].count;
            [self.typeRow addArrangedSubview:[self pill:[NSString stringWithFormat:T(@"%1$@ (%2$ld)"), [self tagLabel:t], (long)n] on:[tg isEqual:t]
                                                  action:^{ self.tag = t; [self render]; }]];
        }
    }

    [self renderPresets];
    self.autoOrder.on = d.state.isAuto;
    self.autoOrder.enabled = !d.damaged && !self.busy;
    self.orderHint.text = T(@"Mods lower in the list win when two change the same file. Clear the filters to move them.");
    self.orderHint.hidden = d.state.isAuto;

    BOOL none = d.entries.count == 0;
    self.emptyBox.hidden = !(none || shown.count == 0);
    self.emptyTitle.text = none ? T(@"No mods yet") : T(@"No mods match");
    self.emptyText.text = none ? T(@"Add a mod file, or install SirDank's Modpack above.") : T(@"Change the search or the filters.");
    self.emptyAction.hidden = none || !filtering;

    [self renderSelection];
    [self renderPack];
    [self.table reloadSections:[NSIndexSet indexSetWithIndex:1] withRowAnimation:UITableViewRowAnimationNone];
    [self.table beginUpdates];
    [self.table endUpdates];
}

- (void)renderPresets {
    SKModsLoaded *d = self.data;
    UIButtonConfiguration *cfg = [UIButtonConfiguration plainButtonConfiguration];
    cfg.title = [NSString stringWithFormat:T(@"Preset: %1$@"), d.current ?: T(@"Custom")];
    cfg.contentInsets = NSDirectionalEdgeInsetsMake(10, 18, 10, 40);
    cfg.baseForegroundColor = UIColor.whiteColor;
    self.presetButton.configuration = cfg;
    self.presetButton.enabled = !d.damaged && !self.busy;
    self.presetMore.enabled = !d.damaged && !self.busy;
    NSMutableArray<UIAction *> *choose = [NSMutableArray array];
    __weak typeof(self) weak = self;
    for (SKModsPreset *p in d.presets) {
        UIAction *a = [UIAction actionWithTitle:p.name image:nil identifier:nil handler:^(UIAction *x) { [weak activatePreset:p.name]; }];
        a.state = [p.name isEqual:d.current] ? UIMenuElementStateOn : UIMenuElementStateOff;
        [choose addObject:a];
    }
    UIAction *custom = [UIAction actionWithTitle:T(@"Custom") image:nil identifier:nil handler:^(UIAction *x) {}];
    custom.attributes = UIMenuElementAttributesDisabled;
    custom.state = d.current ? UIMenuElementStateOff : UIMenuElementStateOn;
    [choose addObject:custom];
    self.presetButton.menu = [UIMenu menuWithChildren:choose];

    SKModsPreset *own = nil;
    for (SKModsPreset *p in d.presets) if (!p.builtin && [p.name isEqual:d.current]) own = p;
    NSMutableArray<UIAction *> *more = [NSMutableArray array];
    [more addObject:[UIAction actionWithTitle:T(@"Save as preset…") image:[UIImage systemImageNamed:@"square.and.arrow.down"] identifier:nil
                                      handler:^(UIAction *x) { [weak askPresetName:nil]; }]];
    if (own) {
        NSString *name = own.name;
        [more addObject:[UIAction actionWithTitle:T(@"Rename preset…") image:[UIImage systemImageNamed:@"pencil"] identifier:nil
                                          handler:^(UIAction *x) { [weak askPresetName:name]; }]];
        UIAction *del = [UIAction actionWithTitle:T(@"Delete preset") image:[UIImage systemImageNamed:@"trash"] identifier:nil
                                          handler:^(UIAction *x) { [weak confirmDeletePreset:name]; }];
        del.attributes = UIMenuElementAttributesDestructive;
        [more addObject:del];
    }
    self.presetMore.menu = [UIMenu menuWithChildren:more];
}

#pragma mark - table

- (NSInteger)numberOfSectionsInTableView:(UITableView *)tableView { return 2; }
- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section { return section == 0 ? 1 : self.rows.count; }

- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)indexPath {
    if (indexPath.section == 0) {
        UITableViewCell *cell = [tableView dequeueReusableCellWithIdentifier:@"header" forIndexPath:indexPath];
        cell.backgroundColor = UIColor.clearColor;
        cell.selectionStyle = UITableViewCellSelectionStyleNone;
        if (self.header.superview != cell.contentView) {
            self.header.translatesAutoresizingMaskIntoConstraints = NO;
            [cell.contentView addSubview:self.header];
            [NSLayoutConstraint activateConstraints:@[
                [self.header.topAnchor constraintEqualToAnchor:cell.contentView.topAnchor], [self.header.bottomAnchor constraintEqualToAnchor:cell.contentView.bottomAnchor],
                [self.header.leadingAnchor constraintEqualToAnchor:cell.contentView.leadingAnchor], [self.header.trailingAnchor constraintEqualToAnchor:cell.contentView.trailingAnchor],
            ]];
        }
        return cell;
    }
    SKModCell *cell = [tableView dequeueReusableCellWithIdentifier:@"mod" forIndexPath:indexPath];
    SKModEntry *e = self.rows[indexPath.row];
    SKModsScanned *m = e.scanned;
    SKModsInfo *info = m.info;
    cell.titleLabel.text = e.title;
    UIImage *icon = self.data.icons[e.file];
    cell.tile.image = icon;
    cell.tileBox.hidden = icon == nil;
    // Deactivate before activating, so two required leading constraints never coexist.
    (icon ? cell.namesFlush : cell.namesAfterTile).active = NO;
    (icon ? cell.namesAfterTile : cell.namesFlush).active = YES;
    NSMutableArray *metaParts = [NSMutableArray array];
    if (info.version) [metaParts addObject:[NSString stringWithFormat:T(@"v%1$@"), info.version]];
    [metaParts addObject:[NSByteCountFormatter stringFromByteCount:e.size countStyle:NSByteCountFormatterCountStyleFile]];
    if (info.author) [metaParts addObject:[NSString stringWithFormat:T(@"by %1$@"), info.author]];
    NSString *meta = [metaParts componentsJoinedByString:@" · "];
    cell.metaLabel.text = meta;
    cell.metaLabel.hidden = meta.length == 0;
    cell.descLabel.text = info.modDescription;
    cell.descLabel.hidden = info.modDescription.length == 0;
    NSMutableArray *details = [NSMutableArray array];
    if (m.modpack) [details addObject:[NSString stringWithFormat:T(@"%1$ld mods inside"), (long)m.parts.count]];
    cell.detailLabel.text = [details componentsJoinedByString:@" · "];
    cell.detailLabel.hidden = details.count == 0;
    for (UIView *v in cell.chips.arrangedSubviews) [v removeFromSuperview];
    for (NSString *t in m.tags) {
        SKChip *chip = [SKChip new];
        chip.text = [self tagLabel:t];
        chip.font = [UIFont preferredFontForTextStyle:UIFontTextStyleCaption2];
        chip.textColor = Secondary();
        chip.layer.cornerRadius = 4;
        chip.layer.borderWidth = 1;
        chip.layer.borderColor = Hairline().CGColor;
        [cell.chips addArrangedSubview:chip];
    }
    for (UIView *v in cell.warnings.arrangedSubviews) [v removeFromSuperview];
    NSMutableArray<NSArray *> *lines = [NSMutableArray array];
    if (!m) [lines addObject:@[ T(@"This file cannot be used"), @YES ]];
    // One line per kind of override ("Overridden by A (2), B (10)") instead of the same words repeated per mod.
    NSMutableArray<NSString *> *overrides = [NSMutableArray array], *overridden = [NSMutableArray array];
    for (SKModsWarning *w in e.warnings) {
        NSString *item = [NSString stringWithFormat:@"%@ (%ld)", w.text, (long)w.count];
        if (w.warningKind == SKModsWarningOverrides) [overrides addObject:item];
        else if (w.warningKind == SKModsWarningOverriddenBy) [overridden addObject:item];
        else [lines addObject:@[ [self warningText:w], @NO ]];
    }
    if (overridden.count) [lines addObject:@[ [NSString stringWithFormat:T(@"Overridden by %1$@"), [overridden componentsJoinedByString:@", "]], @NO ]];
    if (overrides.count) [lines addObject:@[ [NSString stringWithFormat:T(@"Overrides %1$@"), [overrides componentsJoinedByString:@", "]], @NO ]];
    for (NSArray *line in lines) {
        UIColor *color = [line[1] boolValue] ? ErrorColor() : Warning();
        UILabel *l = [self label:UIFontTextStyleFootnote color:color];
        NSTextAttachment *att = [NSTextAttachment new];
        att.image = [[UIImage systemImageNamed:@"exclamationmark.triangle.fill"] imageWithTintColor:color renderingMode:UIImageRenderingModeAlwaysOriginal];
        NSMutableAttributedString *s = [[NSMutableAttributedString alloc] initWithAttributedString:[NSAttributedString attributedStringWithAttachment:att]];
        [s appendAttributedString:[[NSAttributedString alloc] initWithString:[@"  " stringByAppendingString:line[0]]]];
        l.attributedText = s;
        l.textColor = color;
        [cell.warnings addArrangedSubview:l];
    }
    cell.card.layer.borderColor = [self.selected containsObject:e.file] ? Pink().CGColor : Hairline().CGColor;
    cell.card.layer.borderWidth = [self.selected containsObject:e.file] ? 2 : 1;
    BOOL picked = [self.selected containsObject:e.file];
    [SKEventTheme setGlass:self.glass && !picked onCard:cell.card restoreColor:picked ? Hex(0x1A0F16) : Surface()];
    BOOL locked = self.data.damaged || self.busy;
    cell.toggle.on = e.enabled;
    cell.toggle.enabled = !locked;
    cell.toggle.accessibilityLabel = [NSString stringWithFormat:T(@"Switch %1$@ on or off"), e.title];
    NSString *file = e.file;
    __weak typeof(self) weak = self;
    cell.onToggle = ^(BOOL on) { [weak setFiles:@[ file ] enabled:on]; };
    NSUInteger index = [self.data.order indexOfObject:e.file];
    cell.up.hidden = cell.down.hidden = !self.canMove;
    cell.chips.superview.hidden = m.tags.count == 0 && !self.canMove;
    cell.warnings.hidden = cell.warnings.arrangedSubviews.count == 0;
    cell.up.enabled = index > 0;
    cell.down.enabled = index + 1 < self.data.order.count;
    cell.up.accessibilityLabel = T(@"Move up");
    cell.down.accessibilityLabel = T(@"Move down");
    cell.onMove = ^(NSInteger by) { [weak moveFile:file by:by]; };
    return cell;
}

- (NSString *)warningText:(SKModsWarning *)w {
    switch (w.warningKind) {
        case SKModsWarningUnreadable: return T(@"This file cannot be used");
        case SKModsWarningIncompatible: return [NSString stringWithFormat:T(@"Built for game version %1$@"), w.text];
        case SKModsWarningPartSkipped: return [NSString stringWithFormat:T(@"%1$@ could not be read and is skipped"), w.text];
        case SKModsWarningProtectedLeftOut: return [NSString stringWithFormat:T(@"%1$ld protected game files are left out"), (long)w.count];
        case SKModsWarningAllUnderRsrc: return T(@"Every file is inside rsrc/, which the game is not known to read");
        case SKModsWarningBadModJson: return T(@"Its mod.json cannot be read");
        case SKModsWarningOverrides:
        case SKModsWarningOverriddenBy: return w.text;
    }
}

- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)indexPath {
    [tableView deselectRowAtIndexPath:indexPath animated:NO];
    if (indexPath.section == 1 && self.selected.count > 0) [self toggleSelected:self.rows[indexPath.row].file];
}

- (void)onLongPress:(UILongPressGestureRecognizer *)g {
    if (g.state != UIGestureRecognizerStateBegan) return;
    NSIndexPath *p = [self.table indexPathForRowAtPoint:[g locationInView:self.table]];
    if (p && p.section == 1) [self toggleSelected:self.rows[p.row].file];
}

#pragma mark - selection and bulk

- (void)toggleSelected:(NSString *)file {
    if ([self.selected containsObject:file]) [self.selected removeObject:file];
    else [self.selected addObject:file];
    [self render];
}

- (void)onClearSelection { [self.selected removeAllObjects]; [self render]; }

- (void)renderSelection {
    BOOL on = self.selected.count > 0;
    self.selectionBar.hidden = !on;
    self.selCount.text = [NSString stringWithFormat:T(@"%1$ld selected"), (long)self.selected.count];
    BOOL locked = self.data.damaged || self.busy;
    self.selEnable.enabled = self.selDisable.enabled = self.selRemove.enabled = !locked;
    CGFloat inset = on ? 64 : 0;
    self.table.contentInset = UIEdgeInsetsMake(0, 0, inset, 0);
}

- (void)onBulkEnable { [self setFiles:self.selected.array enabled:YES]; }
- (void)onBulkDisable { [self setFiles:self.selected.array enabled:NO]; }

- (void)onBulkRemove {
    NSArray<NSString *> *files = self.selected.array;
    if (!files.count) return;
    UIAlertController *a = [UIAlertController alertControllerWithTitle:[NSString stringWithFormat:T(@"Remove %1$ld mods?"), (long)files.count]
                                                               message:T(@"The files are deleted from the mods folder. Mods from SirDank's Modpack come back at the next update.")
                                                        preferredStyle:UIAlertControllerStyleAlert];
    [a addAction:[UIAlertAction actionWithTitle:T(@"Cancel") style:UIAlertActionStyleCancel handler:nil]];
    [a addAction:[UIAlertAction actionWithTitle:T(@"Remove") style:UIAlertActionStyleDestructive handler:^(UIAlertAction *x) {
      NSString *dir = [self modsDir];
      [self mutate:^NSString * {
        NSMutableArray *failed = [NSMutableArray array];
        for (NSString *f in files) if (![NSFileManager.defaultManager removeItemAtPath:[dir stringByAppendingPathComponent:f] error:nil]) [failed addObject:f];
        NSError *e = nil;
        [SKModsStore updateDirectory:dir change:^SKModsState *(SKModsState *s, NSError **er) {
          for (NSString *f in files) if (![failed containsObject:f]) s = [s forget:f];
          return s;
        } error:&e];
        dispatch_async(dispatch_get_main_queue(), ^{ [self.selected removeAllObjects]; });
        return failed.count ? [NSString stringWithFormat:T(@"Could not remove %1$@"), failed.firstObject] : nil;
      }];
    }]];
    [self presentViewController:a animated:[self animates] completion:nil];
}

- (void)setFiles:(NSArray<NSString *> *)files enabled:(BOOL)on {
    NSString *dir = [self modsDir];
    [self mutate:^NSString * {
      [SKModsStore updateDirectory:dir change:^SKModsState *(SKModsState *s, NSError **e) { return [s withEnabled:files on:on]; } error:nil];
      return nil;
    }];
}

/// Runs a change to the folder or the state off the main thread, shows the message it returns, then reads everything again.
- (void)mutate:(NSString *_Nullable (^)(void))change {
    if (self.busy) return;
    self.busy = YES;
    [self render];
    dispatch_async(self.work, ^{
      NSString *message = change();
      dispatch_async(dispatch_get_main_queue(), ^{
        self.busy = NO;
        [self refresh];
        if (message) [self alertTitle:T(@"Mods") message:message];
      });
    });
}

- (void)alertTitle:(NSString *)title message:(NSString *)message {
    UIAlertController *a = [UIAlertController alertControllerWithTitle:title message:message preferredStyle:UIAlertControllerStyleAlert];
    [a addAction:[UIAlertAction actionWithTitle:@"OK" style:UIAlertActionStyleDefault handler:nil]];
    [self presentViewController:a animated:[self animates] completion:nil];
}

#pragma mark - order

- (void)onAutoOrder {
    BOOL on = self.autoOrder.isOn;
    NSArray *shown = self.data.order;
    NSString *dir = [self modsDir];
    [self mutate:^NSString * {
      [SKModsStore updateDirectory:dir change:^SKModsState *(SKModsState *s, NSError **e) { return [s withAutoSort:on shown:shown]; } error:nil];
      return nil;
    }];
}

- (void)moveFile:(NSString *)file by:(NSInteger)by {
    NSArray *shown = self.data.order;
    NSInteger to = (NSInteger)[shown indexOfObject:file] + by;
    NSString *dir = [self modsDir];
    [self mutate:^NSString * {
      [SKModsStore updateDirectory:dir change:^SKModsState *(SKModsState *s, NSError **e) { return [s moved:shown file:file to:to error:e]; } error:nil];
      return nil;
    }];
}

#pragma mark - presets

- (void)activatePreset:(NSString *)name {
    NSSet *present = self.data.present, *synced = self.data.synced;
    NSString *dir = [self modsDir];
    [self mutate:^NSString * {
      [SKModsStore updateDirectory:dir change:^SKModsState *(SKModsState *s, NSError **e) { return [s withPreset:name present:present synced:synced error:e]; } error:nil];
      return nil;
    }];
}

/// `renaming` is the preset being renamed, nil to save what is on now.
- (void)askPresetName:(nullable NSString *)renaming {
    SKModsLoaded *d = self.data;
    NSSet *taken = [NSSet setWithArray:d.state.presets.allKeys];
    UIAlertController *a = [UIAlertController alertControllerWithTitle:renaming ? T(@"Rename preset") : T(@"Save as preset")
                                                               message:renaming ? nil : T(@"A preset keeps which mods are on. Choose it later to switch to exactly those mods.")
                                                        preferredStyle:UIAlertControllerStyleAlert];
    [a addTextFieldWithConfigurationHandler:^(UITextField *f) {
      f.placeholder = T(@"Preset name");
      f.text = renaming;
      f.clearButtonMode = UITextFieldViewModeWhileEditing;
    }];
    [a addAction:[UIAlertAction actionWithTitle:T(@"Cancel") style:UIAlertActionStyleCancel handler:nil]];
    UIAlertAction *ok = [UIAlertAction actionWithTitle:renaming ? T(@"Rename") : T(@"Save") style:UIAlertActionStyleDefault handler:^(UIAlertAction *x) {
      NSString *clean = [SKModsStore cleanPresetName:a.textFields.firstObject.text error:nil];
      if (!clean) return;
      NSString *dir = [self modsDir];
      NSSet *present = d.present;
      [self mutate:^NSString * {
        [SKModsStore updateDirectory:dir change:^SKModsState *(SKModsState *s, NSError **e) {
          return renaming ? [s renamedPreset:renaming to:clean error:e] : [s savedPreset:clean enabledNow:[s enabledNow:present] saved:nil error:e];
        } error:nil];
        return nil;
      }];
    }];
    [a addAction:ok];
    a.preferredAction = ok;
    UITextField *field = a.textFields.firstObject;
    void (^check)(void) = ^{
      NSString *clean = [SKModsStore cleanPresetName:field.text error:nil];
      BOOL clash = clean && renaming && [taken containsObject:clean] && ![clean isEqual:renaming];
      BOOL valid = clean && !clash;
      ok.enabled = valid;
      if (field.text.length && !valid) a.message = T(@"This name is not available.");
      else if (valid && !renaming && [taken containsObject:clean]) a.message = T(@"A preset with this name exists. Saving replaces it.");
      else a.message = renaming ? nil : T(@"A preset keeps which mods are on. Choose it later to switch to exactly those mods.");
    };
    [field addAction:[UIAction actionWithHandler:^(UIAction *x) { check(); }] forControlEvents:UIControlEventEditingChanged];
    check();
    [self presentViewController:a animated:[self animates] completion:nil];
}

- (void)confirmDeletePreset:(NSString *)name {
    UIAlertController *a = [UIAlertController alertControllerWithTitle:[NSString stringWithFormat:T(@"Delete preset “%1$@”?"), name]
                                                               message:T(@"The mods stay as they are.") preferredStyle:UIAlertControllerStyleAlert];
    [a addAction:[UIAlertAction actionWithTitle:T(@"Cancel") style:UIAlertActionStyleCancel handler:nil]];
    [a addAction:[UIAlertAction actionWithTitle:T(@"Delete") style:UIAlertActionStyleDestructive handler:^(UIAlertAction *x) {
      NSString *dir = [self modsDir];
      [self mutate:^NSString * {
        [SKModsStore updateDirectory:dir change:^SKModsState *(SKModsState *s, NSError **e) { return [s deletedPreset:name error:e]; } error:nil];
        return nil;
      }];
    }]];
    [self presentViewController:a animated:[self animates] completion:nil];
}

- (void)onResetState {
    UIAlertController *a = [UIAlertController alertControllerWithTitle:T(@"Reset mod settings?")
                                                               message:T(@"Every mod will be switched on again and your presets and order are forgotten. The mod files are kept.")
                                                        preferredStyle:UIAlertControllerStyleAlert];
    [a addAction:[UIAlertAction actionWithTitle:T(@"Cancel") style:UIAlertActionStyleCancel handler:nil]];
    [a addAction:[UIAlertAction actionWithTitle:T(@"Reset mod settings") style:UIAlertActionStyleDestructive handler:^(UIAlertAction *x) {
      NSString *path = [[self modsDir] stringByAppendingPathComponent:SKModsStateFile];
      [self mutate:^NSString * { [NSFileManager.defaultManager removeItemAtPath:path error:nil]; return nil; }];
    }]];
    [self presentViewController:a animated:[self animates] completion:nil];
}

#pragma mark - search and filters

- (void)searchBar:(UISearchBar *)searchBar textDidChange:(NSString *)text {
    self.query = text ?: @"";
    [self render];
}
- (void)searchBarSearchButtonClicked:(UISearchBar *)searchBar { [searchBar resignFirstResponder]; }

- (void)onClearFilters {
    self.status = SKModsStatusAll;
    self.tag = @"";
    self.search.text = @"";
    self.query = @"";
    [self render];
}

#pragma mark - adding

- (void)onAdd {
    UIDocumentPickerViewController *picker = [[UIDocumentPickerViewController alloc] initForOpeningContentTypes:@[ UTTypeData ] asCopy:YES];
    picker.allowsMultipleSelection = YES;
    picker.delegate = self;
    [self presentViewController:picker animated:[self animates] completion:nil];
}

- (void)documentPicker:(UIDocumentPickerViewController *)controller didPickDocumentsAtURLs:(NSArray<NSURL *> *)urls {
    if (self.busy || urls.count == 0) return;
    self.busy = YES;
    [self render];
    NSString *dir = [self modsDir];
    NSString *game = [SKModManager gameVersion];
    NSSet *prot = [SKModManager protectedFiles];
    dispatch_async(self.work, ^{
      NSMutableArray<NSArray *> *results = [NSMutableArray array];  // name, result
      for (NSURL *url in urls) {
          NSString *name = url.lastPathComponent;
          NSNumber *size = nil;
          [url getResourceValue:&size forKey:NSURLFileSizeKey error:nil];
          SKModsImportResult *r = [SKModsImport addToDirectory:dir name:name size:size ? size.longLongValue : -1 gameVersion:game protectedFiles:prot
                                                          open:^NSInputStream * { return [NSInputStream inputStreamWithURL:url]; }];
          [results addObject:@[ name, r ]];
          [NSFileManager.defaultManager removeItemAtURL:url error:nil];
      }
      dispatch_async(dispatch_get_main_queue(), ^{
        self.busy = NO;
        [self refresh];
        NSMutableArray<NSString *> *lines = [NSMutableArray array];
        NSInteger added = 0;
        NSString *addedName = nil;
        BOOL refused = NO;
        for (NSArray *pair in results) {
            SKModsImportResult *r = pair[1];
            if (r.refused) {
                refused = YES;
                [lines addObject:[NSString stringWithFormat:T(@"%1$@: %2$@"), pair[0], [self refuseText:r.why]]];
            } else {
                added++;
                addedName = r.addedAs;
                if (r.renamed) [lines addObject:[NSString stringWithFormat:T(@"%1$@ was added as %2$@ because that name was taken."), pair[0], r.addedAs]];
            }
        }
        if (lines.count) [self alertTitle:refused ? T(@"Some files were not added") : T(@"Mods") message:[lines componentsJoinedByString:@"\n\n"]];
        else if (added) UIAccessibilityPostNotification(UIAccessibilityAnnouncementNotification,
                                                        added == 1 ? [NSString stringWithFormat:T(@"Added %1$@"), addedName] : [NSString stringWithFormat:T(@"Added %1$ld mods"), (long)added]);
      });
    });
}

- (NSString *)refuseText:(SKModsWhy)why {
    switch (why) {
        case SKModsWhyNotAModFile: return T(@"not a .zip, .jar or .modpack file");
        case SKModsWhyHiddenName: return T(@"a name that starts with a dot is hidden and would be ignored");
        case SKModsWhyBadName: return T(@"its name cannot be used as a mod file name");
        case SKModsWhyTooLarge: return T(@"too large (over 1 GiB)");
        case SKModsWhyNotUsable: return T(@"not a usable mod");
        case SKModsWhyEmptyModpack: return T(@"a modpack with no readable mods inside");
        case SKModsWhyNoFiles: return T(@"holds no files a mod could change");
        case SKModsWhyUnreadable: return T(@"cannot be read");
        case SKModsWhyCopyFailed: return T(@"could not be copied");
        case SKModsWhyTooManySameName: return T(@"too many mods with this name");
    }
}

#pragma mark - SirDank's Modpack

- (void)adoptPackStatus:(nullable SKModPackStatus *)s {
    if (!s) { self.packState = 0; return; }
    switch (s.state) {
        case SKModPackStateNotInstalled: self.packState = 1; break;
        case SKModPackStateUpdate: self.packState = 2; self.packFiles = s.toDownload + s.toDelete; break;
        case SKModPackStateCurrent: self.packState = 3; break;
    }
}

- (void)checkPack {
    self.packState = 0;
    [self renderPack];
    [SKModManager.sharedManager checkModpackStatusWithCompletion:^(SKModPackStatus *status) {
      if (status) [self adoptPackStatus:status];
      else self.packState = SKModManager.sharedManager.modpackCheckLimited ? 5 : 4;
      [self renderPack];
      if (status) [self refresh];
    }];
}

- (void)renderPack {
    if (self.packRunning) {
        self.packAction.hidden = YES;
        self.packCancel.hidden = NO;
        self.packProgress.hidden = NO;
        self.packAction.superview.hidden = NO;
        return;
    }
    self.packCancel.hidden = YES;
    self.packProgress.hidden = YES;
    switch (self.packState) {
        case 0: self.packStatus.text = T(@"Checking…"); break;
        case 1: self.packStatus.text = T(@"Not installed"); break;
        case 2: self.packStatus.text = [NSString stringWithFormat:T(@"Update available: %1$ld files to fetch or remove"), (long)self.packFiles]; break;
        case 3: self.packStatus.text = T(@"Up to date"); break;
        case 5: self.packStatus.text = T(@"GitHub is limiting requests from this connection. Try again in an hour."); break;
        default: self.packStatus.text = T(@"Could not check for updates"); break;
    }
    self.packAction.hidden = self.packState == 3 || self.packState == 0;
    UIButtonConfiguration *c = self.packAction.configuration;
    c.title = self.packState == 2 ? T(@"Update") : (self.packState >= 4 ? T(@"Retry") : T(@"Install"));
    self.packAction.configuration = c;
    self.packAction.enabled = !self.busy;
    self.packAction.superview.hidden = self.packAction.hidden;
}

- (void)onPackAction {
    if (self.packState >= 4) [self checkPack];
    else [self runSync];
}

- (void)onPackCancel { self.packCancelFlag = YES; }

- (void)runSync {
    if (self.packRunning || self.busy) return;
    self.busy = YES;
    self.packRunning = YES;
    self.packCancelFlag = NO;
    self.packStatus.text = T(@"Reading the modpack list…");
    self.packProgress.progress = 0;
    [self renderPack];
    [self render];
    [SKModManager.sharedManager
        syncModpackWithProgress:^(NSInteger current, NSInteger total) {
          self.packStatus.text = [NSString stringWithFormat:T(@"File %1$ld of %2$ld"), (long)current, (long)total];
          self.packProgress.progress = total ? (float)current / total : 0;
        }
        cancel:^BOOL { return self.packCancelFlag; }
        completion:^(SKModSyncReport *report, NSError *error) {
          self.packRunning = NO;
          self.busy = NO;
          [self refresh];
          if (!report) {
              self.packState = error.code == 13 ? 5 : 4;
              [self renderPack];
              if (!(error.code == 13 || error.code == 2)) SKReportFailure(@"mods_download_failed", error.localizedDescription, nil);
              [self alertTitle:T(@"SirDank's Modpack") message:error.code == 13 ? T(@"GitHub is limiting requests from this connection. Try again in an hour.") : T(@"The connection dropped. Check your connection and try again.")];
              return;
          }
          [self adoptPackStatus:SKModManager.sharedManager.modpackStatus];
          if (report.failed.count || report.cancelled) [self checkPack];
          else [self renderPack];
          NSMutableString *text = [NSMutableString string];
          if (report.cancelled) [text appendString:T(@"Stopped. Nothing was removed.")];
          else [text appendFormat:T(@"Downloaded %1$ld, already current %2$ld, removed %3$ld."), (long)report.downloaded, (long)report.skipped, (long)report.deleted];
          if (report.failed.count) [text appendFormat:@"\n\n%@", [NSString stringWithFormat:T(@"Could not update %1$ld: %2$@"), (long)report.failed.count, [report.failed componentsJoinedByString:@"; "]]];
          if (report.failed.count == 0 && !report.cancelled) UIAccessibilityPostNotification(UIAccessibilityAnnouncementNotification, text);
          else [self alertTitle:T(@"SirDank's Modpack") message:text];
        }];
}

#pragma mark - misc

- (void)onBack {
    if (self.selected.count) { [self onClearSelection]; return; }
    [self dismissViewControllerAnimated:[self animates] completion:nil];
}

@end
