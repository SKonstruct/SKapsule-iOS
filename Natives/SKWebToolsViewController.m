#import "SKWebToolsViewController.h"
#import <WebKit/WebKit.h>
#import "SKEventTheme.h"
#import "SKGround.h"
#import "utils.h"

@interface SKWebSite : NSObject
@property (nonatomic, copy) NSString *name;
@property (nonatomic, copy) NSString *host;
@property (nonatomic, copy) NSString *url;
@property (nonatomic, copy) NSString *hint;
@property (nonatomic, copy) NSString *icon;
@property (nonatomic) BOOL fullBleed;
@end
@implementation SKWebSite
@end

static SKWebSite *SKMakeSite(NSString *name, NSString *host, NSString *url, NSString *hint, NSString *icon) {
    SKWebSite *site = [SKWebSite new];
    site.name = name;
    site.host = host;
    site.url = url;
    site.hint = hint;
    site.icon = icon;
    return site;
}

@interface SKWebToolsViewController () <WKNavigationDelegate, WKUIDelegate>
@property (nonatomic, strong) NSArray<SKWebSite *> *sites;
@property (nonatomic, strong) SKWebSite *current;
@property (nonatomic, strong) UILabel *titleLabel;
@property (nonatomic, strong) UILabel *subtitleLabel;
@property (nonatomic, strong) UIButton *backButton;
@property (nonatomic, strong) UIButton *reloadButton;
@property (nonatomic, strong) UIButton *browserButton;
@property (nonatomic, strong) UIButton *hideButton;
@property (nonatomic, strong) UIProgressView *progress;
@property (nonatomic, strong) UIScrollView *listScroll;
@property (nonatomic, strong) WKWebView *webView;
@property (nonatomic, strong) NSMutableArray<UIView *> *rows;
@end

@implementation SKWebToolsViewController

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
    self.sites = @[
        SKMakeSite(@"Auction House", @"sk-ah.com", @"https://sk-ah.com/",
                   NSLocalizedString(@"Auction House prices: search by item, UVs and price, and set alerts.", nil),
                   @"Site_ah"),
        SKMakeSite(@"Kozmas", @"kozmas.gg", @"https://www.kozmas.gg/",
                   NSLocalizedString(@"Find items, discover merchants with stock, and build your next costume.", nil),
                   @"Site_kozmas"),
        SKMakeSite(
            @"Gate map viewer", @"dankware.alwaysdata.net",
            @"https://dankware.alwaysdata.net/spiral-knights/gatemap-viewer",
            NSLocalizedString(
                @"Look through the Spiral Knights gate maps. A fork of a community viewer, run by SirDank.", nil),
            @"Site_gatemap"),
    ];
    for (SKWebSite *site in self.sites) site.fullBleed = ![site.icon isEqualToString:@"Site_kozmas"];

    UIColor *pink = [UIColor colorWithRed:0xAB / 255.0 green:0x4A / 255.0 blue:0x81 / 255.0 alpha:1];
    self.titleLabel = [UILabel new];
    self.titleLabel.text = NSLocalizedString(@"Web Tools", nil);
    self.titleLabel.textColor = UIColor.whiteColor;
    self.titleLabel.font = SKTitleFont(17);
    self.titleLabel.lineBreakMode = NSLineBreakByTruncatingTail;
    [self.titleLabel setContentCompressionResistancePriority:UILayoutPriorityDefaultLow
                                                     forAxis:UILayoutConstraintAxisHorizontal];

    self.reloadButton = [self iconButton:@"arrow.clockwise"
                                   label:NSLocalizedString(@"Reload", nil)
                                   color:UIColor.whiteColor
                                  action:@selector(onReload)];
    self.browserButton = [self iconButton:@"arrow.up.right.square"
                                    label:NSLocalizedString(@"Open in browser", nil)
                                    color:UIColor.whiteColor
                                   action:@selector(onBrowser)];
    self.backButton = [self iconButton:@"chevron.backward"
                                 label:NSLocalizedString(@"Back", nil)
                                 color:pink
                                action:@selector(onBack)];
    self.hideButton = [self iconButton:@"chevron.down"
                                 label:NSLocalizedString(@"Keep open and return to the launcher", nil)
                                 color:UIColor.whiteColor
                                action:@selector(onHide)];
    self.reloadButton.hidden = self.browserButton.hidden = self.hideButton.hidden = YES;

    self.subtitleLabel = [UILabel new];
    self.subtitleLabel.hidden = YES;
    self.subtitleLabel.textColor = [UIColor colorWithWhite:0xA6 / 255.0 alpha:1];
    self.subtitleLabel.font = [UIFont systemFontOfSize:12];
    UIStackView *titles = [[UIStackView alloc] initWithArrangedSubviews:@[self.titleLabel, self.subtitleLabel]];
    titles.axis = UILayoutConstraintAxisVertical;
    [titles setContentCompressionResistancePriority:UILayoutPriorityDefaultLow
                                            forAxis:UILayoutConstraintAxisHorizontal];

    UIStackView *bar = [[UIStackView alloc]
        initWithArrangedSubviews:@[self.backButton, titles, self.reloadButton, self.browserButton, self.hideButton]];
    bar.axis = UILayoutConstraintAxisHorizontal;
    bar.alignment = UIStackViewAlignmentCenter;
    bar.spacing = 4;
    [bar setCustomSpacing:8 afterView:self.backButton];
    bar.translatesAutoresizingMaskIntoConstraints = NO;
    [self.view addSubview:bar];

    self.progress = [[UIProgressView alloc] initWithProgressViewStyle:UIProgressViewStyleBar];
    self.progress.progressTintColor = pink;
    self.progress.trackTintColor = UIColor.clearColor;
    self.progress.hidden = YES;
    self.progress.translatesAutoresizingMaskIntoConstraints = NO;
    [self.view addSubview:self.progress];

    self.listScroll = [UIScrollView new];
    self.listScroll.translatesAutoresizingMaskIntoConstraints = NO;
    [self.view addSubview:self.listScroll];
    [self buildList];

    UILayoutGuide *safe = self.view.safeAreaLayoutGuide;
    [NSLayoutConstraint activateConstraints:@[
        [bar.topAnchor constraintEqualToAnchor:safe.topAnchor constant:8],
        [bar.leadingAnchor constraintEqualToAnchor:safe.leadingAnchor constant:8],
        [bar.trailingAnchor constraintEqualToAnchor:safe.trailingAnchor constant:-8],
        [self.progress.topAnchor constraintEqualToAnchor:bar.bottomAnchor constant:6],
        [self.progress.leadingAnchor constraintEqualToAnchor:safe.leadingAnchor],
        [self.progress.trailingAnchor constraintEqualToAnchor:safe.trailingAnchor],
        [self.listScroll.topAnchor constraintEqualToAnchor:self.progress.bottomAnchor],
        [self.listScroll.leadingAnchor constraintEqualToAnchor:safe.leadingAnchor],
        [self.listScroll.trailingAnchor constraintEqualToAnchor:safe.trailingAnchor],
        [self.listScroll.bottomAnchor constraintEqualToAnchor:self.view.bottomAnchor],
    ]];
}

- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];
    [self applyEventTheme];
}

- (void)applyEventTheme {
    BOOL glass = [SKEventTheme syncOnHost:self.view];
    for (UIView *row in self.rows)
        [SKEventTheme setGlass:glass onCard:row restoreColor:[UIColor colorWithWhite:0x26 / 255.0 alpha:1]];
}

- (void)viewWillDisappear:(BOOL)animated {
    [super viewWillDisappear:animated];
    [SKEventTheme pauseOnHost:self.view];
}

- (UIButton *)iconButton:(NSString *)symbol label:(NSString *)label color:(UIColor *)color action:(SEL)action {
    UIButton *button = [UIButton buttonWithType:UIButtonTypeSystem];
    UIImageSymbolConfiguration *config =
        [UIImageSymbolConfiguration configurationWithPointSize:18 weight:UIImageSymbolWeightSemibold];
    [button setImage:[UIImage systemImageNamed:symbol withConfiguration:config] forState:UIControlStateNormal];
    button.tintColor = color;
    button.accessibilityLabel = label;
    [button.widthAnchor constraintEqualToConstant:44].active = YES;
    [button.heightAnchor constraintEqualToConstant:44].active = YES;
    [button addTarget:self action:action forControlEvents:UIControlEventTouchUpInside];
    return button;
}

- (void)buildList {
    UIStackView *stack = [UIStackView new];
    stack.axis = UILayoutConstraintAxisVertical;
    stack.spacing = 12;
    stack.translatesAutoresizingMaskIntoConstraints = NO;
    [self.listScroll addSubview:stack];
    self.rows = [NSMutableArray array];
    for (NSUInteger i = 0; i < self.sites.count; i++) {
        SKWebSite *site = self.sites[i];
        UIButton *row = [UIButton buttonWithType:UIButtonTypeCustom];
        [self.rows addObject:row];
        row.tag = (NSInteger)i;
        row.backgroundColor = [UIColor colorWithWhite:0x26 / 255.0 alpha:1];
        row.layer.cornerRadius = 16;
        row.layer.borderWidth = 1;
        row.layer.borderColor = [UIColor colorWithWhite:1 alpha:0.14].CGColor;
        [row addTarget:self action:@selector(onSite:) forControlEvents:UIControlEventTouchUpInside];

        UIView *tile = [UIView new];
        tile.backgroundColor = UIColor.blackColor;
        tile.layer.cornerRadius = 12;
        tile.clipsToBounds = YES;
        tile.userInteractionEnabled = NO;
        tile.translatesAutoresizingMaskIntoConstraints = NO;
        UIImageView *icon = [[UIImageView alloc] initWithImage:[UIImage imageNamed:site.icon]];
        icon.contentMode = site.fullBleed ? UIViewContentModeScaleAspectFill : UIViewContentModeScaleAspectFit;
        icon.translatesAutoresizingMaskIntoConstraints = NO;
        [tile addSubview:icon];

        UILabel *name = [UILabel new];
        name.text = site.name;
        name.textColor = UIColor.whiteColor;
        name.font = [UIFont systemFontOfSize:16 weight:UIFontWeightBold];
        UILabel *host = [UILabel new];
        host.text = site.host;
        host.textColor = [UIColor colorWithRed:0xE0 / 255.0 green:0x8B / 255.0 blue:0xBB / 255.0 alpha:1];
        host.font = [UIFont systemFontOfSize:12];
        UILabel *hint = [UILabel new];
        hint.text = site.hint;
        hint.textColor = [UIColor colorWithWhite:0xA6 / 255.0 alpha:1];
        hint.font = [UIFont systemFontOfSize:13];
        hint.numberOfLines = 0;
        UIStackView *text = [[UIStackView alloc] initWithArrangedSubviews:@[name, host, hint]];
        text.axis = UILayoutConstraintAxisVertical;
        text.spacing = 2;
        [text setCustomSpacing:4 afterView:host];
        text.userInteractionEnabled = NO;
        text.translatesAutoresizingMaskIntoConstraints = NO;

        UIImageView *chevron = [[UIImageView alloc] initWithImage:[UIImage systemImageNamed:@"chevron.right"]];
        chevron.tintColor = [UIColor colorWithWhite:0xA6 / 255.0 alpha:1];
        chevron.translatesAutoresizingMaskIntoConstraints = NO;

        [row addSubview:tile];
        [row addSubview:text];
        [row addSubview:chevron];
        [NSLayoutConstraint activateConstraints:@[
            [tile.leadingAnchor constraintEqualToAnchor:row.leadingAnchor constant:14],
            [tile.centerYAnchor constraintEqualToAnchor:row.centerYAnchor],
            [tile.widthAnchor constraintEqualToConstant:52],
            [tile.heightAnchor constraintEqualToConstant:52],
            [icon.centerXAnchor constraintEqualToAnchor:tile.centerXAnchor],
            [icon.centerYAnchor constraintEqualToAnchor:tile.centerYAnchor],
            [icon.widthAnchor constraintEqualToConstant:site.fullBleed ? 52 : 36],
            [icon.heightAnchor constraintEqualToConstant:site.fullBleed ? 52 : 36],
            [text.leadingAnchor constraintEqualToAnchor:tile.trailingAnchor constant:14],
            [text.topAnchor constraintEqualToAnchor:row.topAnchor constant:14],
            [text.bottomAnchor constraintEqualToAnchor:row.bottomAnchor constant:-14],
            [text.trailingAnchor constraintEqualToAnchor:chevron.leadingAnchor constant:-10],
            [chevron.trailingAnchor constraintEqualToAnchor:row.trailingAnchor constant:-14],
            [chevron.centerYAnchor constraintEqualToAnchor:row.centerYAnchor],
            [chevron.widthAnchor constraintEqualToConstant:12],
        ]];
        [stack addArrangedSubview:row];
    }
    UILayoutGuide *content = self.listScroll.contentLayoutGuide;
    [NSLayoutConstraint activateConstraints:@[
        [stack.topAnchor constraintEqualToAnchor:content.topAnchor constant:16],
        [stack.bottomAnchor constraintEqualToAnchor:content.bottomAnchor constant:-16],
        [stack.leadingAnchor constraintEqualToAnchor:content.leadingAnchor constant:16],
        [stack.trailingAnchor constraintEqualToAnchor:content.trailingAnchor constant:-16],
        [stack.widthAnchor constraintEqualToAnchor:self.listScroll.frameLayoutGuide.widthAnchor constant:-32],
    ]];
}

- (void)onSite:(UIButton *)row {
    [self openSite:self.sites[(NSUInteger)row.tag]];
}

- (void)openSite:(SKWebSite *)site {
    self.current = site;
    WKWebViewConfiguration *config = [WKWebViewConfiguration new];
    config.websiteDataStore = WKWebsiteDataStore.defaultDataStore;
    self.webView = [[WKWebView alloc] initWithFrame:CGRectZero configuration:config];
    self.webView.navigationDelegate = self;
    self.webView.UIDelegate = self;
    self.webView.allowsBackForwardNavigationGestures = YES;
    self.webView.opaque = NO;
    self.webView.backgroundColor = UIColor.blackColor;
    self.webView.translatesAutoresizingMaskIntoConstraints = NO;
    [self.view addSubview:self.webView];
    [NSLayoutConstraint activateConstraints:@[
        [self.webView.topAnchor constraintEqualToAnchor:self.progress.bottomAnchor],
        [self.webView.leadingAnchor constraintEqualToAnchor:self.view.safeAreaLayoutGuide.leadingAnchor],
        [self.webView.trailingAnchor constraintEqualToAnchor:self.view.safeAreaLayoutGuide.trailingAnchor],
        [self.webView.bottomAnchor constraintEqualToAnchor:self.view.bottomAnchor],
    ]];
    [self.webView addObserver:self forKeyPath:@"estimatedProgress" options:NSKeyValueObservingOptionNew context:NULL];
    self.titleLabel.text = site.name;
    self.subtitleLabel.text = site.host;
    self.subtitleLabel.hidden = NO;
    self.listScroll.hidden = YES;
    self.reloadButton.hidden = self.browserButton.hidden = self.hideButton.hidden = NO;
    [self.webView loadRequest:[NSURLRequest requestWithURL:[NSURL URLWithString:site.url]]];
}

- (void)showList {
    [self.webView removeObserver:self forKeyPath:@"estimatedProgress"];
    [self.webView removeFromSuperview];
    self.webView = nil;
    self.current = nil;
    self.progress.hidden = YES;
    self.titleLabel.text = NSLocalizedString(@"Web Tools", nil);
    self.subtitleLabel.hidden = YES;
    self.listScroll.hidden = NO;
    self.reloadButton.hidden = self.browserButton.hidden = self.hideButton.hidden = YES;
}

- (void)onBack {
    if (self.webView.canGoBack) {
        [self.webView goBack];
    } else if (self.current) {
        [self showList];
    } else {
        [self dismissViewControllerAnimated:YES completion:nil];
    }
}

// The open site stays alive in this controller; the launcher keeps the controller, so reopening Web Tools returns to it.
- (void)onHide {
    [self dismissViewControllerAnimated:YES completion:nil];
}

- (void)onReload {
    [self.webView reload];
}

- (void)onBrowser {
    NSURL *url = self.webView.URL ?: [NSURL URLWithString:self.current.url];
    if (url) [UIApplication.sharedApplication openURL:url options:@{} completionHandler:nil];
}

- (void)observeValueForKeyPath:(NSString *)keyPath
                      ofObject:(id)object
                        change:(NSDictionary *)change
                       context:(void *)context {
    if (object != self.webView) return;
    double value = self.webView.estimatedProgress;
    self.progress.hidden = value >= 1.0;
    [self.progress setProgress:(float)value animated:YES];
}

- (void)dealloc {
    if (self.webView) [self.webView removeObserver:self forKeyPath:@"estimatedProgress"];
}

#pragma mark - WKNavigationDelegate

- (void)webView:(WKWebView *)webView
    decidePolicyForNavigationAction:(WKNavigationAction *)action
                    decisionHandler:(void (^)(WKNavigationActionPolicy))handler {
    NSString *scheme = action.request.URL.scheme.lowercaseString;
    if ([scheme isEqualToString:@"https"] || [scheme isEqualToString:@"http"] || [scheme isEqualToString:@"about"]) {
        handler(WKNavigationActionPolicyAllow);
        return;
    }
    // Other schemes (app links) leave for their app.
    if (action.request.URL)
        [UIApplication.sharedApplication openURL:action.request.URL options:@{} completionHandler:nil];
    handler(WKNavigationActionPolicyCancel);
}

#pragma mark - WKUIDelegate

/// target=_blank links (sign-in popups, external links) load in the same view; there is no tab strip.
- (WKWebView *)webView:(WKWebView *)webView
    createWebViewWithConfiguration:(WKWebViewConfiguration *)configuration
               forNavigationAction:(WKNavigationAction *)action
                    windowFeatures:(WKWindowFeatures *)windowFeatures {
    if (!action.targetFrame.isMainFrame) [webView loadRequest:action.request];
    return nil;
}

@end
