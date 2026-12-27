#import "LauncherViewController.h"
#import <SafariServices/SafariServices.h>
#import <UniformTypeIdentifiers/UniformTypeIdentifiers.h>
#import "GameViewController.h"
#import "SKBuiltinJIT.h"
#import "SKControlsEditorViewController.h"
#import "SKCredentials.h"
#import "SKGfxSettings.h"
#import "SKGround.h"
#import "SKInstaller.h"
#import "SKJITSetupViewController.h"
#import "SKModManager.h"
#import "SKBrandLogo.h"
#import "SKNewsArt.h"
#import "SKNewsFeed.h"
#import "SKReporter.h"
#import "SKServers.h"
#import "SKTouchControls.h"
#import "SKModsViewController.h"
#import "SKEditorsPack.h"
#import "SKEventMusic.h"
#import "SKEventTheme.h"
#import "SKSnowView.h"
#import "SKWebToolsViewController.h"
#import "SKZipUtils.h"
#import "config.h"
#import "utils.h"

/// Steam only knows Steam players; the count is scaled for standalone installs, as KnightLauncher does.
static const float kPlayerEstimateMult = 1.4f;

static const CGFloat kSidebarWidth = 360;

@interface LauncherViewController () <UITextViewDelegate, UIScrollViewDelegate>
@property (nonatomic, strong) UITextView *creditView;
@property (nonatomic, strong) SKWebToolsViewController *webTools;
@property (nonatomic, strong) UISegmentedControl *modeSegmentedControl;
@property (nonatomic, strong) UIStackView *serverStack;
@property (nonatomic, strong) UILabel *serverNameLabel;
@property (nonatomic, strong) UIControl *serverPick;
@property (nonatomic, strong) UIButton *serverActionButton;
@property (nonatomic, strong) UIButton *btnLaunch;
@property (nonatomic, assign) BOOL runtimeReady;
@property (nonatomic, strong) UIButton *donateButton;
@property (nonatomic, strong) UILabel *subtitleLabel;
@property (nonatomic, strong) UIView *newsCard;
@property (nonatomic, strong) UIScrollView *newsScroll;
@property (nonatomic, strong) UIStackView *newsPages;
@property (nonatomic, strong) UIPageControl *newsDots;
@property (nonatomic, strong) SKNewsArtView *newsArt;
@property (nonatomic, strong) CADisplayLink *newsTurn;  // moves the strip at the wave's pace
@property (nonatomic, assign) CFTimeInterval newsTurnBegan;
@property (nonatomic, assign) CGFloat newsTurnFrom;
@property (nonatomic, assign) CGFloat newsLaidOutWidth;
@property (nonatomic, copy) NSArray<SKNewsItem *> *newsItems;
@property (nonatomic, assign) NSUInteger newsIndex;
@property (nonatomic, strong) NSTimer *newsTimer;
@property (nonatomic, strong) NSMutableSet<NSString *> *newsImageRequests;
@property (nonatomic, assign) BOOL newsImagesPurged;
@property (nonatomic, strong) UIColor *newsChipColor;
@property (nonatomic, strong) UIView *splash;
@property (nonatomic, strong) SKBrandLogoView *titleLogo;
@property (nonatomic, copy) NSArray<UIView *> *splashTargets;
@property (nonatomic, copy) NSArray<NSArray *> *splashOriginals;
@property (nonatomic, assign) BOOL splashReady, splashRevealed, splashStarted, splashMinDone;
@property (nonatomic, assign) NSInteger servicePlayers;
@property (nonatomic, assign) NSInteger liveSteamPlayers;
@property (nonatomic, assign) NSInteger previewSteamPlayers;
@property (nonatomic, strong) UILabel *titleLabel, *lowPowerNote, *eventMusicLabel;
@property (nonatomic, strong) UISlider *eventMusicSlider;
@property (nonatomic, copy) NSString *updateURL;
@property (nonatomic, strong) UIButton *updateButton;
@property (nonatomic, strong) UIButton *checkUpdatesButton;
@property (nonatomic, assign) BOOL checkingForUpdates;
@property (nonatomic, strong) UILabel *setupStatus;
@property (nonatomic, strong) UIActivityIndicatorView *spinner;

@property (nonatomic, strong) UIButton *jitStatusButton;
@property (nonatomic, strong) NSTimer *jitStatusTimer;

@property (nonatomic, strong) UIView *dimmingView;
@property (nonatomic, assign) BOOL modSyncRunning;
@property (nonatomic, copy) NSString *modSyncFailedKey;
@property (nonatomic, strong) UIView *sidebarView;
@property (nonatomic, strong) NSLayoutConstraint *sidebarOpenConstraint;
@property (nonatomic, strong) NSLayoutConstraint *sidebarClosedConstraint;
@property (nonatomic, strong) NSLayoutConstraint *sidebarWidthConstraint;
@property (nonatomic, strong) NSLayoutConstraint *sidebarContentEndConstraint;
@property (nonatomic, strong) UIButton *btnLogout;
@property (nonatomic, strong) UIView *logoutDivider;
@property (nonatomic, strong) UISwitch *eventEffectsSwitch;
@property (nonatomic, strong) UISwitch *hapticsSwitch;
@property (nonatomic, strong) UIView *serverSelectorBox;
@property (nonatomic, strong) UISwitch *crashReportSwitch;
@property (nonatomic, strong) UIButton *ramMinusButton;
@property (nonatomic, strong) UIButton *ramPlusButton;
@property (nonatomic, strong) UILabel *ramValueLabel;
@property (nonatomic, strong) UILabel *ramFreeLabel;
@property (nonatomic, assign) BOOL sidebarOpen;
/// The centre column's constraints for a portrait and a landscape screen; one set is active at a time.
@property (nonatomic, copy) NSArray<NSLayoutConstraint *> *portraitConstraints;
@property (nonatomic, copy) NSArray<NSLayoutConstraint *> *landscapeConstraints;
@property (nonatomic, assign) BOOL landscapeLayoutActive;
@end

/// Between the logo and the title.
static const CGFloat kTitleGap = 10;

@implementation LauncherViewController

- (void)viewDidLoad {
    [super viewDidLoad];
    SKInstallGround(self.view);

    UIColor *themeColor = [UIColor colorWithRed:171.0 / 255.0
                                          green:74.0 / 255.0
                                           blue:129.0 / 255.0
                                          alpha:1.0];  // #ab4a81

    UIButton *btnOptions = [UIButton buttonWithType:UIButtonTypeSystem];
    [btnOptions setImage:[UIImage systemImageNamed:@"gearshape"] forState:UIControlStateNormal];
    btnOptions.tintColor = UIColor.whiteColor;
    btnOptions.translatesAutoresizingMaskIntoConstraints = NO;
    [btnOptions addTarget:self action:@selector(toggleSidebar) forControlEvents:UIControlEventTouchUpInside];
    [self.view addSubview:btnOptions];

    // Credit, top-leading and level with the gear. Only the two names are links (a text view hands their taps to the
    // delegate); the heart is brand colour.
    NSString *creditText = @"Built with \u2665\uFE0E by SirDank\nGot a PC? Try SKradle!";
    NSMutableAttributedString *credit = [[NSMutableAttributedString alloc]
        initWithString:creditText
            attributes:@{
                NSFontAttributeName: [UIFont systemFontOfSize:12],
                NSForegroundColorAttributeName: [UIColor colorWithWhite:0.5 alpha:1.0],
            }];
    NSRange heart = [creditText rangeOfString:@"\u2665\uFE0E"];
    if (heart.location != NSNotFound) [credit addAttribute:NSForegroundColorAttributeName value:themeColor range:heart];
    NSRange nameRange = [creditText rangeOfString:@"SirDank"];
    if (nameRange.location != NSNotFound) {
        [credit addAttribute:NSLinkAttributeName value:@"https://dankware.alwaysdata.net/" range:nameRange];
    }
    NSRange radleRange = [creditText rangeOfString:@"SKradle"];
    if (radleRange.location != NSNotFound) {
        [credit addAttribute:NSLinkAttributeName value:@"https://skonstruct.github.io/skradle/" range:radleRange];
    }
    self.creditView = [[UITextView alloc] init];
    self.creditView.attributedText = credit;
    self.creditView.backgroundColor = UIColor.clearColor;
    self.creditView.editable = NO;
    self.creditView.scrollEnabled = NO;
    self.creditView.textContainerInset = UIEdgeInsetsMake(10, 0, 10, 0);
    self.creditView.textContainer.lineFragmentPadding = 0;
    self.creditView.linkTextAttributes = @{
        NSForegroundColorAttributeName: [UIColor colorWithRed:0xE0 / 255.0 green:0x8B / 255.0 blue:0xBB / 255.0 alpha:1],  // pinkText
        NSUnderlineStyleAttributeName: @(NSUnderlineStyleSingle),
    };
    self.creditView.delegate = self;
    self.creditView.translatesAutoresizingMaskIntoConstraints = NO;
    [self.view addSubview:self.creditView];

    UIButton *btnDonate = [UIButton buttonWithType:UIButtonTypeCustom];
    [btnDonate setImage:[[UIImage imageNamed:@"BuyMeACoffee"] imageWithRenderingMode:UIImageRenderingModeAlwaysTemplate]
               forState:UIControlStateNormal];
    btnDonate.tintColor = UIColor.blackColor;
    btnDonate.backgroundColor = [UIColor colorWithRed:1.0 green:221.0 / 255.0 blue:0 alpha:1.0];  // #FFDD00
    btnDonate.layer.cornerRadius = 22;
    btnDonate.imageEdgeInsets = UIEdgeInsetsMake(10, 10, 10, 10);
    btnDonate.imageView.contentMode = UIViewContentModeScaleAspectFit;
    btnDonate.accessibilityLabel = NSLocalizedString(@"Support SKapsule on Buy Me a Coffee", nil);
    btnDonate.translatesAutoresizingMaskIntoConstraints = NO;
    [btnDonate addTarget:self action:@selector(onDonate) forControlEvents:UIControlEventTouchUpInside];
    self.donateButton = btnDonate;
    [self.view addSubview:btnDonate];

    UILabel *titleLabel = [[UILabel alloc] init];
    self.titleLabel = titleLabel;
    titleLabel.textColor = UIColor.whiteColor;
    titleLabel.font = SKTitleFont(25);
    titleLabel.textAlignment = NSTextAlignmentCenter;
    titleLabel.translatesAutoresizingMaskIntoConstraints = NO;
    titleLabel.adjustsFontSizeToFitWidth = YES;
    titleLabel.minimumScaleFactor = 0.7;
    [self.view addSubview:titleLabel];

    self.titleLogo = [[SKBrandLogoView alloc] init];
    self.titleLogo.translatesAutoresizingMaskIntoConstraints = NO;
    [self.view addSubview:self.titleLogo];
    // Left and right, never mirrored: the title comes out from behind the logo, left to right.
    UILayoutGuide *titleGroup = [[UILayoutGuide alloc] init];
    [self.view addLayoutGuide:titleGroup];
    [NSLayoutConstraint activateConstraints:@[
        [self.titleLogo.heightAnchor constraintEqualToConstant:34],
        [self.titleLogo.widthAnchor constraintEqualToAnchor:self.titleLogo.heightAnchor multiplier:SKBrandLogoBox.width / SKBrandLogoBox.height],
        [self.titleLogo.centerYAnchor constraintEqualToAnchor:titleLabel.centerYAnchor],
        [titleLabel.leftAnchor constraintEqualToAnchor:self.titleLogo.rightAnchor constant:kTitleGap],
        [titleGroup.leftAnchor constraintEqualToAnchor:self.titleLogo.leftAnchor],
        [titleGroup.rightAnchor constraintEqualToAnchor:titleLabel.rightAnchor],
    ]];

    NSString *verStr = @CONFIG_VERSION;
    titleLabel.text = [NSString stringWithFormat:@"SKapsule-iOS v%@", verStr];

    self.subtitleLabel = [[UILabel alloc] init];
    self.subtitleLabel.text = NSLocalizedString(@"Spiral Knights for iOS", nil);
    self.subtitleLabel.textColor = [UIColor colorWithWhite:0.6 alpha:1.0];
    self.subtitleLabel.font = [UIFont systemFontOfSize:14];
    self.subtitleLabel.textAlignment = NSTextAlignmentCenter;
    self.subtitleLabel.translatesAutoresizingMaskIntoConstraints = NO;
    [self.view addSubview:self.subtitleLabel];

    // Its own control: the subtitle is rewritten by the player count and has its own tap.
    self.updateButton = [UIButton buttonWithType:UIButtonTypeSystem];
    [self.updateButton setTitleColor:[UIColor colorWithRed:0.95 green:0.75 blue:0.23 alpha:1.0]
                            forState:UIControlStateNormal];
    self.updateButton.titleLabel.font = [UIFont systemFontOfSize:14 weight:UIFontWeightSemibold];
    self.updateButton.hidden = YES;
    self.updateButton.translatesAutoresizingMaskIntoConstraints = NO;
    [self.updateButton addTarget:self action:@selector(onUpdateTapped) forControlEvents:UIControlEventTouchUpInside];
    [self.view addSubview:self.updateButton];

    self.modeSegmentedControl = [[UISegmentedControl alloc] initWithItems:@[NSLocalizedString(@"Web", nil), @"Steam"]];
    self.modeSegmentedControl.selectedSegmentIndex = 0;
    self.modeSegmentedControl.translatesAutoresizingMaskIntoConstraints = NO;

    self.modeSegmentedControl.selectedSegmentTintColor = themeColor;

    [self.modeSegmentedControl setTitleTextAttributes:@{
        NSForegroundColorAttributeName: [UIColor colorWithWhite:0.6 alpha:1.0],
        NSFontAttributeName: [UIFont systemFontOfSize:13 weight:UIFontWeightRegular]
    }
                                             forState:UIControlStateNormal];
    [self.modeSegmentedControl setTitleTextAttributes:@{
        NSForegroundColorAttributeName: UIColor.whiteColor,
        NSFontAttributeName: [UIFont systemFontOfSize:15 weight:UIFontWeightBold]
    }
                                             forState:UIControlStateSelected];

    [self.modeSegmentedControl addTarget:self
                                  action:@selector(onSegmentChanged:)
                        forControlEvents:UIControlEventValueChanged];
    // Server picker above the Web/Steam switch; the switch is Official's only, so showSelectedServer
    // hides it for a private server and the stack closes the gap.
    self.serverSelectorBox = [self makeServerSelector];
    self.serverStack =
        [[UIStackView alloc] initWithArrangedSubviews:@[self.serverSelectorBox, self.modeSegmentedControl]];
    self.serverStack.axis = UILayoutConstraintAxisVertical;
    self.serverStack.alignment = UIStackViewAlignmentCenter;
    self.serverStack.spacing = 12;
    self.serverStack.translatesAutoresizingMaskIntoConstraints = NO;
    [self.view addSubview:self.serverStack];

    NSString *savedMode = [[NSUserDefaults standardUserDefaults] stringForKey:@"login_mode"] ?: @"Web";
    if ([savedMode isEqualToString:@"Steam"]) {
        self.modeSegmentedControl.selectedSegmentIndex = 1;
    } else {
        self.modeSegmentedControl.selectedSegmentIndex = 0;
    }


    self.btnLaunch = [UIButton buttonWithType:UIButtonTypeCustom];
    [self.btnLaunch setTitle:NSLocalizedString(@" Launch", nil) forState:UIControlStateNormal];
    self.btnLaunch.titleLabel.font = [UIFont boldSystemFontOfSize:18];
    [self.btnLaunch setTitleColor:UIColor.whiteColor forState:UIControlStateNormal];
    self.btnLaunch.backgroundColor = themeColor;
    self.btnLaunch.layer.cornerRadius = 26;
    self.btnLaunch.clipsToBounds = YES;
    self.btnLaunch.translatesAutoresizingMaskIntoConstraints = NO;
    [self.btnLaunch addTarget:self action:@selector(onLaunchPressed) forControlEvents:UIControlEventTouchUpInside];

    [self.btnLaunch setImage:[UIImage systemImageNamed:@"play.fill"] forState:UIControlStateNormal];
    self.btnLaunch.tintColor = UIColor.whiteColor;
    [self.view addSubview:self.btnLaunch];

    self.jitStatusButton = [UIButton buttonWithType:UIButtonTypeSystem];
    self.jitStatusButton.titleLabel.font = [UIFont systemFontOfSize:13 weight:UIFontWeightSemibold];
    self.jitStatusButton.titleLabel.lineBreakMode = NSLineBreakByClipping;
    self.jitStatusButton.layer.cornerRadius = 16;
    self.jitStatusButton.layer.borderWidth = 1;
    self.jitStatusButton.clipsToBounds = YES;
    self.jitStatusButton.translatesAutoresizingMaskIntoConstraints = NO;
    // Icon-title gap via contentEdgeInsets, cancelled in the title/image insets so the intrinsic width stays right (a
    // bare titleEdgeInsets shifts the label without widening the button, clipping it).
    const CGFloat spacing = 6;
    self.jitStatusButton.contentEdgeInsets = UIEdgeInsetsMake(8, 16 + spacing / 2, 8, 16 + spacing / 2);
    self.jitStatusButton.imageEdgeInsets = UIEdgeInsetsMake(0, -spacing / 2, 0, spacing / 2);
    self.jitStatusButton.titleEdgeInsets = UIEdgeInsetsMake(0, spacing / 2, 0, -spacing / 2);
    [self.jitStatusButton setContentCompressionResistancePriority:UILayoutPriorityRequired
                                                          forAxis:UILayoutConstraintAxisHorizontal];
    [self.jitStatusButton addTarget:self
                             action:@selector(onEnableJITPressed)
                   forControlEvents:UIControlEventTouchUpInside];
    [self.view addSubview:self.jitStatusButton];

    self.setupStatus = [[UILabel alloc] init];
    self.setupStatus.textColor = [UIColor colorWithWhite:0.7 alpha:1.0];
    self.setupStatus.font = [UIFont systemFontOfSize:13];
    self.setupStatus.textAlignment = NSTextAlignmentCenter;
    self.setupStatus.numberOfLines = 0;
    self.setupStatus.translatesAutoresizingMaskIntoConstraints = NO;
    [self.view addSubview:self.setupStatus];

    self.spinner = [[UIActivityIndicatorView alloc] initWithActivityIndicatorStyle:UIActivityIndicatorViewStyleMedium];
    self.spinner.activityIndicatorViewStyle = UIActivityIndicatorViewStyleMedium;
    self.spinner.color = UIColor.whiteColor;
    self.spinner.translatesAutoresizingMaskIntoConstraints = NO;
    [self.view addSubview:self.spinner];

    // News card: hidden until an announcement arrives.
    self.newsCard = [[UIView alloc] init];
    self.newsCard.backgroundColor = [UIColor colorWithWhite:1.0 alpha:0.08];
    self.newsCard.layer.cornerRadius = 12;
    self.newsCard.layer.borderWidth = 1;
    self.newsCard.layer.borderColor = [themeColor colorWithAlphaComponent:0.35].CGColor;
    self.newsCard.clipsToBounds = YES;
    self.newsCard.hidden = YES;
    self.newsCard.translatesAutoresizingMaskIntoConstraints = NO;
    [self.newsCard addGestureRecognizer:[[UITapGestureRecognizer alloc] initWithTarget:self
                                                                                action:@selector(onNewsTapped)]];
    [self.view addSubview:self.newsCard];

    self.newsArt = [[SKNewsArtView alloc] init];
    self.newsArt.translatesAutoresizingMaskIntoConstraints = NO;
    [self.newsCard addSubview:self.newsArt];

    self.newsScroll = [[UIScrollView alloc] init];
    self.newsScroll.pagingEnabled = YES;
    self.newsScroll.showsHorizontalScrollIndicator = NO;
    self.newsScroll.delegate = self;
    self.newsScroll.translatesAutoresizingMaskIntoConstraints = NO;
    [self.newsCard addSubview:self.newsScroll];

    self.newsPages = [[UIStackView alloc] init];
    self.newsPages.axis = UILayoutConstraintAxisHorizontal;
    // Offsets count from the left in every language.
    self.newsPages.semanticContentAttribute = UISemanticContentAttributeForceLeftToRight;
    self.newsPages.translatesAutoresizingMaskIntoConstraints = NO;
    [self.newsScroll addSubview:self.newsPages];
    self.newsArt.strip = self.newsPages;

    self.newsChipColor = themeColor;

    self.newsDots = [[UIPageControl alloc] init];
    self.newsDots.userInteractionEnabled = NO;
    self.newsDots.semanticContentAttribute = UISemanticContentAttributeForceLeftToRight;
    self.newsDots.hidden = YES;
    self.newsDots.pageIndicatorTintColor = [UIColor colorWithWhite:1.0 alpha:0.35];
    self.newsDots.currentPageIndicatorTintColor = UIColor.whiteColor;
    self.newsDots.translatesAutoresizingMaskIntoConstraints = NO;
    [self.newsCard addSubview:self.newsDots];

    self.dimmingView = [[UIView alloc] init];
    self.dimmingView.backgroundColor = [UIColor colorWithWhite:0.0 alpha:0.4];
    self.dimmingView.alpha = 0;
    self.dimmingView.translatesAutoresizingMaskIntoConstraints = NO;
    self.dimmingView.userInteractionEnabled = NO;
    [self.view addSubview:self.dimmingView];

    UITapGestureRecognizer *tapDismiss = [[UITapGestureRecognizer alloc] initWithTarget:self
                                                                                 action:@selector(toggleSidebar)];
    [self.dimmingView addGestureRecognizer:tapDismiss];

    self.sidebarView = [[UIView alloc] init];
    self.sidebarView.backgroundColor = [UIColor colorWithRed:38.0 / 255.0 green:38.0 / 255.0 blue:38.0 / 255.0 alpha:1.0];  // brand surface #262626
    self.sidebarView.translatesAutoresizingMaskIntoConstraints = NO;
    [self.view addSubview:self.sidebarView];

    UIScrollView *scrollView = [[UIScrollView alloc] init];
    scrollView.translatesAutoresizingMaskIntoConstraints = NO;
    // Runs to the screen's bottom edge: no safe-area inset or padding under the last row.
    scrollView.contentInsetAdjustmentBehavior = UIScrollViewContentInsetAdjustmentNever;
    [self.sidebarView addSubview:scrollView];

    UIStackView *stackView = [[UIStackView alloc] init];
    stackView.axis = UILayoutConstraintAxisVertical;
    stackView.spacing = 4;
    stackView.alignment = UIStackViewAlignmentFill;
    stackView.distribution = UIStackViewDistributionFill;
    stackView.translatesAutoresizingMaskIntoConstraints = NO;
    [scrollView addSubview:stackView];

    UILabel *settingsTitle = [[UILabel alloc] init];
    settingsTitle.text = NSLocalizedString(@"Settings", nil);
    settingsTitle.textColor = UIColor.whiteColor;
    settingsTitle.font = SKTitleFont(17);
    [stackView addArrangedSubview:settingsTitle];

    UIView *titleSpacer = [[UIView alloc] initWithFrame:CGRectMake(0, 0, 0, 16)];
    [stackView addArrangedSubview:titleSpacer];

    UIButton *btnShare = [self createSidebarButtonWithTitle:NSLocalizedString(@"Share Logs", nil)
                                                   iconName:@"square.and.arrow.up"
                                                     action:@selector(onShareLogs)];

    UIButton *btnMods = [self createSidebarButtonWithTitle:NSLocalizedString(@"Mods", nil)
                                                  iconName:@"puzzlepiece.extension"
                                                    action:@selector(onMods)];

    UIButton *btnSilverweave = [self createSidebarButtonWithTitle:NSLocalizedString(@"Silverweave", nil)
                                                         iconName:@"hammer"
                                                           action:@selector(onSilverweave)];

    // No Apply button: the mods are applied by themselves when the folder changes (syncModsIfNeeded).
    UIButton *btnResetGame = [self createSidebarButtonWithTitle:NSLocalizedString(@"Reset Game Files", nil)
                                                       iconName:@"trash"
                                                         action:@selector(onResetGameFiles)];

    UIButton *btnOpenFolder = [self createSidebarButtonWithTitle:NSLocalizedString(@"Open Folder", nil)
                                                        iconName:@"folder"
                                                          action:@selector(onOpenFolder)];

    UIButton *btnEditControls = [self createSidebarButtonWithTitle:NSLocalizedString(@"Edit Controls", nil)
                                                          iconName:@"gamecontroller"
                                                            action:@selector(onEditControls)];

    UIButton *btnGraphicsSettings = [self createSidebarButtonWithTitle:NSLocalizedString(@"Graphics Settings", nil)
                                                              iconName:@"slider.horizontal.3"
                                                                action:@selector(onGraphicsSettings)];

    UIButton *btnWebsites = [self createSidebarButtonWithTitle:NSLocalizedString(@"Web Tools", nil)
                                                      iconName:@"globe"
                                                        action:@selector(onWebsites)];

    UIButton *btnJITSetup = [self createSidebarButtonWithTitle:NSLocalizedString(@"JIT Setup", nil)
                                                      iconName:@"bolt.badge.automatic"
                                                        action:@selector(onJITSetup:)];

    UIButton *btnCheckUpdates = [self createSidebarButtonWithTitle:NSLocalizedString(@"Check for Updates", nil)
                                                          iconName:@"arrow.triangle.2.circlepath"
                                                            action:@selector(onCheckForUpdates)];
    self.checkUpdatesButton = btnCheckUpdates;

    UIButton *btnGitHub = [self createSidebarButtonWithTitle:@"GitHub"
                                                    iconName:@"asset:GitHubMark"
                                                      action:@selector(onGitHub)];

    UIButton *btnDiscord = [self createSidebarButtonWithTitle:@"Discord"
                                                     iconName:@"asset:DiscordMark"
                                                       action:@selector(onDiscord)];

    // Sections: the game, its files and logs, the app, the links; each ends in a thin line.
    [stackView addArrangedSubview:btnMods];
    [stackView addArrangedSubview:btnSilverweave];
    [stackView addArrangedSubview:btnEditControls];
    [stackView addArrangedSubview:btnGraphicsSettings];
    [stackView addArrangedSubview:btnWebsites];
    [stackView addArrangedSubview:[self sidebarDivider]];
    [stackView addArrangedSubview:btnOpenFolder];
    [stackView addArrangedSubview:btnResetGame];
    [stackView addArrangedSubview:btnShare];
    [stackView addArrangedSubview:[self sidebarDivider]];
    [stackView addArrangedSubview:btnJITSetup];
    [stackView addArrangedSubview:btnCheckUpdates];
    [stackView addArrangedSubview:[self sidebarDivider]];
    [stackView addArrangedSubview:btnGitHub];
    [stackView addArrangedSubview:btnDiscord];

    self.logoutDivider = [[UIView alloc] init];
    self.logoutDivider.backgroundColor = [UIColor colorWithWhite:0.2 alpha:1.0];
    [self.logoutDivider.heightAnchor constraintEqualToConstant:1].active = YES;
    [stackView addArrangedSubview:self.logoutDivider];

    self.btnLogout = [UIButton buttonWithType:UIButtonTypeSystem];
    [self.btnLogout setTitle:NSLocalizedString(@"  Logout", nil) forState:UIControlStateNormal];
    [self.btnLogout setTitleColor:[UIColor colorWithRed:1.0 green:0.3 blue:0.3 alpha:1.0]
                         forState:UIControlStateNormal];
    self.btnLogout.contentHorizontalAlignment = UIControlContentHorizontalAlignmentLeft;
    self.btnLogout.titleLabel.font = [UIFont systemFontOfSize:16];
    self.btnLogout.contentEdgeInsets = UIEdgeInsetsMake(12, 8, 12, 8);
    [self.btnLogout addTarget:self action:@selector(onLogout) forControlEvents:UIControlEventTouchUpInside];
    [self.btnLogout setImage:[UIImage systemImageNamed:@"rectangle.portrait.and.arrow.right"]
                    forState:UIControlStateNormal];
    self.btnLogout.tintColor = [UIColor colorWithRed:1.0 green:0.3 blue:0.3 alpha:1.0];
    self.btnLogout.imageEdgeInsets = UIEdgeInsetsMake(0, 0, 0, 8);
    self.btnLogout.titleEdgeInsets = UIEdgeInsetsMake(0, 8, 0, 0);
    [stackView addArrangedSubview:self.btnLogout];

    UIView *generalDivider = [[UIView alloc] init];
    generalDivider.backgroundColor = [UIColor colorWithWhite:0.2 alpha:1.0];
    [generalDivider.heightAnchor constraintEqualToConstant:1].active = YES;
    [stackView addArrangedSubview:generalDivider];

    UIView *ramRow = [[UIView alloc] init];
    ramRow.translatesAutoresizingMaskIntoConstraints = NO;

    UILabel *ramLabel = [[UILabel alloc] init];
    ramLabel.text = NSLocalizedString(@"Max RAM", nil);
    ramLabel.textColor = UIColor.whiteColor;
    ramLabel.font = [UIFont systemFontOfSize:14];
    ramLabel.translatesAutoresizingMaskIntoConstraints = NO;
    [ramRow addSubview:ramLabel];

    self.ramMinusButton = [self ramStepperWithTitle:@"\u2212" action:@selector(onRamDecrease)];
    self.ramPlusButton = [self ramStepperWithTitle:@"+" action:@selector(onRamIncrease)];

    self.ramValueLabel = [[UILabel alloc] init];
    self.ramValueLabel.textColor = UIColor.whiteColor;
    self.ramValueLabel.font = [UIFont systemFontOfSize:14];
    self.ramValueLabel.textAlignment = NSTextAlignmentCenter;
    self.ramValueLabel.translatesAutoresizingMaskIntoConstraints = NO;

    UIStackView *ramStepper =
        [[UIStackView alloc] initWithArrangedSubviews:@[self.ramMinusButton, self.ramValueLabel, self.ramPlusButton]];
    ramStepper.axis = UILayoutConstraintAxisHorizontal;
    ramStepper.spacing = 2;
    ramStepper.alignment = UIStackViewAlignmentCenter;
    // One rounded container reads better than three bordered pieces, and the buttons lose their own borders.
    ramStepper.layoutMargins = UIEdgeInsetsMake(2, 2, 2, 2);
    ramStepper.layoutMarginsRelativeArrangement = YES;
    ramStepper.backgroundColor = [UIColor colorWithWhite:1.0 alpha:0.08];
    ramStepper.layer.cornerRadius = 8;
    ramStepper.layer.borderWidth = 1;
    ramStepper.layer.borderColor = [UIColor colorWithWhite:1.0 alpha:0.18].CGColor;
    ramStepper.translatesAutoresizingMaskIntoConstraints = NO;
    [ramRow addSubview:ramStepper];
    [stackView addArrangedSubview:ramRow];

    self.ramFreeLabel = [[UILabel alloc] init];
    self.ramFreeLabel.textColor = [UIColor colorWithWhite:0.67 alpha:1.0];
    self.ramFreeLabel.font = [UIFont systemFontOfSize:12];
    self.ramFreeLabel.textAlignment = NSTextAlignmentCenter;
    self.ramFreeLabel.translatesAutoresizingMaskIntoConstraints = NO;
    [stackView addArrangedSubview:self.ramFreeLabel];
    [self refreshRamLabels];

    self.lowPowerNote = [[UILabel alloc] init];
    self.lowPowerNote.text = NSLocalizedString(@"Shader effects, event effects and haptics are off while Low Power Mode is on", nil);
    self.lowPowerNote.textColor = [UIColor colorWithWhite:0.67 alpha:1.0];
    self.lowPowerNote.font = [UIFont systemFontOfSize:12];
    self.lowPowerNote.numberOfLines = 0;
    UIStackView *noteRow = [[UIStackView alloc] initWithArrangedSubviews:@[ self.lowPowerNote ]];
    noteRow.layoutMarginsRelativeArrangement = YES;
    noteRow.directionalLayoutMargins = NSDirectionalEdgeInsetsMake(8, 8, 0, 8);
    [stackView addArrangedSubview:noteRow];

    self.eventEffectsSwitch = [[UISwitch alloc] init];
    [self.eventEffectsSwitch addTarget:self
                                action:@selector(onEventEffectsChanged:)
                      forControlEvents:UIControlEventValueChanged];
    [stackView addArrangedSubview:[self sidebarSwitchRowWithTitle:NSLocalizedString(@"Event effects", nil)
                                                       switchView:self.eventEffectsSwitch
                                                        tintColor:themeColor]];

    self.eventMusicLabel = [[UILabel alloc] init];
    self.eventMusicLabel.textColor = UIColor.whiteColor;
    self.eventMusicLabel.font = [UIFont systemFontOfSize:14];
    self.eventMusicSlider = [[UISlider alloc] init];
    self.eventMusicSlider.maximumValue = 100;
    self.eventMusicSlider.minimumTrackTintColor = themeColor;
    self.eventMusicSlider.accessibilityLabel = NSLocalizedString(@"Event music", nil);
    [self.eventMusicSlider addTarget:self
                              action:@selector(onEventMusicChanged:)
                    forControlEvents:UIControlEventValueChanged];
    UIStackView *music = [[UIStackView alloc]
        initWithArrangedSubviews:@[ self.eventMusicLabel, self.eventMusicSlider ]];
    music.axis = UILayoutConstraintAxisVertical;
    music.spacing = 4;
    music.layoutMarginsRelativeArrangement = YES;
    music.directionalLayoutMargins = NSDirectionalEdgeInsetsMake(0, 8, 8, 8);
    [stackView addArrangedSubview:music];

    self.hapticsSwitch = [[UISwitch alloc] init];
    [self.hapticsSwitch addTarget:self
                           action:@selector(onHapticsChanged:)
                 forControlEvents:UIControlEventValueChanged];
    [stackView addArrangedSubview:[self sidebarSwitchRowWithTitle:NSLocalizedString(@"Global haptic feedback", nil)
                                                       switchView:self.hapticsSwitch
                                                        tintColor:themeColor]];

    [self refreshGraphicsSettings];

    UIView *crashRow = [[UIView alloc] init];
    crashRow.translatesAutoresizingMaskIntoConstraints = NO;

    UILabel *crashLabel = [[UILabel alloc] init];
    crashLabel.text = NSLocalizedString(@"Send crash reports", nil);
    crashLabel.textColor = UIColor.whiteColor;
    crashLabel.font = [UIFont systemFontOfSize:14];
    crashLabel.translatesAutoresizingMaskIntoConstraints = NO;
    [crashRow addSubview:crashLabel];

    self.crashReportSwitch = [[UISwitch alloc] init];
    self.crashReportSwitch.onTintColor = themeColor;
    self.crashReportSwitch.translatesAutoresizingMaskIntoConstraints = NO;
    // Defaults to on, so an absent key must read as YES rather than boolForKey's NO.
    id crashPref = [NSUserDefaults.standardUserDefaults objectForKey:SKReportingEnabledKey];
    self.crashReportSwitch.on = crashPref == nil ? YES : [crashPref boolValue];
    [self.crashReportSwitch addTarget:self
                               action:@selector(onCrashReportingChanged:)
                     forControlEvents:UIControlEventValueChanged];
    [crashRow addSubview:self.crashReportSwitch];
    [stackView addArrangedSubview:crashRow];


    self.sidebarOpenConstraint = [self.sidebarView.trailingAnchor constraintEqualToAnchor:self.view.trailingAnchor];
    self.sidebarClosedConstraint = [self.sidebarView.leadingAnchor constraintEqualToAnchor:self.view.trailingAnchor];
    self.sidebarWidthConstraint = [self.sidebarView.widthAnchor constraintEqualToConstant:kSidebarWidth];
    self.sidebarWidthConstraint.priority = UILayoutPriorityDefaultHigh;
    self.sidebarContentEndConstraint = [scrollView.trailingAnchor constraintEqualToAnchor:self.sidebarView.trailingAnchor
                                                                                 constant:-16];

    [NSLayoutConstraint activateConstraints:@[
        [btnOptions.topAnchor constraintEqualToAnchor:self.view.safeAreaLayoutGuide.topAnchor constant:16],
        [btnOptions.trailingAnchor constraintEqualToAnchor:self.view.safeAreaLayoutGuide.trailingAnchor constant:-16],
        [btnOptions.widthAnchor constraintEqualToConstant:44], [btnOptions.heightAnchor constraintEqualToConstant:44],
        [self.creditView.leadingAnchor constraintEqualToAnchor:self.view.safeAreaLayoutGuide.leadingAnchor constant:20],
        [self.creditView.centerYAnchor constraintEqualToAnchor:btnOptions.centerYAnchor],
        [self.creditView.widthAnchor constraintLessThanOrEqualToConstant:220],
        [btnDonate.centerYAnchor constraintEqualToAnchor:btnOptions.centerYAnchor],
        [btnDonate.trailingAnchor constraintEqualToAnchor:btnOptions.leadingAnchor constant:-12],
        [btnDonate.widthAnchor constraintEqualToConstant:44], [btnDonate.heightAnchor constraintEqualToConstant:44],

        // Title, picker, Launch, status and news card come from portraitConstraints / landscapeConstraints, swapped on
        // rotation.
        [self.modeSegmentedControl.widthAnchor constraintEqualToConstant:240],
        [self.modeSegmentedControl.heightAnchor constraintEqualToConstant:48],
        [self.btnLaunch.widthAnchor constraintEqualToConstant:240],
        [self.btnLaunch.heightAnchor constraintEqualToConstant:52],
        [self.updateButton.heightAnchor constraintEqualToConstant:26],
        [self.newsCard.heightAnchor constraintEqualToConstant:200],

        [self.newsArt.topAnchor constraintEqualToAnchor:self.newsCard.topAnchor],
        [self.newsArt.bottomAnchor constraintEqualToAnchor:self.newsCard.bottomAnchor],
        [self.newsArt.leadingAnchor constraintEqualToAnchor:self.newsCard.leadingAnchor],
        [self.newsArt.trailingAnchor constraintEqualToAnchor:self.newsCard.trailingAnchor],
        [self.newsScroll.topAnchor constraintEqualToAnchor:self.newsCard.topAnchor],
        [self.newsScroll.bottomAnchor constraintEqualToAnchor:self.newsCard.bottomAnchor],
        [self.newsScroll.leadingAnchor constraintEqualToAnchor:self.newsCard.leadingAnchor],
        [self.newsScroll.trailingAnchor constraintEqualToAnchor:self.newsCard.trailingAnchor],
        [self.newsPages.topAnchor constraintEqualToAnchor:self.newsScroll.contentLayoutGuide.topAnchor],
        [self.newsPages.bottomAnchor constraintEqualToAnchor:self.newsScroll.contentLayoutGuide.bottomAnchor],
        [self.newsPages.leadingAnchor constraintEqualToAnchor:self.newsScroll.contentLayoutGuide.leadingAnchor],
        [self.newsPages.trailingAnchor constraintEqualToAnchor:self.newsScroll.contentLayoutGuide.trailingAnchor],
        [self.newsPages.heightAnchor constraintEqualToAnchor:self.newsScroll.frameLayoutGuide.heightAnchor],
        [self.newsDots.centerXAnchor constraintEqualToAnchor:self.newsCard.centerXAnchor],
        [self.newsDots.bottomAnchor constraintEqualToAnchor:self.newsCard.bottomAnchor constant:-2],
        [self.newsDots.heightAnchor constraintEqualToConstant:20],

        [self.dimmingView.leadingAnchor constraintEqualToAnchor:self.view.leadingAnchor],
        [self.dimmingView.trailingAnchor constraintEqualToAnchor:self.view.trailingAnchor],
        [self.dimmingView.topAnchor constraintEqualToAnchor:self.view.topAnchor],
        [self.dimmingView.bottomAnchor constraintEqualToAnchor:self.view.bottomAnchor],

        self.sidebarClosedConstraint, self.sidebarWidthConstraint, self.sidebarContentEndConstraint,
        [self.sidebarView.widthAnchor constraintLessThanOrEqualToAnchor:self.view.widthAnchor multiplier:0.85],
        [self.sidebarView.topAnchor constraintEqualToAnchor:self.view.topAnchor],
        [self.sidebarView.bottomAnchor constraintEqualToAnchor:self.view.bottomAnchor],

        [scrollView.leadingAnchor constraintEqualToAnchor:self.sidebarView.leadingAnchor constant:16],
        [scrollView.topAnchor constraintEqualToAnchor:self.view.safeAreaLayoutGuide.topAnchor constant:16],
        [scrollView.bottomAnchor constraintEqualToAnchor:self.sidebarView.bottomAnchor],

        [stackView.leadingAnchor constraintEqualToAnchor:scrollView.leadingAnchor],
        [stackView.trailingAnchor constraintEqualToAnchor:scrollView.trailingAnchor],
        [stackView.topAnchor constraintEqualToAnchor:scrollView.topAnchor],
        [stackView.bottomAnchor constraintEqualToAnchor:scrollView.bottomAnchor],
        [stackView.widthAnchor constraintEqualToAnchor:scrollView.widthAnchor],


        [crashLabel.leadingAnchor constraintEqualToAnchor:crashRow.leadingAnchor constant:8],
        [crashLabel.centerYAnchor constraintEqualToAnchor:crashRow.centerYAnchor],
        [self.crashReportSwitch.leadingAnchor constraintGreaterThanOrEqualToAnchor:crashLabel.trailingAnchor
                                                                          constant:8],
        [self.crashReportSwitch.trailingAnchor constraintEqualToAnchor:crashRow.trailingAnchor constant:-8],
        [self.crashReportSwitch.centerYAnchor constraintEqualToAnchor:crashRow.centerYAnchor],
        [crashRow.heightAnchor constraintEqualToConstant:44],

        [ramLabel.leadingAnchor constraintEqualToAnchor:ramRow.leadingAnchor constant:8],
        [ramLabel.centerYAnchor constraintEqualToAnchor:ramRow.centerYAnchor],
        [ramStepper.trailingAnchor constraintEqualToAnchor:ramRow.trailingAnchor constant:-8],
        [ramStepper.centerYAnchor constraintEqualToAnchor:ramRow.centerYAnchor],
        [ramStepper.leadingAnchor constraintGreaterThanOrEqualToAnchor:ramLabel.trailingAnchor constant:8],
        [self.ramValueLabel.widthAnchor constraintEqualToConstant:62],
        [ramRow.heightAnchor constraintEqualToConstant:40]
    ]];

    // Portrait stacks everything down the middle; landscape puts title, update link and news left and server, Launch
    // and status right, to fit a short screen. viewWillLayoutSubviews swaps the active set.
    UILayoutGuide *leftColumn = [[UILayoutGuide alloc] init];
    UILayoutGuide *rightColumn = [[UILayoutGuide alloc] init];
    [self.view addLayoutGuide:leftColumn];
    [self.view addLayoutGuide:rightColumn];
    [NSLayoutConstraint activateConstraints:@[
        [leftColumn.leadingAnchor constraintEqualToAnchor:self.view.safeAreaLayoutGuide.leadingAnchor],
        [leftColumn.trailingAnchor constraintEqualToAnchor:self.view.centerXAnchor],
        [rightColumn.leadingAnchor constraintEqualToAnchor:self.view.centerXAnchor],
        [rightColumn.trailingAnchor constraintEqualToAnchor:self.view.safeAreaLayoutGuide.trailingAnchor],
    ]];

    self.portraitConstraints = @[
        [titleGroup.centerXAnchor constraintEqualToAnchor:self.view.centerXAnchor],
        [titleGroup.widthAnchor constraintLessThanOrEqualToAnchor:self.view.widthAnchor constant:-32],
        [titleLabel.bottomAnchor constraintEqualToAnchor:self.subtitleLabel.topAnchor constant:-4],
        [self.subtitleLabel.centerXAnchor constraintEqualToAnchor:self.view.centerXAnchor],
        [self.subtitleLabel.bottomAnchor constraintEqualToAnchor:self.serverStack.topAnchor constant:-30],
        [self.updateButton.centerXAnchor constraintEqualToAnchor:self.view.centerXAnchor],
        [self.updateButton.topAnchor constraintEqualToAnchor:self.subtitleLabel.bottomAnchor constant:2],

        [self.serverStack.centerXAnchor constraintEqualToAnchor:self.view.centerXAnchor],
        [self.serverStack.bottomAnchor constraintEqualToAnchor:self.btnLaunch.topAnchor constant:-20],

        [self.btnLaunch.centerXAnchor constraintEqualToAnchor:self.view.centerXAnchor],
        [self.btnLaunch.centerYAnchor constraintEqualToAnchor:self.view.centerYAnchor constant:30],

        [self.spinner.centerXAnchor constraintEqualToAnchor:self.view.centerXAnchor],
        [self.jitStatusButton.centerXAnchor constraintEqualToAnchor:self.view.centerXAnchor],
        [self.jitStatusButton.topAnchor constraintEqualToAnchor:self.btnLaunch.bottomAnchor constant:16],
        [self.spinner.topAnchor constraintEqualToAnchor:self.jitStatusButton.bottomAnchor constant:16],
        [self.setupStatus.centerXAnchor constraintEqualToAnchor:self.view.centerXAnchor],
        [self.setupStatus.topAnchor constraintEqualToAnchor:self.spinner.bottomAnchor constant:8],
        [self.setupStatus.leadingAnchor constraintEqualToAnchor:self.view.leadingAnchor constant:32],
        [self.setupStatus.trailingAnchor constraintEqualToAnchor:self.view.trailingAnchor constant:-32],

        // Pinned to the bottom; the >= keeps it off the status line on a short screen.
        [self.newsCard.leadingAnchor constraintEqualToAnchor:self.view.safeAreaLayoutGuide.leadingAnchor constant:24],
        [self.newsCard.trailingAnchor constraintEqualToAnchor:self.view.safeAreaLayoutGuide.trailingAnchor
                                                     constant:-24],
        [self.newsCard.bottomAnchor constraintEqualToAnchor:self.view.safeAreaLayoutGuide.bottomAnchor constant:-24],
        [self.newsCard.topAnchor constraintGreaterThanOrEqualToAnchor:self.setupStatus.bottomAnchor constant:16],
    ];

    // Each side is one group, centred on the screen's middle.
    UILayoutGuide *leftGroup = [[UILayoutGuide alloc] init];
    UILayoutGuide *rightGroup = [[UILayoutGuide alloc] init];
    [self.view addLayoutGuide:leftGroup];
    [self.view addLayoutGuide:rightGroup];
    self.landscapeConstraints = @[
        [leftGroup.topAnchor constraintEqualToAnchor:titleLabel.topAnchor],
        [leftGroup.bottomAnchor constraintEqualToAnchor:self.newsCard.bottomAnchor],
        [leftGroup.centerYAnchor constraintEqualToAnchor:self.view.centerYAnchor constant:24],  // a little low, level with the top-left credits
        [rightGroup.topAnchor constraintEqualToAnchor:self.serverStack.topAnchor],
        [rightGroup.bottomAnchor constraintEqualToAnchor:self.jitStatusButton.bottomAnchor],
        [rightGroup.centerYAnchor constraintEqualToAnchor:self.view.centerYAnchor],
        [titleGroup.centerXAnchor constraintEqualToAnchor:leftColumn.centerXAnchor],
        [titleGroup.widthAnchor constraintLessThanOrEqualToAnchor:leftColumn.widthAnchor constant:-32],
        [titleLabel.bottomAnchor constraintEqualToAnchor:self.subtitleLabel.topAnchor constant:-4],
        [self.subtitleLabel.centerXAnchor constraintEqualToAnchor:leftColumn.centerXAnchor],
        [self.updateButton.centerXAnchor constraintEqualToAnchor:leftColumn.centerXAnchor],
        [self.updateButton.topAnchor constraintEqualToAnchor:self.subtitleLabel.bottomAnchor constant:2],
        [self.newsCard.leadingAnchor constraintEqualToAnchor:leftColumn.leadingAnchor constant:24],
        [self.newsCard.trailingAnchor constraintEqualToAnchor:leftColumn.trailingAnchor constant:-16],
        [self.newsCard.topAnchor constraintEqualToAnchor:self.updateButton.bottomAnchor constant:12],

        [self.serverStack.centerXAnchor constraintEqualToAnchor:rightColumn.centerXAnchor],
        [self.serverStack.bottomAnchor constraintEqualToAnchor:self.btnLaunch.topAnchor constant:-16],
        [self.btnLaunch.centerXAnchor constraintEqualToAnchor:rightColumn.centerXAnchor],
        [self.jitStatusButton.centerXAnchor constraintEqualToAnchor:rightColumn.centerXAnchor],
        [self.jitStatusButton.topAnchor constraintEqualToAnchor:self.btnLaunch.bottomAnchor constant:12],
        [self.spinner.centerXAnchor constraintEqualToAnchor:rightColumn.centerXAnchor],
        [self.spinner.topAnchor constraintEqualToAnchor:self.jitStatusButton.bottomAnchor constant:10],
        [self.setupStatus.centerXAnchor constraintEqualToAnchor:rightColumn.centerXAnchor],
        [self.setupStatus.topAnchor constraintEqualToAnchor:self.spinner.bottomAnchor constant:6],
        [self.setupStatus.leadingAnchor constraintEqualToAnchor:rightColumn.leadingAnchor constant:16],
        [self.setupStatus.trailingAnchor constraintEqualToAnchor:rightColumn.trailingAnchor constant:-16],
    ];
    [NSLayoutConstraint activateConstraints:self.portraitConstraints];
    self.landscapeLayoutActive = NO;

    [self setButtonsEnabled:NO];
    [self installSplash];
    __weak typeof(self) weakHome = self;
    [NSNotificationCenter.defaultCenter addObserverForName:NSProcessInfoPowerStateDidChangeNotification
                                                    object:nil
                                                     queue:NSOperationQueue.mainQueue
                                                usingBlock:^(NSNotification *note) {
                                                  [weakHome refreshGraphicsSettings];
                                                  if (weakHome.view.window) [weakHome applyEventTheme];
                                                }];
    [NSNotificationCenter.defaultCenter addObserver:self
                                           selector:@selector(finishNewsTurn)
                                               name:UIApplicationDidEnterBackgroundNotification
                                             object:nil];
    [self fetchPlayerCount];
    [self fetchNews];
    [self checkForUpdate];
    // After init_redirectStdio rotates latestlog.txt, so the tail attached belongs to the run that crashed. The scan
    // closes the previous session as "crashed" if it finds an hs_err, so it runs before the new one opens. Off the main
    // thread (files up to half a megabyte each); both calls stay in one block to hold that order.
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_UTILITY, 0), ^{
      SKReportScanCrashArtifacts();
      SKReportSessionStart();
    });
    [NSNotificationCenter.defaultCenter addObserverForName:UIApplicationDidEnterBackgroundNotification
                                                    object:nil
                                                     queue:NSOperationQueue.mainQueue
                                                usingBlock:^(NSNotification *note) { SKReportSessionEnd(@"exited"); }];
    [NSNotificationCenter.defaultCenter addObserverForName:UIApplicationWillEnterForegroundNotification
                                                    object:nil
                                                     queue:NSOperationQueue.mainQueue
                                                usingBlock:^(NSNotification *note) {
                                                  // Else everything after the first background sits outside any session
                                                  // and later crashes are never attributed.
                                                  SKReportSessionStart();
                                                }];
    [self ensureRuntime];

    [NSNotificationCenter.defaultCenter addObserver:self
                                           selector:@selector(refreshJITStatus)
                                               name:UIApplicationDidBecomeActiveNotification
                                             object:nil];
    [NSNotificationCenter.defaultCenter addObserver:self
                                           selector:@selector(syncModsIfNeeded)
                                               name:UIApplicationDidBecomeActiveNotification
                                             object:nil];
    [self refreshJITStatus];
}

/** iOS does not re-evaluate orientations after the landscape-only game controller is dismissed: the launcher would stay
 * as the game left it. */
- (void)refreshOrientation {
    [self setNeedsUpdateOfSupportedInterfaceOrientations];
    UIWindowScene *scene = self.view.window.windowScene;
    if (scene) {
        UIWindowSceneGeometryPreferencesIOS *any = [[UIWindowSceneGeometryPreferencesIOS alloc]
            initWithInterfaceOrientations:UIInterfaceOrientationMaskAllButUpsideDown];
        [scene requestGeometryUpdateWithPreferences:any errorHandler:nil];
    }
}

// The menu slides, so it cannot be tied to the safe area itself: it grows by the end edge's inset (the camera in
// landscape) and keeps its rows clear of it.
- (void)viewSafeAreaInsetsDidChange {
    [super viewSafeAreaInsetsDidChange];
    BOOL rtl = self.view.effectiveUserInterfaceLayoutDirection == UIUserInterfaceLayoutDirectionRightToLeft;
    CGFloat end = rtl ? self.view.safeAreaInsets.left : self.view.safeAreaInsets.right;
    self.sidebarWidthConstraint.constant = kSidebarWidth + end;
    self.sidebarContentEndConstraint.constant = -(16 + end);
}

- (void)viewWillLayoutSubviews {
    [super viewWillLayoutSubviews];
    if (!self.portraitConstraints) return;
    BOOL landscape = self.view.bounds.size.width > self.view.bounds.size.height;
    if (landscape == self.landscapeLayoutActive) return;
    self.landscapeLayoutActive = landscape;
    [NSLayoutConstraint deactivateConstraints:landscape ? self.portraitConstraints : self.landscapeConstraints];
    [NSLayoutConstraint activateConstraints:landscape ? self.landscapeConstraints : self.portraitConstraints];
}

- (void)viewDidAppear:(BOOL)animated {
    [super viewDidAppear:animated];
    // Not viewDidLoad: presenting there silently drops the alert, and the one chance to explain the trap would be lost.
    [self warnIfJITTrapWentUnserviced];
    // viewDidAppear, not viewWillAppear: the window scene (which performs the rotation) is nil until the view is in a
    // window.
    [self refreshOrientation];
    [self syncModsIfNeeded];
    [self startSplash];
}

- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];
    [self refreshGraphicsSettings];
    [self applyEventTheme];
    [self showSelectedServer];
    [self updateLogoutButtonVisibility];
    [self refreshJITStatus];
    [self reloadNewsImagesIfPurged];
    [self startNewsRotation];
    [self.jitStatusTimer invalidate];
    self.jitStatusTimer = [NSTimer scheduledTimerWithTimeInterval:1.5
                                                           target:self
                                                         selector:@selector(refreshJITStatus)
                                                         userInfo:nil
                                                          repeats:YES];
}

- (void)viewDidDisappear:(BOOL)animated {
    [super viewDidDisappear:animated];
    [self finishNewsTurn];
    [self.jitStatusTimer invalidate];
    self.jitStatusTimer = nil;
    [self.newsTimer invalidate];
    self.newsTimer = nil;
}

- (void)dealloc {
    [self.jitStatusTimer invalidate];
    [self.newsTimer invalidate];
    [NSNotificationCenter.defaultCenter removeObserver:self];
}

#pragma mark - JIT status

- (void)refreshJITStatus {
    BOOL enabled = isJITEnabled(NO);
    UIColor *green = [UIColor colorWithRed:0.30 green:0.78 blue:0.42 alpha:1.0];
    UIColor *amber = [UIColor colorWithRed:0.95 green:0.62 blue:0.20 alpha:1.0];
    UIColor *color = enabled ? green : amber;

    [self.jitStatusButton
        setTitle:(enabled ? NSLocalizedString(@"JIT enabled", nil) : NSLocalizedString(@"Enable JIT", nil))
        forState:UIControlStateNormal];
    [self.jitStatusButton setTitleColor:color forState:UIControlStateNormal];
    self.jitStatusButton.tintColor = color;
    self.jitStatusButton.layer.borderColor = [color colorWithAlphaComponent:0.6].CGColor;
    self.jitStatusButton.backgroundColor = [color colorWithAlphaComponent:0.12];
    NSString *icon = enabled ? @"checkmark.seal.fill" : @"bolt.slash.fill";
    [self.jitStatusButton setImage:[UIImage systemImageNamed:icon] forState:UIControlStateNormal];
    // Not `enabled`: UIControlStateDisabled ignores the Normal colours and would grey the badge out exactly when it
    // should be green; this keeps the appearance and just stops taps.
    self.jitStatusButton.userInteractionEnabled = !enabled;
}

- (void)onEnableJITPressed {
    if (isJITEnabled(NO)) {
        return;
    }
    if (SKBuiltinJIT.selected && !SKBuiltinJIT.hasPairingFile) {
        [self onJITSetup:self.jitStatusButton];
        return;
    }
    [SKBuiltinJIT requestJITWithFailure:^(NSString *message) {
      UIAlertController *alert =
          [UIAlertController alertControllerWithTitle:NSLocalizedString(@"Couldn't enable JIT", nil)
                                              message:message
                                       preferredStyle:UIAlertControllerStyleAlert];
      [alert addAction:[UIAlertAction
                           actionWithTitle:NSLocalizedString(@"JIT Setup", nil)
                                     style:UIAlertActionStyleDefault
                                   handler:^(UIAlertAction *action) { [self onJITSetup:self.jitStatusButton]; }]];
      [alert addAction:[UIAlertAction actionWithTitle:@"OK" style:UIAlertActionStyleCancel handler:nil]];
      [self presentViewController:alert animated:YES completion:nil];
    }];
}

- (UIView *)sidebarDivider {
    UIView *line = [[UIView alloc] init];
    line.backgroundColor = [UIColor colorWithWhite:0.2 alpha:1.0];
    [line.heightAnchor constraintEqualToConstant:1].active = YES;
    return line;
}

- (UIButton *)createSidebarButtonWithTitle:(NSString *)title iconName:(NSString *)iconName action:(SEL)action {
    UIButton *btn = [UIButton buttonWithType:UIButtonTypeSystem];
    [btn setTitle:[NSString stringWithFormat:@"  %@", title] forState:UIControlStateNormal];
    [btn setTitleColor:UIColor.whiteColor forState:UIControlStateNormal];
    btn.contentHorizontalAlignment = UIControlContentHorizontalAlignmentLeft;
    btn.titleLabel.font = [UIFont systemFontOfSize:16];
    btn.contentEdgeInsets = UIEdgeInsetsMake(12, 8, 12, 8);
    [btn addTarget:self action:action forControlEvents:UIControlEventTouchUpInside];
    // "asset:Name" is a brand mark from the asset catalog (GitHub, Discord); anything else is an SF Symbol.
    UIImage *icon = [iconName hasPrefix:@"asset:"] ? [[UIImage imageNamed:[iconName substringFromIndex:6]]
                                                         imageWithRenderingMode:UIImageRenderingModeAlwaysTemplate]
                                                   : [UIImage systemImageNamed:iconName];
    [btn setImage:icon forState:UIControlStateNormal];
    btn.tintColor = UIColor.whiteColor;
    btn.imageEdgeInsets = UIEdgeInsetsMake(0, 0, 0, 8);
    btn.titleEdgeInsets = UIEdgeInsetsMake(0, 8, 0, 0);
    return btn;
}

- (void)toggleSidebar {
    self.sidebarOpen = !self.sidebarOpen;
    (self.sidebarOpen ? self.sidebarClosedConstraint : self.sidebarOpenConstraint).active = NO;
    (self.sidebarOpen ? self.sidebarOpenConstraint : self.sidebarClosedConstraint).active = YES;
    self.dimmingView.userInteractionEnabled = self.sidebarOpen;

    [UIView animateWithDuration:0.3
                     animations:^{
                       self.dimmingView.alpha = self.sidebarOpen ? 1.0 : 0.0;
                       [self.view layoutIfNeeded];
                     }];
}

- (UIButton *)ramStepperWithTitle:(NSString *)title action:(SEL)action {
    UIButton *button = [UIButton buttonWithType:UIButtonTypeSystem];
    [button setTitle:title forState:UIControlStateNormal];
    [button setTitleColor:UIColor.whiteColor forState:UIControlStateNormal];
    [button setTitleColor:[UIColor colorWithWhite:1.0 alpha:0.3] forState:UIControlStateDisabled];
    button.titleLabel.font = [UIFont systemFontOfSize:18 weight:UIFontWeightMedium];
    button.layer.cornerRadius = 6;
    button.translatesAutoresizingMaskIntoConstraints = NO;
    [button addTarget:self action:action forControlEvents:UIControlEventTouchUpInside];
    [NSLayoutConstraint activateConstraints:@[
        [button.widthAnchor constraintEqualToConstant:34],
        [button.heightAnchor constraintEqualToConstant:30],
    ]];
    return button;
}

- (void)onRamDecrease {
    sk_ram_set_mb(sk_ram_get_mb() - SK_RAM_STEP_MB);
    [self refreshRamLabels];
}

- (void)onRamIncrease {
    sk_ram_set_mb(sk_ram_get_mb() + SK_RAM_STEP_MB);
    [self refreshRamLabels];
}

- (void)refreshRamLabels {
    int current = sk_ram_get_mb();
    int max = sk_ram_max_mb();
    self.ramValueLabel.text = [NSString stringWithFormat:@"%d MB", current];
    self.ramMinusButton.enabled = current > SK_RAM_MIN_MB;
    self.ramPlusButton.enabled = current < max;
    self.ramFreeLabel.text =
        [NSString stringWithFormat:@"%d MB free of %d MB", sk_ram_available_mb(), sk_ram_total_mb()];
}

- (void)onSegmentChanged:(UISegmentedControl *)sender {
    NSString *mode = (sender.selectedSegmentIndex == 1) ? @"Steam" : @"Web";
    [[NSUserDefaults standardUserDefaults] setObject:mode forKey:@"login_mode"];
}


- (void)onCrashReportingChanged:(UISwitch *)sender {
    [NSUserDefaults.standardUserDefaults setBool:sender.on forKey:SKReportingEnabledKey];
}

/// A label with a switch at the trailing edge, laid out like the avoid-edges row.
- (UIView *)sidebarSwitchRowWithTitle:(NSString *)title switchView:(UISwitch *)switchView tintColor:(UIColor *)tint {
    UIView *row = [[UIView alloc] init];
    row.translatesAutoresizingMaskIntoConstraints = NO;
    UILabel *label = [[UILabel alloc] init];
    label.text = title;
    label.textColor = UIColor.whiteColor;
    label.font = [UIFont systemFontOfSize:14];
    label.numberOfLines = 0;
    // A long title wraps instead of pushing the switch past the edge.
    [label setContentCompressionResistancePriority:UILayoutPriorityDefaultLow forAxis:UILayoutConstraintAxisHorizontal];
    label.translatesAutoresizingMaskIntoConstraints = NO;
    [row addSubview:label];
    switchView.onTintColor = tint;
    switchView.translatesAutoresizingMaskIntoConstraints = NO;
    [row addSubview:switchView];
    [NSLayoutConstraint activateConstraints:@[
        [label.leadingAnchor constraintEqualToAnchor:row.leadingAnchor constant:8],
        [label.centerYAnchor constraintEqualToAnchor:row.centerYAnchor],
        [label.trailingAnchor constraintLessThanOrEqualToAnchor:switchView.leadingAnchor constant:-8],
        [switchView.trailingAnchor constraintEqualToAnchor:row.trailingAnchor constant:-8],
        [switchView.centerYAnchor constraintEqualToAnchor:row.centerYAnchor],
        [row.heightAnchor constraintEqualToConstant:44],
    ]];
    return row;
}

/// The editor's Settings page changes the same setting, so it is read again whenever the launcher appears.
- (void)refreshGraphicsSettings {
    BOOL saving = SKLowPowerMode();
    self.eventEffectsSwitch.on = [SKEventTheme enabled] && !saving;
    self.hapticsSwitch.on = SKHapticsEnabled() && !saving;
    self.eventEffectsSwitch.enabled = self.hapticsSwitch.enabled = !saving;
    self.lowPowerNote.superview.hidden = !saving;
    self.eventMusicSlider.enabled = self.eventEffectsSwitch.on;
    self.eventMusicSlider.value = [SKEventMusic volume];
    self.eventMusicLabel.alpha = self.eventMusicSlider.enabled ? 1 : 0.4;
    [self refreshEventMusicLabel];
}

- (void)onHapticsChanged:(UISwitch *)sender {
    SKSetHapticsEnabled(sender.on);
}

- (void)refreshEventMusicLabel {
    self.eventMusicLabel.text =
        [NSString stringWithFormat:@"%@: %ld%%", NSLocalizedString(@"Event music", nil), (long)[SKEventMusic volume]];
}

- (void)onEventMusicChanged:(UISlider *)sender {
    [SKEventMusic setVolume:lroundf(sender.value)];
    [self refreshEventMusicLabel];
}

- (void)onEventEffectsChanged:(UISwitch *)sender {
    [SKEventTheme setEnabled:sender.on];
    [self refreshGraphicsSettings];
    [self applyEventTheme];
}

/// Snow behind the home controls while an event runs; the server picker and JIT pill turn to glass over it.
- (void)applyEventTheme {
    // The news can arrive after the game has taken the screen.
    if ([self.presentedViewController isKindOfClass:GameViewController.class] && !self.presentedViewController.beingDismissed) return;
    BOOL on = [SKEventTheme syncOnHost:self.view];
    [SKEventTheme setGlass:on onCard:self.serverSelectorBox restoreColor:UIColor.clearColor];
    [SKEventTheme setGlass:on onCard:self.jitStatusButton restoreColor:UIColor.clearColor];
    [SKEventTheme setGlass:on onCard:self.modeSegmentedControl restoreColor:nil];
    [SKEventTheme setSnowCap:on onView:self.btnLaunch];
    [SKEventTheme setSnowCap:on onView:self.donateButton];
    [SKEventTheme setSnowCap:on onView:self.newsCard];
    [self refreshJITStatus];
}

- (void)viewWillDisappear:(BOOL)animated {
    [super viewWillDisappear:animated];
    [SKEventTheme pauseOnHost:self.view];
}

- (void)onShareLogs {
    const char *homeEnv = getenv("SKAPSULE_HOME");
    if (!homeEnv) {
        [self showAlertWithTitle:NSLocalizedString(@"No Logs", nil)
                         message:NSLocalizedString(@"SKapsule home directory is not set.", nil)];
        return;
    }
    NSString *home = [NSString stringWithUTF8String:homeEnv];
    NSString *logPath = [home stringByAppendingPathComponent:@"latestlog.txt"];
    NSFileManager *fileManager = [NSFileManager defaultManager];

    NSMutableArray *items = [NSMutableArray array];
    if ([fileManager fileExistsAtPath:logPath]) {
        [items addObject:[NSURL fileURLWithPath:logPath]];
    }

    NSString *oldLogPath = [home stringByAppendingPathComponent:@"latestlog.old.txt"];
    if ([fileManager fileExistsAtPath:oldLogPath]) {
        [items addObject:[NSURL fileURLWithPath:oldLogPath]];
    }

    // Include HotSpot crash reports (-XX:ErrorFile writes hs_err_pid*.log here) and
    // the VM GC/code-cache logs (-Xlog writes vmlog-*.log here).
    for (NSString *name in [fileManager contentsOfDirectoryAtPath:home error:nil]) {
        BOOL isCrashReport = [name hasPrefix:@"hs_err_pid"] && [name hasSuffix:@".log"];
        // No suffix test: -Xlog rotation appends an index (vmlog-<pid>.log.0).
        BOOL isVMLog = [name hasPrefix:@"vmlog-"] || [name hasPrefix:@"vmout-"];
        if (isCrashReport || isVMLog) {
            [items addObject:[NSURL fileURLWithPath:[home stringByAppendingPathComponent:name]]];
        }
    }

    if (items.count > 0) {
        UIActivityViewController *activityVC = [[UIActivityViewController alloc] initWithActivityItems:items
                                                                                 applicationActivities:nil];
        if (UIDevice.currentDevice.userInterfaceIdiom == UIUserInterfaceIdiomPad) {
            activityVC.popoverPresentationController.sourceView = self.view;
            activityVC.popoverPresentationController.sourceRect =
                CGRectMake(self.view.bounds.size.width - 50, 50, 1, 1);
        }
        [self presentViewController:activityVC animated:YES completion:nil];
    } else {
        [self showAlertWithTitle:NSLocalizedString(@"No Logs", nil)
                         message:NSLocalizedString(@"No log files found yet. Launch the game first.", nil)];
    }
}

/** isJITEnabled() only checks that a debugger is attached, so StikDebug without skapsule-jit.js assigned to this bundle
 * id looks like a working setup and the launch dies on an unserviced trap with no crash report. */
- (void)warnIfJITTrapWentUnserviced {
    // viewDidAppear runs after every modal dismiss and return from the game while the check stays true: gate it or the
    // alert repeats.
    static BOOL warned = NO;
    if (warned) return;
    if (!SKPreviousRunDiedOnJITTrap()) return;
    warned = YES;
    [self showAlertWithTitle:NSLocalizedString(@"JIT was not enabled", nil)
                     message:NSLocalizedString(@"The last launch stopped when the runtime asked for its JIT "
                                               @"memory and nothing answered.\n\nIn StikDebug, import "
                                               @"skapsule-jit.js and assign it to this app, then enable JIT "
                                               @"again. A debugger attached without that script is not enough.",
                                               nil)];
}

#pragma mark - News

/**
 * Paging carousel: with several events it starts on a random one and slides every SKNewsRotateInterval, as
 * KnightLauncher does. The first event is repeated after the last so the slide wraps forward, swapped for the real
 * first page once it settles. Hidden when there is nothing to show; slides only while visible.
 */
- (void)fetchNews {
    __weak typeof(self) weakSelf = self;
    SKNewsFetch(^(NSArray<SKNewsItem *> *items) {
      typeof(self) self = weakSelf;
      if (!self) return;
      [SKEventTheme updateWithNews:items];
      [self applyEventTheme];
      if (items.count == 0) {
          [self splashMarkReady];
          return;
      }
      self.newsItems = items;
      self.newsImageRequests = [NSMutableSet set];
      self.newsIndex = arc4random_uniform((uint32_t)items.count);
      [self buildNewsPages];
      self.newsCard.hidden = NO;
      [self.view layoutIfNeeded];
      self.newsLaidOutWidth = 0;
      [self syncNewsOffset];
      for (SKNewsItem *item in items) [self loadNewsImage:item];
      [self startNewsRotation];
      [self splashMarkReady];
    });
}

#pragma mark - Splash

/// The launch screen is the glyph on the ground; the home screen's own logo starts from the same picture and loops while
/// the screen settles (news in, 1.5 s at most). Then it flies to its place beside the title, its pieces lock together,
/// the title slides out from behind it and the other controls rise.
/// Once per process: the launcher view appears again after every game and every sheet.
static BOOL sSplashPlayed;
static const NSTimeInterval kTitleAt = 0.9, kTitleSlide = 0.6, kControlsAt = 1.05;

- (void)installSplash {
    if (sSplashPlayed || UIAccessibilityIsReduceMotionEnabled()) return;
    sSplashPlayed = YES;
    self.splash = [[UIView alloc] initWithFrame:self.view.bounds];
    self.splash.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    self.splash.backgroundColor = [UIColor colorNamed:@"LaunchBackground"] ?: [UIColor colorWithWhite:0.086 alpha:1];
    // Above the ground without leaving its place among the subviews.
    self.titleLogo.layer.zPosition = 1;
    self.titleLabel.alpha = 0;

    NSMutableArray *targets = [NSMutableArray array], *originals = [NSMutableArray array];
    UIView *ground = self.view.subviews.firstObject;
    for (UIView *v in [self.view.subviews copy]) {
        if (v == ground || v == self.sidebarView || v == self.dimmingView || v == self.titleLogo ||
            v == self.titleLabel || [v isKindOfClass:SKSnowView.class])
            continue;
        [targets addObject:v];
        [originals addObject:@[ @(v.alpha), [NSValue valueWithCGAffineTransform:v.transform] ]];
        v.alpha = 0;
    }
    self.splashTargets = targets;
    self.splashOriginals = originals;
    [self.view addSubview:self.splash];
}

- (void)startSplash {
    if (!self.splash || self.splashStarted) return;
    self.splashStarted = YES;
    [self.titleLogo startLoop];
    __weak typeof(self) weakSelf = self;
    // A slow network must not hold the screen.
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(1.5 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
      [weakSelf splashMarkReady];
    });
    // The loop shows at least once.
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.9 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
      weakSelf.splashMinDone = YES;
      [weakSelf revealSplashIfReady];
    });
}

- (void)splashMarkReady {
    if (!self.splash) return;
    self.splashReady = YES;
    [self revealSplashIfReady];
}

- (void)revealSplashIfReady {
    if (!self.splash || self.splashRevealed || !self.splashStarted || !self.splashReady || !self.splashMinDone) return;
    self.splashRevealed = YES;
    __weak typeof(self) weakSelf = self;
    [self.titleLogo playDock];
    CGAffineTransform start = self.titleLogo.transform;
    self.titleLogo.transform = CGAffineTransformIdentity;
    CAMediaTimingFunction *across = [CAMediaTimingFunction functionWithControlPoints:0.65 :0 :0.2 :1];
    CAMediaTimingFunction *up = [CAMediaTimingFunction functionWithControlPoints:0.45 :0 :0.15 :1];
    // Up first, then across and down in size, so the way there is a curve.
    void (^fly)(NSString *, CGFloat, CGFloat, CAMediaTimingFunction *) = ^(NSString *key, CGFloat from, CGFloat to, CAMediaTimingFunction *curve) {
      CABasicAnimation *a = [CABasicAnimation animationWithKeyPath:key];
      a.fromValue = @(from);
      a.toValue = @(to);
      a.duration = SKBrandLogoDockFly;
      a.timingFunction = curve;
      [weakSelf.titleLogo.layer addAnimation:a forKey:key];
    };
    fly(@"transform.translation.x", start.tx, 0, across);
    fly(@"transform.translation.y", start.ty, 0, up);
    fly(@"transform.scale", start.a, 1, across);
    [UIView animateWithDuration:0.38 delay:0.26 options:UIViewAnimationOptionCurveLinear | UIViewAnimationOptionAllowUserInteraction animations:^{
      weakSelf.splash.backgroundColor = [weakSelf.splash.backgroundColor colorWithAlphaComponent:0];
    } completion:nil];
    [self slideTitleOut];
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(kControlsAt * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
      [weakSelf.splash removeFromSuperview];
      weakSelf.splash = nil;
    });
    NSMutableArray<NSNumber *> *order = [NSMutableArray array];
    for (NSUInteger i = 0; i < self.splashTargets.count; i++) [order addObject:@(i)];
    [order sortUsingComparator:^NSComparisonResult(NSNumber *a, NSNumber *b) {
      CGFloat ya = CGRectGetMinY(self.splashTargets[a.unsignedIntegerValue].frame), yb = CGRectGetMinY(self.splashTargets[b.unsignedIntegerValue].frame);
      return ya < yb ? NSOrderedAscending : (ya > yb ? NSOrderedDescending : NSOrderedSame);
    }];
    NSUInteger rank = 0;
    for (NSNumber *n in order) {
        UIView *v = self.splashTargets[n.unsignedIntegerValue];
        NSArray *orig = self.splashOriginals[n.unsignedIntegerValue];
        CGAffineTransform final = [orig[1] CGAffineTransformValue];
        v.transform = CGAffineTransformScale(CGAffineTransformTranslate(final, 0, 18), 0.94, 0.94);
        UIViewPropertyAnimator *rise = [[UIViewPropertyAnimator alloc] initWithDuration:0.42 controlPoint1:CGPointMake(0.16, 1) controlPoint2:CGPointMake(0.3, 1) animations:^{
          // The launch button's alpha belongs to setButtonsEnabled:.
          v.alpha = v == weakSelf.btnLaunch ? (weakSelf.btnLaunch.enabled ? 1.0 : 0.4) : [orig[0] doubleValue];
          v.transform = final;
        }];
        if (v == self.btnLaunch) {
            [rise addCompletion:^(UIViewAnimatingPosition position) {
              weakSelf.btnLaunch.alpha = weakSelf.btnLaunch.enabled ? 1.0 : 0.4;
            }];
        }
        [rise startAnimationAfterDelay:kControlsAt + 0.06 * rank++];
    }
}

/// Out from behind the glyph: nothing of the title is drawn left of the glyph's edge.
- (void)slideTitleOut {
    UILabel *title = self.titleLabel;
    CGFloat way = title.bounds.size.width + kTitleGap;
    CALayer *window = [CALayer layer];
    window.backgroundColor = UIColor.blackColor.CGColor;
    // Twice the width: an update check can make the title longer on the way.
    window.frame = CGRectMake(-kTitleGap, -title.bounds.size.height, way * 2, title.bounds.size.height * 3);
    title.layer.mask = window;
    title.alpha = 1;
    void (^slide)(CALayer *, NSString *, CGFloat, CGFloat) = ^(CALayer *layer, NSString *key, CGFloat from, CGFloat to) {
      CABasicAnimation *a = [CABasicAnimation animationWithKeyPath:key];
      a.fromValue = @(from);
      a.toValue = @(to);
      a.duration = kTitleSlide;
      a.beginTime = CACurrentMediaTime() + kTitleAt;
      a.fillMode = kCAFillModeBackwards;
      a.timingFunction = [CAMediaTimingFunction functionWithControlPoints:0.16 :1 :0.3 :1];
      [layer addAnimation:a forKey:@"slide"];
    };
    slide(title.layer, @"transform.translation.x", -way, 0);
    slide(window, @"position.x", window.position.x + way, window.position.x);
    __weak typeof(self) weakSelf = self;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)((kTitleAt + kTitleSlide) * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
      title.layer.mask = nil;
      weakSelf.titleLogo.layer.zPosition = 0;
      [weakSelf.titleLogo stop];
    });
}

/// The logo waits in the middle at the launch screen's size, wherever the layout has moved its place to.
- (void)placeSplashLogo {
    if (!self.splash || self.splashRevealed || self.titleLogo.bounds.size.width == 0) return;
    CGFloat scale = [SKBrandLogoView defaultSize].width / self.titleLogo.bounds.size.width;
    CGPoint home = self.titleLogo.center;
    self.titleLogo.transform = CGAffineTransformScale(
        CGAffineTransformMakeTranslation(CGRectGetMidX(self.view.bounds) - home.x, CGRectGetMidY(self.view.bounds) - home.y), scale, scale);
}

/// With several items the strip is [last, 0 ... n-1, first], so a swipe wraps in both directions and settleNewsPage jumps
/// from either copy to its twin.
- (NSUInteger)newsLead {
    return self.newsItems.count > 1 ? 1 : 0;
}

- (NSUInteger)newsItemForPage:(NSUInteger)page {
    NSUInteger count = self.newsItems.count;
    return (page + count - self.newsLead) % count;
}

- (void)buildNewsPages {
    for (UIView *page in self.newsPages.arrangedSubviews) {
        [self.newsPages removeArrangedSubview:page];
        [page removeFromSuperview];
    }
    NSUInteger count = self.newsItems.count;
    for (NSUInteger i = 0; i < (count > 1 ? count + 2 : count); i++) {
        UIView *page = [self newsPageForItem:self.newsItems[[self newsItemForPage:i]]];
        [self.newsPages addArrangedSubview:page];
        [page.widthAnchor constraintEqualToAnchor:self.newsScroll.frameLayoutGuide.widthAnchor].active = YES;
    }
    self.newsDots.numberOfPages = count;
    self.newsDots.currentPage = self.newsIndex;
    self.newsDots.hidden = count < 2;
    self.newsScroll.scrollEnabled = count > 1;
}

/// Title and status chip at the top, body along the bottom, text shadows for contrast. The banner is newsArt's.
- (UIView *)newsPageForItem:(SKNewsItem *)item {
    UIView *page = [[UIView alloc] init];
    page.translatesAutoresizingMaskIntoConstraints = NO;

    // Evergreen events have no window: collapse the chip so the title keeps the full width.
    NSString *status = SKNewsStatusLabel(item.startsAt, item.endsAt);
    BOOL endingSoon = item.isEndingSoon;
    UIView *chip = [[UIView alloc] init];
    chip.layer.cornerRadius = 4;
    chip.clipsToBounds = YES;
    chip.hidden = (status == nil);
    // Brand warning amber with black text when ending soon, else brand pink with white
    // (SKonstruct.github.io brand/tokens/colors.json).
    chip.backgroundColor = endingSoon ? [UIColor colorWithRed:242 / 255.0 green:191 / 255.0 blue:58 / 255.0 alpha:1.0]
                                      : self.newsChipColor;
    chip.translatesAutoresizingMaskIntoConstraints = NO;
    [page addSubview:chip];

    UILabel *chipLabel = [[UILabel alloc] init];
    chipLabel.font = [UIFont systemFontOfSize:11 weight:UIFontWeightSemibold];
    chipLabel.text = status ?: @"";
    chipLabel.textColor = endingSoon ? UIColor.blackColor : UIColor.whiteColor;
    chipLabel.translatesAutoresizingMaskIntoConstraints = NO;
    [chip addSubview:chipLabel];

    UILabel *title = [[UILabel alloc] init];
    title.font = [UIFont boldSystemFontOfSize:16];
    title.textColor = UIColor.whiteColor;
    title.text = item.title;
    title.translatesAutoresizingMaskIntoConstraints = NO;
    [page addSubview:title];

    UILabel *body = [[UILabel alloc] init];
    body.font = [UIFont systemFontOfSize:13];
    body.textColor = UIColor.whiteColor;
    body.numberOfLines = 0;
    body.text = item.body;
    body.translatesAutoresizingMaskIntoConstraints = NO;
    [page addSubview:body];
    // The banner art is arbitrary: the text carries its own contrast, as a shadow.
    for (UILabel *l in @[ title, body ]) {
        l.layer.shadowColor = UIColor.blackColor.CGColor;
        l.layer.shadowOpacity = 0.9;
        l.layer.shadowRadius = 3;
        l.layer.shadowOffset = CGSizeMake(0, 1);
        l.layer.masksToBounds = NO;
    }

    [NSLayoutConstraint activateConstraints:@[
        [chip.topAnchor constraintEqualToAnchor:page.topAnchor constant:12],
        [chip.trailingAnchor constraintEqualToAnchor:page.trailingAnchor constant:-12],
        [chip.heightAnchor constraintEqualToConstant:status ? 20 : 0],
        [chipLabel.leadingAnchor constraintEqualToAnchor:chip.leadingAnchor constant:10],
        [chipLabel.trailingAnchor constraintEqualToAnchor:chip.trailingAnchor constant:-10],
        [chipLabel.centerYAnchor constraintEqualToAnchor:chip.centerYAnchor],
        [title.topAnchor constraintEqualToAnchor:page.topAnchor constant:12],
        [title.leadingAnchor constraintEqualToAnchor:page.leadingAnchor constant:12],
        status ? [title.trailingAnchor constraintLessThanOrEqualToAnchor:chip.leadingAnchor constant:-8]
               : [title.trailingAnchor constraintEqualToAnchor:page.trailingAnchor constant:-12],
        [body.topAnchor constraintGreaterThanOrEqualToAnchor:title.bottomAnchor constant:2],
        [body.leadingAnchor constraintEqualToAnchor:page.leadingAnchor constant:12],
        [body.trailingAnchor constraintEqualToAnchor:page.trailingAnchor constant:-12],
        [body.bottomAnchor constraintEqualToAnchor:page.bottomAnchor constant:-32],
    ]];
    return page;
}

- (void)startNewsRotation {
    [self.newsTimer invalidate];
    self.newsTimer = nil;
    if (self.newsItems.count < 2 || !self.viewIfLoaded.window) return;
    __weak typeof(self) weakSelf = self;
    self.newsTimer = [NSTimer scheduledTimerWithTimeInterval:SKNewsRotateInterval
                                                     repeats:YES
                                                       block:^(NSTimer *timer) { [weakSelf advanceNews]; }];
}

static const NSTimeInterval kNewsTurn = 1.1;

- (void)advanceNews {
    CGFloat width = self.newsScroll.bounds.size.width;
    if (width <= 0 || self.newsItems.count < 2) return;
    SKNewsMotion motion = self.newsArt.motion;
    if (motion != SKNewsMotionWave) {
        [self.newsScroll setContentOffset:CGPointMake((self.newsIndex + 1 + self.newsLead) * width, 0)
                                 animated:motion == SKNewsMotionSlide];
        if (motion == SKNewsMotionStill) [self settleNewsPage];
        return;
    }
    // The strip's own slide is over in a third of the time the wave takes.
    [self stopNewsTurn];
    self.newsTurnFrom = self.newsIndex + self.newsLead;
    self.newsTurnBegan = 0;
    self.newsTurn = [CADisplayLink displayLinkWithTarget:self selector:@selector(turnNews:)];
    [self.newsTurn addToRunLoop:NSRunLoop.mainRunLoop forMode:NSRunLoopCommonModes];
}

- (void)turnNews:(CADisplayLink *)link {
    if (self.newsTurnBegan == 0) self.newsTurnBegan = link.timestamp;
    CGFloat t = MIN(1, (link.targetTimestamp - self.newsTurnBegan) / kNewsTurn);
    CGFloat at = self.newsTurnFrom + 0.5 * (1 - cos(M_PI * t));
    self.newsScroll.contentOffset = CGPointMake(at * self.newsScroll.bounds.size.width, 0);
    if (t < 1) return;
    [self stopNewsTurn];
    [self settleNewsPage];
}

- (void)stopNewsTurn {
    [self.newsTurn invalidate];
    self.newsTurn = nil;
}

/// The card must not be left between two events when the screen goes.
- (void)finishNewsTurn {
    if (!self.newsTurn) return;
    [self stopNewsTurn];
    self.newsScroll.contentOffset = CGPointMake((self.newsTurnFrom + 1) * self.newsScroll.bounds.size.width, 0);
    [self settleNewsPage];
}

- (void)placeNewsArt {
    CGFloat width = self.newsScroll.bounds.size.width;
    NSArray<UIView *> *pages = self.newsPages.arrangedSubviews;
    if (width <= 0 || pages.count == 0) return;
    CGFloat at = MIN(MAX(self.newsScroll.contentOffset.x / width, 0), pages.count - 1);
    // Offsets are rounded to pixels.
    if (fabs(at - round(at)) * width < 0.5) at = round(at);
    NSUInteger page = (NSUInteger)at, next = MIN(page + 1, pages.count - 1);
    [self.newsArt placePage:pages[page]
                    picture:self.newsItems[[self newsItemForPage:page]].imageURL
                       next:pages[next]
                    picture:self.newsItems[[self newsItemForPage:next]].imageURL
                   progress:at - page];
}

/// After a width change (rotation, first layout), so it never rests between two pages.
- (void)syncNewsOffset {
    CGFloat width = self.newsScroll.bounds.size.width;
    if (width <= 0 || width == self.newsLaidOutWidth) return;
    self.newsLaidOutWidth = width;
    [self stopNewsTurn];
    self.newsScroll.contentOffset = CGPointMake((self.newsIndex + self.newsLead) * width, 0);
    [self placeNewsArt];
}

- (void)viewDidLayoutSubviews {
    [super viewDidLayoutSubviews];
    [self placeSplashLogo];
    [self syncNewsOffset];
}

- (void)scrollViewDidScroll:(UIScrollView *)scrollView {
    CGFloat width = scrollView.bounds.size.width;
    NSUInteger count = self.newsItems.count;
    if (scrollView != self.newsScroll || width <= 0 || width != self.newsLaidOutWidth || count == 0) return;
    NSInteger page = MAX(lround(scrollView.contentOffset.x / width), 0);
    self.newsIndex = [self newsItemForPage:(NSUInteger)page];
    self.newsDots.currentPage = self.newsIndex;
    [self placeNewsArt];
}

- (void)settleNewsPage {
    CGFloat width = self.newsScroll.bounds.size.width;
    NSUInteger count = self.newsItems.count;
    if (width <= 0 || count < 2) return;
    CGFloat x = self.newsScroll.contentOffset.x;
    if (x >= (count + 1) * width - 0.5) {
        self.newsScroll.contentOffset = CGPointMake(width, 0);
    } else if (x <= 0.5) {
        self.newsScroll.contentOffset = CGPointMake(count * width, 0);
    }
}

- (void)scrollViewDidEndScrollingAnimation:(UIScrollView *)scrollView {
    if (scrollView == self.newsScroll) [self settleNewsPage];
}

- (void)scrollViewWillBeginDragging:(UIScrollView *)scrollView {
    if (scrollView != self.newsScroll) return;
    [self stopNewsTurn];
    [self.newsTimer invalidate];
    self.newsTimer = nil;
}

- (void)scrollViewDidEndDragging:(UIScrollView *)scrollView willDecelerate:(BOOL)decelerate {
    if (scrollView == self.newsScroll && !decelerate) {
        [self settleNewsPage];
        [self startNewsRotation];
    }
}

- (void)scrollViewDidEndDecelerating:(UIScrollView *)scrollView {
    if (scrollView != self.newsScroll) return;
    [self settleNewsPage];
    [self startNewsRotation];
}

/// The decoded banners stay pinned behind the running game; when memory runs short and the launcher is not on screen
/// they go.
- (void)didReceiveMemoryWarning {
    [super didReceiveMemoryWarning];
    if (self.view.window || !self.newsImageRequests.count) return;
    [self.newsArt purge];
    [self.newsImageRequests removeAllObjects];
    self.newsImagesPurged = YES;
}

- (void)reloadNewsImagesIfPurged {
    if (!self.newsImagesPurged) return;
    self.newsImagesPurged = NO;
    for (SKNewsItem *item in self.newsItems) [self loadNewsImage:item];
}

/// Each URL is requested once per feed load, so a failing one is not retried every rotation.
- (void)loadNewsImage:(SKNewsItem *)item {
    if (!item.imageURL || [self.newsImageRequests containsObject:item.imageURL]) return;
    [self.newsImageRequests addObject:item.imageURL];
    __weak typeof(self) weakSelf = self;
    SKNewsFetchImage(item.imageURL, ^(UIImage *image) {
      [weakSelf.newsArt setImage:image forURL:item.imageURL];
    });
}

- (void)onNewsTapped {
    NSString *link = self.newsIndex < self.newsItems.count ? self.newsItems[self.newsIndex].link : nil;
    if (link) [self openURLWithSafariFallback:link];
}

#pragma mark - Update check

/// Drops a leading "v" and "-dev"/"-rc.1"/"+build" suffixes so they cannot add components.
static NSArray<NSString *> *SKVersionParts(NSString *version) {
    NSRange suffix = [version rangeOfCharacterFromSet:[NSCharacterSet characterSetWithCharactersInString:@"-+"]];
    if (suffix.location != NSNotFound) version = [version substringToIndex:suffix.location];
    if ([version hasPrefix:@"v"]) version = [version substringFromIndex:1];
    return [version componentsSeparatedByString:@"."];
}

/// Non-numeric components count as 0.
static int SKCompareVersions(NSString *a, NSString *b) {
    NSArray<NSString *> *ap = SKVersionParts(a);
    NSArray<NSString *> *bp = SKVersionParts(b);
    NSUInteger n = MAX(ap.count, bp.count);
    for (NSUInteger i = 0; i < n; i++) {
        int av = i < ap.count ? ap[i].intValue : 0;
        int bv = i < bp.count ? bp[i].intValue : 0;
        if (av != bv) return av < bv ? -1 : 1;
    }
    return 0;
}

/// A sideloaded app cannot install its own update, so iOS only notifies and links out. The API allows 60
/// unauthenticated requests an hour per IP, so a good response is cached six hours.
- (void)checkForUpdate {
    [self checkForUpdateForced:NO completion:nil];
}

/// `force` skips the cache. `completion` runs on the main queue with {version, url}, or nil if unreadable.
- (void)checkForUpdateForced:(BOOL)force completion:(void (^)(NSDictionary *result))completion {
    NSUserDefaults *defaults = NSUserDefaults.standardUserDefaults;
    NSDate *lastCheck = [defaults objectForKey:@"update_check_time"];
    NSDictionary *cached = [defaults dictionaryForKey:@"update_check_result"];
    // A cached answer belongs to the version that fetched it: after an update it would call a fresh install a
    // development build.
    BOOL cacheIsCurrent = [[defaults stringForKey:@"update_check_app_version"] isEqualToString:@CONFIG_VERSION];
    if (!force && cacheIsCurrent && cached && lastCheck && -lastCheck.timeIntervalSinceNow < 6 * 60 * 60) {
        [self applyUpdateResult:cached];
        if (completion) completion(cached);
        return;
    }

    NSMutableURLRequest *request =
        [NSMutableURLRequest requestWithURL:[NSURL URLWithString:@"https://api.github.com/repos/SKonstruct/"
                                                                 @"SKapsule-iOS/releases/latest"]];
    [request setValue:@"application/vnd.github+json" forHTTPHeaderField:@"Accept"];
    [request setValue:@"SKapsule-iOS" forHTTPHeaderField:@"User-Agent"];
    request.timeoutInterval = 10;

    __weak typeof(self) weakSelf = self;
    void (^fail)(void) = ^{
      if (!completion) return;
      dispatch_async(dispatch_get_main_queue(), ^{ completion(nil); });
    };
    [[NSURLSession.sharedSession
        dataTaskWithRequest:request
          completionHandler:^(NSData *data, NSURLResponse *response, NSError *error) {
            if (error || ((NSHTTPURLResponse *)response).statusCode != 200 || !data) {
                fail();
                return;
            }
            NSDictionary *json = [NSJSONSerialization JSONObjectWithData:data options:0 error:nil];
            if (![json isKindOfClass:NSDictionary.class]) {
                fail();
                return;
            }
            NSString *tag = json[@"tag_name"];
            NSString *htmlURL = json[@"html_url"];
            if (![tag isKindOfClass:NSString.class] || ![htmlURL isKindOfClass:NSString.class] || tag.length == 0 ||
                htmlURL.length == 0) {
                {
                    fail();
                    return;
                }
            }
            // The link is cached and later opened, so only this repo's GitHub pages are believed.
            NSURL *releasePage = [NSURL URLWithString:htmlURL];
            if (![releasePage.scheme isEqualToString:@"https"] || ![releasePage.host isEqualToString:@"github.com"] ||
                ![releasePage.path hasPrefix:@"/SKonstruct/SKapsule-iOS/"]) {
                fail();
                return;
            }
            NSDictionary *result = @{
                @"version": [tag hasPrefix:@"v"] ? [tag substringFromIndex:1] : tag,
                @"url": htmlURL,
            };
            [defaults setObject:result forKey:@"update_check_result"];
            [defaults setObject:NSDate.date forKey:@"update_check_time"];
            [defaults setObject:@CONFIG_VERSION forKey:@"update_check_app_version"];
            dispatch_async(dispatch_get_main_queue(), ^{
              [weakSelf applyUpdateResult:result];
              if (completion) completion(result);
            });
          }] resume];
}

/// Unlike the quiet launch check it always answers.
- (void)onCheckForUpdates {
    if (self.checkingForUpdates) return;
    self.checkingForUpdates = YES;
    UIButton *button = self.checkUpdatesButton;
    NSString *idleTitle = [button titleForState:UIControlStateNormal];
    [button setTitle:NSLocalizedString(@"  Checking…", nil) forState:UIControlStateNormal];
    button.enabled = NO;
    [self checkForUpdateForced:YES
                    completion:^(NSDictionary *result) {
                      self.checkingForUpdates = NO;
                      [button setTitle:idleTitle forState:UIControlStateNormal];
                      button.enabled = YES;
                      NSString *remote = result[@"version"];
                      NSString *url = result[@"url"];
                      if (![remote isKindOfClass:NSString.class] || ![url isKindOfClass:NSString.class]) {
                          [self showAlertWithTitle:NSLocalizedString(@"Couldn't Check for Updates", nil)
                                           message:NSLocalizedString(
                                                       @"Check your connection and try again. GitHub also limits "
                                                       @"how often a network can ask, so a busy network may need "
                                                       @"to wait a while.",
                                                       nil)];
                          return;
                      }
                      int cmp = SKCompareVersions(@CONFIG_VERSION, remote);
                      if (cmp > 0) {
                          [self showAlertWithTitle:NSLocalizedString(@"Development Build", nil)
                                           message:[NSString stringWithFormat:NSLocalizedString(
                                                                                  @"You're on v%s, which is newer than "
                                                                                  @"the latest release (v%@).",
                                                                                  nil),
                                                                              CONFIG_VERSION, remote]];
                          return;
                      }
                      if (cmp == 0) {
                          self.titleLabel.text = [NSString stringWithFormat:@"SKapsule-iOS v%s", CONFIG_VERSION];
                          self.titleLabel.textColor = UIColor.whiteColor;
                          [self
                              showAlertWithTitle:NSLocalizedString(@"Up to Date", nil)
                                         message:[NSString
                                                     stringWithFormat:NSLocalizedString(
                                                                          @"You're on the latest version (v%s).", nil),
                                                                      CONFIG_VERSION]];
                          return;
                      }
                      UIAlertController *alert = [UIAlertController
                          alertControllerWithTitle:NSLocalizedString(@"Update Available", nil)
                                           message:[NSString stringWithFormat:NSLocalizedString(
                                                                                  @"v%@ is out; you have v%s. Download "
                                                                                  @"the new IPA from the release page "
                                                                                  @"and install it the same way you "
                                                                                  @"installed this one.",
                                                                                  nil),
                                                                              remote, CONFIG_VERSION]
                                    preferredStyle:UIAlertControllerStyleAlert];
                      [alert addAction:[UIAlertAction actionWithTitle:NSLocalizedString(@"View Release", nil)
                                                                style:UIAlertActionStyleDefault
                                                              handler:^(UIAlertAction *action) {
                                                                [self openURLWithSafariFallback:url];
                                                              }]];
                      [alert addAction:[UIAlertAction actionWithTitle:NSLocalizedString(@"Not Now", nil)
                                                                style:UIAlertActionStyleCancel
                                                              handler:nil]];
                      [self presentViewController:alert animated:YES completion:nil];
                    }];
}

- (void)applyUpdateResult:(NSDictionary *)result {
    NSString *remote = result[@"version"];
    NSString *url = result[@"url"];
    if (![remote isKindOfClass:NSString.class] || ![url isKindOfClass:NSString.class]) return;

    int cmp = SKCompareVersions(@CONFIG_VERSION, remote);
    if (cmp > 0) {
        self.titleLabel.text = [NSString stringWithFormat:@"SKapsule-iOS v%s-dev", CONFIG_VERSION];
        self.titleLabel.textColor = [UIColor colorWithRed:0.95 green:0.75 blue:0.23 alpha:1.0];
        self.updateButton.hidden = YES;
        return;
    }
    if (cmp == 0) {
        self.updateButton.hidden = YES;
        return;
    }

    self.updateURL = url;
    [self.updateButton setTitle:[NSString stringWithFormat:NSLocalizedString(@"Update available - v%@", nil), remote]
                       forState:UIControlStateNormal];
    self.updateButton.hidden = NO;
}

- (void)onUpdateTapped {
    if (self.updateURL) [self openURLWithSafariFallback:self.updateURL];
}

- (BOOL)textView:(UITextView *)textView
    shouldInteractWithURL:(NSURL *)URL
                  inRange:(NSRange)characterRange
              interaction:(UITextItemInteraction)interaction {
    if (textView == self.creditView) [self openURLWithSafariFallback:URL.absoluteString];
    return NO;
}

- (void)openURLWithSafariFallback:(NSString *)urlString {
    NSURL *url = [NSURL URLWithString:urlString];
    NSString *scheme = url.scheme.lowercaseString;
    if (!url.host.length || !([scheme isEqualToString:@"https"] || [scheme isEqualToString:@"http"])) return;
    [[UIApplication sharedApplication] openURL:url
                                       options:@{}
                             completionHandler:^(BOOL success) {
                               if (!success) {
                                   dispatch_async(dispatch_get_main_queue(), ^{
                                     SFSafariViewController *safari = [[SFSafariViewController alloc] initWithURL:url];
                                     [self presentViewController:safari animated:YES completion:nil];
                                   });
                               }
                             }];
}

- (void)onGraphicsSettings {
    [self openControlsEditorOnSettingsPage:YES];
}

- (void)onWebsites {
    if (self.sidebarOpen) {
        [self toggleSidebar];
    }
    // Kept, so an open site survives leaving the screen until its Back button closes it.
    if (!self.webTools) self.webTools = [[SKWebToolsViewController alloc] init];
    self.webTools.modalPresentationStyle = UIModalPresentationFullScreen;
    [self presentViewController:self.webTools animated:YES completion:nil];
}

- (void)onEditControls {
    [self openControlsEditorOnSettingsPage:NO];
}

- (void)openControlsEditorOnSettingsPage:(BOOL)settings {
    // The sidebar is a sibling view, not presented: it would still sit behind the editor on return.
    if (self.sidebarOpen) {
        [self toggleSidebar];
    }
    SKControlsEditorViewController *editor = [[SKControlsEditorViewController alloc] init];
    editor.opensSettingsPage = settings;
    editor.modalPresentationStyle = UIModalPresentationFullScreen;
    [self presentViewController:editor animated:YES completion:nil];
}

- (void)onOpenFolder {
    NSString *docsDir = NSSearchPathForDirectoriesInDomains(NSDocumentDirectory, NSUserDomainMask, YES).firstObject;
    if (!docsDir) {
        [self showAlertWithTitle:NSLocalizedString(@"Open Folder", nil)
                         message:NSLocalizedString(@"Could not locate Documents directory.", nil)];
        return;
    }
    NSURL *docsURL = [NSURL fileURLWithPath:docsDir];
    // shareddocuments:// + the Documents path (visible via UIFileSharingEnabled) opens Files on the game folder; the
    // folder picker, which starts there too, is the fallback.
    NSString *escaped =
        [docsDir stringByAddingPercentEncodingWithAllowedCharacters:NSCharacterSet.URLPathAllowedCharacterSet];
    NSURL *filesURL = escaped ? [NSURL URLWithString:[@"shareddocuments://" stringByAppendingString:escaped]] : nil;
    __weak typeof(self) weakSelf = self;
    void (^pickFolder)(void) = ^{
      typeof(self) strongSelf = weakSelf;
      if (!strongSelf) return;
      UIDocumentPickerViewController *picker = [[UIDocumentPickerViewController alloc]
          initForOpeningContentTypes:@[[UTType typeWithIdentifier:@"public.folder"]]];
      picker.directoryURL = docsURL;
      picker.delegate = (id)strongSelf;
      [strongSelf presentViewController:picker animated:YES completion:nil];
    };
    if (!filesURL) {
        pickFolder();
        return;
    }
    [UIApplication.sharedApplication openURL:filesURL
                                     options:@{}
                           completionHandler:^(BOOL opened) {
                             if (!opened) dispatch_async(dispatch_get_main_queue(), pickFolder);
                           }];
}

- (void)onGitHub {
    [self openURLWithSafariFallback:@"https://github.com/SKonstruct/SKapsule-iOS"];
}

- (void)onDonate {
    [self openURLWithSafariFallback:@"https://buymeacoffee.com/sirdankk"];
}

- (void)onDiscord {
    [self openURLWithSafariFallback:@"https://dankware.alwaysdata.net/discord"];
}

- (void)onLogout {
    UIAlertController *alert =
        [UIAlertController alertControllerWithTitle:NSLocalizedString(@"Logout", nil)
                                            message:NSLocalizedString(@"Sign out of Steam? Your saved session will be "
                                                                      @"cleared.",
                                                                      nil)
                                     preferredStyle:UIAlertControllerStyleAlert];
    [alert addAction:[UIAlertAction actionWithTitle:NSLocalizedString(@"Sign out", nil)
                                              style:UIAlertActionStyleDestructive
                                            handler:^(UIAlertAction *action) {
                                              [SKInstaller clearSteamLogin];
                                              [self updateLogoutButtonVisibility];
                                            }]];
    [alert addAction:[UIAlertAction actionWithTitle:NSLocalizedString(@"Cancel", nil)
                                              style:UIAlertActionStyleCancel
                                            handler:nil]];
    [self presentViewController:alert animated:YES completion:nil];
}

- (void)updateLogoutButtonVisibility {
    BOOL hasCreds = [NSFileManager.defaultManager fileExistsAtPath:[SKInstaller credFilePath]];
    self.btnLogout.hidden = !hasCreds;
    self.logoutDivider.hidden = !hasCreds;
}

#pragma mark - JIT setup

- (void)onJITSetup:(UIView *)sender {
    [self presentViewController:[SKJITSetupViewController sheet] animated:YES completion:nil];
}

- (void)showAlertWithTitle:(NSString *)title message:(NSString *)message {
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:title
                                                                   message:message
                                                            preferredStyle:UIAlertControllerStyleAlert];
    [alert addAction:[UIAlertAction actionWithTitle:@"OK" style:UIAlertActionStyleDefault handler:nil]];
    [self presentViewController:alert animated:YES completion:nil];
}

- (void)onLaunchPressed {
    SKLoginMode mode = (self.modeSegmentedControl.selectedSegmentIndex == 1) ? SKLoginModeSteam : SKLoginModeWeb;
    NSDictionary *server = SKServers.selectedServer;
    // Steam tickets belong to Official; a private server gets the stock logon window instead.
    if (server) mode = SKLoginModeWeb;
    [self pointGameAtServer:server
                       then:^{
                         if (mode == SKLoginModeSteam) {
                             [self onPlaySteam];
                         } else {
                             [self onPlayWeb];
                         }
                       }];
}

/// Official is written too, so a game left on a private server is healed before anything of Official's (a Steam token)
/// is sent; that write failing stops the launch.
- (void)pointGameAtServer:(NSDictionary *)server then:(void (^)(void))proceed {
    const char *homeEnv = getenv("SKAPSULE_HOME");
    NSString *jar = homeEnv ? [[[NSString stringWithUTF8String:homeEnv] stringByAppendingPathComponent:@"sk"]
                                  stringByAppendingPathComponent:@"code/config.jar"]
                            : nil;
    [self setButtonsEnabled:NO];
    dispatch_async(dispatch_get_global_queue(DISPATCH_QUEUE_PRIORITY_DEFAULT, 0), ^{
      NSError *error = nil;
      BOOL ok = NO;
      if (jar) {
          [SKInstaller repairGameJars];
          [SKModManager preservePristineCodeJarNamed:@"config.jar"];
          ok = [SKServers applyServer:server toConfigJar:jar error:&error];
      }
      BOOL updatePending =
          ok && server &&
          [SKServers
              updatePendingForGameAtPath:[jar stringByDeletingLastPathComponent].stringByDeletingLastPathComponent];
      dispatch_async(dispatch_get_main_queue(), ^{
        [self setButtonsEnabled:YES];
        BOOL notInstalled = !ok && jar && error.code == 1;
        if (updatePending) {
            [self showAlertWithTitle:NSLocalizedString(@"Servers", nil)
                             message:NSLocalizedString(
                                         @"The game has an update. Select Official and launch once so it updates, "
                                         @"then connect to this server.",
                                         nil)];
        } else if (ok || (notInstalled && !server)) {
            // Not installed yet and heading for Official: the first launch downloads Official's files.
            proceed();
        } else if (notInstalled) {
            [self showAlertWithTitle:NSLocalizedString(@"Servers", nil)
                             message:NSLocalizedString(
                                         @"Launch the game once on Official first, so its files are downloaded, "
                                         @"then connect to this server.",
                                         nil)];
        } else {
            [self showAlertWithTitle:NSLocalizedString(@"Servers", nil)
                             message:[NSString stringWithFormat:NSLocalizedString(
                                                                    @"Couldn't point the game at this server: %@", nil),
                                                                error.localizedDescription
                                                                    ?: NSLocalizedString(@"unknown error", nil)]];
        }
      });
    });
}

/// Split control: the server name (tap to choose) and an action (add on Official, edit on a private server).
- (UIView *)makeServerSelector {
    UIColor *dim = [UIColor colorWithWhite:0.6 alpha:1.0];
    UIView *box = [[UIView alloc] init];
    box.layer.cornerRadius = 24;
    box.layer.borderWidth = 1;
    box.layer.borderColor = [UIColor colorWithWhite:0.2 alpha:1.0].CGColor;
    box.clipsToBounds = YES;
    box.translatesAutoresizingMaskIntoConstraints = NO;

    UIButton *pick = [UIButton buttonWithType:UIButtonTypeCustom];
    pick.translatesAutoresizingMaskIntoConstraints = NO;
    pick.isAccessibilityElement = YES;
    pick.accessibilityTraits = UIAccessibilityTraitButton;
    pick.accessibilityHint = NSLocalizedString(@"Choose a server", nil);
    pick.showsMenuAsPrimaryAction = YES;
    pick.menu = [UIMenu menuWithChildren:@[[UIDeferredMenuElement elementWithUncachedProvider:^(void (^completion)(
                                             NSArray<UIMenuElement *> *)) { completion([self serverMenuItems]); }]]];
    [pick addTarget:self
                  action:@selector(onServerPickDown:)
        forControlEvents:UIControlEventTouchDown | UIControlEventTouchDragEnter];
    [pick addTarget:self
                  action:@selector(onServerPickUp:)
        forControlEvents:UIControlEventTouchUpInside | UIControlEventTouchUpOutside | UIControlEventTouchCancel |
                         UIControlEventTouchDragExit | UIControlEventMenuActionTriggered];
    self.serverPick = pick;

    UIImageView *icon = [[UIImageView alloc] initWithImage:[UIImage systemImageNamed:@"server.rack"]];
    icon.tintColor = dim;
    icon.contentMode = UIViewContentModeScaleAspectFit;
    UILabel *caption = [[UILabel alloc] init];
    caption.text = NSLocalizedString(@"Server", nil);
    caption.font = [UIFont systemFontOfSize:11];
    caption.textColor = dim;
    self.serverNameLabel = [[UILabel alloc] init];
    self.serverNameLabel.font = [UIFont systemFontOfSize:15 weight:UIFontWeightBold];
    self.serverNameLabel.textColor = UIColor.whiteColor;
    self.serverNameLabel.lineBreakMode = NSLineBreakByTruncatingTail;
    UIStackView *labels = [[UIStackView alloc] initWithArrangedSubviews:@[caption, self.serverNameLabel]];
    labels.axis = UILayoutConstraintAxisVertical;
    labels.userInteractionEnabled = NO;
    UIImageView *chevron = [[UIImageView alloc] initWithImage:[UIImage systemImageNamed:@"chevron.down"]];
    chevron.tintColor = dim;
    chevron.contentMode = UIViewContentModeScaleAspectFit;
    for (UIView *v in @[icon, labels, chevron]) {
        v.translatesAutoresizingMaskIntoConstraints = NO;
        v.userInteractionEnabled = NO;
        [pick addSubview:v];
    }

    UIView *divider = [[UIView alloc] init];
    divider.backgroundColor = [UIColor colorWithWhite:0.2 alpha:1.0];
    divider.translatesAutoresizingMaskIntoConstraints = NO;
    self.serverActionButton = [UIButton buttonWithType:UIButtonTypeSystem];
    self.serverActionButton.tintColor = UIColor.whiteColor;
    self.serverActionButton.translatesAutoresizingMaskIntoConstraints = NO;
    [self.serverActionButton addTarget:self
                                action:@selector(onServerAction)
                      forControlEvents:UIControlEventTouchUpInside];

    for (UIView *v in @[pick, divider, self.serverActionButton]) [box addSubview:v];
    [NSLayoutConstraint activateConstraints:@[
        [box.widthAnchor constraintEqualToConstant:240],
        [box.heightAnchor constraintEqualToConstant:48],
        [pick.leadingAnchor constraintEqualToAnchor:box.leadingAnchor],
        [pick.topAnchor constraintEqualToAnchor:box.topAnchor],
        [pick.bottomAnchor constraintEqualToAnchor:box.bottomAnchor],
        [pick.trailingAnchor constraintEqualToAnchor:divider.leadingAnchor],
        [divider.widthAnchor constraintEqualToConstant:1],
        [divider.heightAnchor constraintEqualToConstant:24],
        [divider.centerYAnchor constraintEqualToAnchor:box.centerYAnchor],
        [divider.trailingAnchor constraintEqualToAnchor:self.serverActionButton.leadingAnchor],
        [self.serverActionButton.trailingAnchor constraintEqualToAnchor:box.trailingAnchor],
        [self.serverActionButton.topAnchor constraintEqualToAnchor:box.topAnchor],
        [self.serverActionButton.bottomAnchor constraintEqualToAnchor:box.bottomAnchor],
        [self.serverActionButton.widthAnchor constraintEqualToConstant:48],
        [icon.leadingAnchor constraintEqualToAnchor:pick.leadingAnchor constant:16],
        [icon.centerYAnchor constraintEqualToAnchor:pick.centerYAnchor],
        [icon.widthAnchor constraintEqualToConstant:18],
        [labels.leadingAnchor constraintEqualToAnchor:icon.trailingAnchor constant:10],
        [labels.centerYAnchor constraintEqualToAnchor:pick.centerYAnchor],
        [labels.trailingAnchor constraintEqualToAnchor:chevron.leadingAnchor constant:-6],
        [chevron.trailingAnchor constraintEqualToAnchor:pick.trailingAnchor constant:-8],
        [chevron.centerYAnchor constraintEqualToAnchor:pick.centerYAnchor],
        [chevron.widthAnchor constraintEqualToConstant:18],
    ]];
    return box;
}

- (void)onServerPickDown:(UIControl *)pick {
    pick.backgroundColor = [UIColor colorWithWhite:1 alpha:0.08];
}

- (void)onServerPickUp:(UIControl *)pick {
    pick.backgroundColor = UIColor.clearColor;
}

- (nullable NSString *)playerCountText {
    NSInteger total = self.servicePlayers > 0 ? self.servicePlayers : (NSInteger)roundf(self.liveSteamPlayers * kPlayerEstimateMult) +
                      (NSInteger)roundf(self.previewSteamPlayers * kPlayerEstimateMult);
    return total > 0 ? [NSString stringWithFormat:NSLocalizedString(@"Fight alongside ~%ld other Spiral Knights!", nil),
                                                  (long)total]
                     : nil;
}

/// Steam sign-in belongs to Official: a private server hides the Web/Steam switch and Play uses Web; the saved choice
/// is kept.
- (void)showSelectedServer {
    NSDictionary *server = SKServers.selectedServer;
    NSString *name = server[SKServerNameKey] ?: NSLocalizedString(@"Official", nil);
    self.serverNameLabel.text = name;
    self.serverPick.accessibilityLabel = [NSString stringWithFormat:NSLocalizedString(@"Server: %@", nil), name];
    [self.serverActionButton setImage:[UIImage systemImageNamed:server ? @"pencil" : @"plus"]
                             forState:UIControlStateNormal];
    self.serverActionButton.accessibilityLabel =
        server ? NSLocalizedString(@"Edit server", nil) : NSLocalizedString(@"Add server", nil);
    self.modeSegmentedControl.hidden = server != nil;
    self.subtitleLabel.text =
        (server ? nil : [self playerCountText]) ?: NSLocalizedString(@"Spiral Knights for iOS", nil);
}

- (void)onServerAction {
    [self presentServerForm:SKServers.selectedServer draft:nil];
}

- (NSArray<UIMenuElement *> *)serverMenuItems {
    NSDictionary *selected = SKServers.selectedServer;
    __weak typeof(self) weakSelf = self;
    UIAction *official = [UIAction actionWithTitle:NSLocalizedString(@"Official", nil)
                                             image:[UIImage systemImageNamed:@"globe"]
                                        identifier:nil
                                           handler:^(UIAction *action) {
                                             [SKServers selectServerWithId:nil];
                                             [weakSelf showSelectedServer];
                                           }];
    official.state = selected ? UIMenuElementStateOff : UIMenuElementStateOn;
    NSMutableArray<UIMenuElement *> *rows = [NSMutableArray arrayWithObject:official];
    for (NSDictionary *server in SKServers.servers) {
        UIAction *row = [UIAction actionWithTitle:server[SKServerNameKey]
                                            image:[UIImage systemImageNamed:@"server.rack"]
                                       identifier:nil
                                          handler:^(UIAction *action) {
                                            [SKServers selectServerWithId:server[SKServerIdKey]];
                                            [weakSelf showSelectedServer];
                                          }];
        row.state = [server[SKServerIdKey] isEqualToString:selected[SKServerIdKey]] ? UIMenuElementStateOn
                                                                                    : UIMenuElementStateOff;
        [rows addObject:row];
    }
    UIAction *add = [UIAction actionWithTitle:NSLocalizedString(@"Add Server…", nil)
                                        image:[UIImage systemImageNamed:@"plus"]
                                   identifier:nil
                                      handler:^(UIAction *action) { [weakSelf presentServerForm:nil draft:nil]; }];
    return @[
        [UIMenu menuWithTitle:@"" image:nil identifier:nil options:UIMenuOptionsDisplayInline children:rows],
        [UIMenu menuWithTitle:@"" image:nil identifier:nil options:UIMenuOptionsDisplayInline children:@[add]],
    ];
}

- (void)presentServerForm:(NSDictionary *)existing draft:(NSDictionary *)draft {
    NSDictionary *shown = draft ?: existing;
    UIAlertController *alert = [UIAlertController
        alertControllerWithTitle:existing ? NSLocalizedString(@"Edit Server", nil)
                                          : NSLocalizedString(@"Add Server", nil)
                         message:NSLocalizedString(@"Leave the key and URLs blank to use Official's.", nil)
                  preferredStyle:UIAlertControllerStyleAlert];
    NSArray *fields = @[
        @[NSLocalizedString(@"Name", nil), SKServerNameKey],
        @[NSLocalizedString(@"Address", nil), SKServerHostKey],
        @[NSLocalizedString(@"Port", nil), SKServerPortKey],
        @[NSLocalizedString(@"Public key (modulus#exponent)", nil), SKServerPublicKeyKey],
        @[NSLocalizedString(@"Client URL (optional)", nil), SKServerClientURLKey],
        @[NSLocalizedString(@"Content URL (optional)", nil), SKServerContentURLKey],
        @[NSLocalizedString(@"Username (optional, for quick login)", nil), @"loginUser"],
        @[NSLocalizedString(@"Password (optional)", nil), @"loginPass"],
    ];
    NSDictionary *savedLogin = existing ? [SKCredentials loginForServerId:existing[SKServerIdKey]] : nil;
    for (NSArray *field in fields) {
        [alert addTextFieldWithConfigurationHandler:^(UITextField *tf) {
          tf.placeholder = field[0];
          id value = shown[field[1]];
          if (!value && [field[1] isEqualToString:SKServerPortKey]) value = @47624;
          if ([field[1] isEqualToString:@"loginUser"]) value = draft ? draft[@"loginUser"] : savedLogin[@"username"];
          if ([field[1] isEqualToString:@"loginPass"]) {
              value = nil;
              tf.secureTextEntry = YES;
              if (savedLogin) tf.placeholder = NSLocalizedString(@"New password (blank keeps it)", nil);
          }
          tf.text = [value isKindOfClass:NSNumber.class] ? [value stringValue] : value;
          tf.autocorrectionType = UITextAutocorrectionTypeNo;
          tf.autocapitalizationType = UITextAutocapitalizationTypeNone;
          tf.keyboardType =
              [field[1] isEqualToString:SKServerPortKey] ? UIKeyboardTypeNumberPad : UIKeyboardTypeDefault;
        }];
    }
    [alert addAction:[UIAlertAction actionWithTitle:NSLocalizedString(@"Cancel", nil)
                                              style:UIAlertActionStyleCancel
                                            handler:nil]];
    if (existing) {
        [alert addAction:[UIAlertAction actionWithTitle:NSLocalizedString(@"Delete", nil)
                                                  style:UIAlertActionStyleDestructive
                                                handler:^(UIAlertAction *action) {
                                                  [SKServers deleteServerWithId:existing[SKServerIdKey]];
                                                  [SKCredentials deleteLoginForServerId:existing[SKServerIdKey]];
                                                  [self showSelectedServer];
                                                }]];
    }
    __weak UIAlertController *weakAlert = alert;
    [alert
        addAction:[UIAlertAction
                      actionWithTitle:NSLocalizedString(@"Save", nil)
                                style:UIAlertActionStyleDefault
                              handler:^(UIAlertAction *action) {
                                NSArray<UITextField *> *tf = weakAlert.textFields;
                                NSCharacterSet *ws = NSCharacterSet.whitespaceAndNewlineCharacterSet;
                                NSDictionary *candidate = @{
                                    SKServerIdKey: existing[SKServerIdKey] ?: [SKServers newServerId],
                                    SKServerNameKey: [tf[0].text stringByTrimmingCharactersInSet:ws] ?: @"",
                                    SKServerHostKey: [tf[1].text stringByTrimmingCharactersInSet:ws] ?: @"",
                                    SKServerPortKey: @([[tf[2].text stringByTrimmingCharactersInSet:ws] integerValue]),
                                    SKServerPublicKeyKey: [tf[3].text stringByTrimmingCharactersInSet:ws] ?: @"",
                                    SKServerClientURLKey: [tf[4].text stringByTrimmingCharactersInSet:ws] ?: @"",
                                    SKServerContentURLKey: [tf[5].text stringByTrimmingCharactersInSet:ws] ?: @"",
                                };
                                NSString *loginUser = [tf[6].text stringByTrimmingCharactersInSet:ws] ?: @"";
                                NSString *typedPass = tf[7].text ?: @"";
                                NSString *loginPass = typedPass.length ? typedPass : (savedLogin[@"password"] ?: @"");
                                // The draft keeps the username across a rejected try; the password is never kept.
                                NSMutableDictionary *draftForRetry = [candidate mutableCopy];
                                draftForRetry[@"loginUser"] = loginUser;
                                SKServerProblem problem = [SKServers validateServer:candidate
                                                                            against:SKServers.servers];
                                BOOL badLogin = (!loginUser.length && typedPass.length) ||
                                                (loginUser.length && !loginPass.length) ||
                                                [[[loginUser stringByAppendingString:typedPass]
                                                     stringByAppendingString:loginPass ?: @""]
                                                    rangeOfCharacterFromSet:NSCharacterSet.newlineCharacterSet]
                                                        .location != NSNotFound ||
                                                loginUser.length > 100 || typedPass.length > 100;
                                if (problem != SKServerProblemNone || badLogin) {
                                    [self presentServerProblem:problem
                                                         retry:^{
                                                           [self presentServerForm:existing draft:draftForRetry];
                                                         }];
                                    return;
                                }
                                [SKServers saveServer:candidate];
                                if (loginUser.length) {
                                    if (![SKCredentials saveUsername:loginUser
                                                            password:loginPass
                                                         forServerId:candidate[SKServerIdKey]]) {
                                        [self showAlertWithTitle:NSLocalizedString(@"Servers", nil)
                                                         message:NSLocalizedString(
                                                                     @"Couldn't save the login on this device.", nil)];
                                    }
                                } else {
                                    [SKCredentials deleteLoginForServerId:candidate[SKServerIdKey]];
                                }
                                // A server you just added or edited is the one you mean to play on.
                                [SKServers selectServerWithId:candidate[SKServerIdKey]];
                                [self showSelectedServer];
                              }]];
    [self presentViewController:alert animated:YES completion:nil];
}

- (void)presentServerProblem:(SKServerProblem)problem retry:(void (^)(void))retry {
    NSString *text = NSLocalizedString(@"Check the server's details.", nil);
    switch (problem) {
        case SKServerProblemName:
            text = NSLocalizedString(@"Enter a name of up to 40 characters.", nil);
            break;
        case SKServerProblemDuplicate:
            text = NSLocalizedString(@"A server with that name already exists.", nil);
            break;
        case SKServerProblemHost:
            text = NSLocalizedString(@"Enter a valid server address.", nil);
            break;
        case SKServerProblemPort:
            text = NSLocalizedString(@"Enter a port from 1 to 65535.", nil);
            break;
        case SKServerProblemKey:
            text = NSLocalizedString(@"The key must look like modulus#exponent, in hex.", nil);
            break;
        case SKServerProblemURL:
            text = NSLocalizedString(@"URLs must start with http:// or https://.", nil);
            break;
        case SKServerProblemNone:
            text = NSLocalizedString(@"Enter both a username and a password, or leave both blank.", nil);
            break;
    }
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:NSLocalizedString(@"Servers", nil)
                                                                   message:text
                                                            preferredStyle:UIAlertControllerStyleAlert];
    [alert addAction:[UIAlertAction actionWithTitle:@"OK"
                                              style:UIAlertActionStyleDefault
                                            handler:^(UIAlertAction *action) { retry(); }]];
    [self presentViewController:alert animated:YES completion:nil];
}

- (void)setButtonsEnabled:(BOOL)enabled {
    // A mod sync can end while the runtime is still unpacking.
    enabled = enabled && self.runtimeReady;
    self.btnLaunch.enabled = enabled;
    // During the splash it is still hidden; its rise ends on this alpha.
    if (!self.splash) self.btnLaunch.alpha = enabled ? 1.0 : 0.4;
    // The launch reads the selected server again after its async prepare, so the choice stays put meanwhile.
    self.serverPick.enabled = enabled;
    self.serverActionButton.enabled = enabled;
    self.modeSegmentedControl.enabled = enabled;
}

- (void)ensureRuntime {
    if ([SKInstaller isInstalled]) {
        NSLog(@"[Launcher] Runtime already installed");
        // Still refresh the jars: a same-commit update leaves the version marker untouched and the game would load the
        // old ones. Launch stays disabled until done: starting the JVM mid-copy would load half a jar.
        dispatch_async(dispatch_get_global_queue(DISPATCH_QUEUE_PRIORITY_DEFAULT, 0), ^{
          [SKInstaller refreshStagedJars];
          dispatch_async(dispatch_get_main_queue(), ^{
            self.runtimeReady = YES;
            [self setButtonsEnabled:!self.modSyncRunning];
          });
        });
        return;
    }

    [self.spinner startAnimating];
    self.setupStatus.text = NSLocalizedString(@"Setting up runtime…", nil);

    dispatch_async(dispatch_get_global_queue(DISPATCH_QUEUE_PRIORITY_DEFAULT, 0), ^{
      BOOL ok = [SKInstaller installWithProgress:^(NSString *status) {
        dispatch_async(dispatch_get_main_queue(), ^{ self.setupStatus.text = status; });
      }];
      dispatch_async(dispatch_get_main_queue(), ^{
        [self.spinner stopAnimating];
        if (ok) {
            self.setupStatus.text = @"";
            self.runtimeReady = YES;
            [self setButtonsEnabled:!self.modSyncRunning];
        } else {
            self.setupStatus.text =
                NSLocalizedString(@"Setup failed. Check your internet connection and relaunch.", nil);
            if (!SKInstaller.failedOffline)
                SKReportFailure(@"runtime_install_failed", @"SKInstaller reported failure", nil);
        }
      });
    });
}

- (void)onPlayWeb {
    [self launchGameWithMode:SKLoginModeWeb];
}

- (void)onPlaySteam {
    [self launchGameWithMode:SKLoginModeSteam];
}

- (void)launchGameWithMode:(SKLoginMode)mode {
    GameViewController *gameVC = [[GameViewController alloc] init];
    gameVC.loginMode = mode;
    // No stored sign-in: the QR code is shown in portrait, before the screen turns landscape.
    gameVC.signInInPortrait =
        mode == SKLoginModeSteam && ![NSFileManager.defaultManager fileExistsAtPath:[SKInstaller credFilePath]];
    // A private server's saved login, if it has one; the game withholds it unless it is set up for that server.
    NSDictionary *server = SKServers.selectedServer;
    if (mode == SKLoginModeWeb && server) {
        NSDictionary *login = [SKCredentials loginForServerId:server[SKServerIdKey]];
        gameVC.webUser = login[@"username"];
        gameVC.webPass = login[@"password"];
        gameVC.loginHost = [SKServers connectionPropertiesForServer:server][@"server_host"];
    }
    gameVC.modalPresentationStyle = UIModalPresentationFullScreen;
    [self presentViewController:gameVC animated:YES completion:nil];
}

- (UIStatusBarStyle)preferredStatusBarStyle {
    return UIStatusBarStyleLightContent;
}

- (BOOL)prefersStatusBarHidden {
    return NO;
}

/** Both servers' counts are scaled by kPlayerEstimateMult for standalone installs and summed, as KnightLauncher does.
 */
- (void)fetchPlayerCount {
    static const int kAppIdLive = 99900;
    static const int kAppIdPreview = 99920;

    static NSString *const kServiceURL = @"http://flamingo.knightlauncher.com:6060/player-count/history/?tz=UTC";
    __weak typeof(self) weakSelf = self;
    [[NSURLSession.sharedSession
          dataTaskWithURL:[NSURL URLWithString:kServiceURL]
        completionHandler:^(NSData *data, NSURLResponse *response, NSError *error) {
          NSDictionary *json = data ? [NSJSONSerialization JSONObjectWithData:data options:0 error:nil] : nil;
          NSNumber *count = [json isKindOfClass:NSDictionary.class] ? json[@"playerCount"] : nil;
          NSInteger service = [count isKindOfClass:NSNumber.class] ? count.integerValue : -1;
          dispatch_async(dispatch_get_main_queue(), ^{
            typeof(self) self = weakSelf;
            if (!self) return;
            if (service > 0) {
                self.servicePlayers = service;
                [self showPlayerCount];
            } else {
                [self fetchSteamPlayerCount];
            }
          });
        }] resume];
}

- (void)fetchSteamPlayerCount {
    static const int kAppIdLive = 99900;
    static const int kAppIdPreview = 99920;

    dispatch_group_t group = dispatch_group_create();
    __block NSInteger live = -1, preview = -1;

    for (int i = 0; i < 2; i++) {
        BOOL isLive = (i == 0);
        NSString *urlString = [NSString stringWithFormat:@"https://api.steampowered.com/ISteamUserStats/"
                                                         @"GetNumberOfCurrentPlayers/v1/?appid=%d",
                                                         isLive ? kAppIdLive : kAppIdPreview];
        dispatch_group_enter(group);
        [[NSURLSession.sharedSession dataTaskWithURL:[NSURL URLWithString:urlString]
                                   completionHandler:^(NSData *data, NSURLResponse *response, NSError *error) {
                                     if (!error && data) {
                                         NSDictionary *json = [NSJSONSerialization JSONObjectWithData:data
                                                                                              options:0
                                                                                                error:nil];
                                         NSDictionary *resp = json[@"response"];
                                         if ([resp isKindOfClass:NSDictionary.class] && resp[@"player_count"]) {
                                             NSInteger count = [resp[@"player_count"] integerValue];
                                             if (isLive)
                                                 live = count;
                                             else
                                                 preview = count;
                                         }
                                     }
                                     dispatch_group_leave(group);
                                   }] resume];
    }

    __weak typeof(self) weakSelf = self;
    dispatch_group_notify(group, dispatch_get_main_queue(), ^{
      typeof(self) self = weakSelf;
      if (!self) return;
      // Give up only when neither server answered; a dead preview leg must not hide the live number.
      if (live < 0 && preview < 0) return;

      self.liveSteamPlayers = MAX(live, 0);
      self.previewSteamPlayers = MAX(preview, 0);
      [self showPlayerCount];
    });
}

- (void)showPlayerCount {
    NSString *countText = [self playerCountText];
    if (countText && !SKServers.selectedServer) {
        self.subtitleLabel.text = countText;
        // Once: this runs on every refresh, and stacked recognizers would fire together.
        if (!self.subtitleLabel.userInteractionEnabled) {
            self.subtitleLabel.userInteractionEnabled = YES;
            [self.subtitleLabel
                addGestureRecognizer:[[UITapGestureRecognizer alloc] initWithTarget:self
                                                                             action:@selector(onPlayerCountTapped)]];
        }
    }
}

- (void)onPlayerCountTapped {
    if (SKServers.selectedServer || self.servicePlayers > 0) return;
    NSInteger live = (NSInteger)roundf(self.liveSteamPlayers * 1.4f);
    NSInteger preview = (NSInteger)roundf(self.previewSteamPlayers * 1.4f);
    [self showAlertWithTitle:NSLocalizedString(@"Players online", nil)
                     message:[NSString stringWithFormat:NSLocalizedString(
                                                            @"This is an approximation based on the players "
                                                            @"currently online through Steam, increased by 1.4x "
                                                            @"to account for standalone players as well.\n\n"
                                                            @"Live server: %ld on Steam, %ld estimated\n"
                                                            @"Preview server: %ld on Steam, %ld estimated",
                                                            nil),
                                                        (long)self.liveSteamPlayers, (long)live,
                                                        (long)self.previewSteamPlayers, (long)preview]];
}


- (UIAlertController *)createProgressAlertWithTitle:(NSString *)title {
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:title
                                                                   message:NSLocalizedString(@"Preparing…", nil)
                                                            preferredStyle:UIAlertControllerStyleAlert];

    UIProgressView *progressView = [[UIProgressView alloc] initWithProgressViewStyle:UIProgressViewStyleDefault];
    progressView.translatesAutoresizingMaskIntoConstraints = NO;
    progressView.progressTintColor = [UIColor colorWithRed:171.0 / 255.0
                                                     green:74.0 / 255.0
                                                      blue:129.0 / 255.0
                                                     alpha:1.0];
    progressView.tag = 999;
    [alert.view addSubview:progressView];

    [NSLayoutConstraint activateConstraints:@[
        [progressView.leadingAnchor constraintEqualToAnchor:alert.view.leadingAnchor constant:20],
        [progressView.trailingAnchor constraintEqualToAnchor:alert.view.trailingAnchor constant:-20],
        [progressView.bottomAnchor constraintEqualToAnchor:alert.view.bottomAnchor constant:-20]
    ]];

    [alert.view.heightAnchor constraintEqualToConstant:120].active = YES;
    return alert;
}

- (void)dismissProgressAlert:(UIAlertController *)alert completion:(void (^)(void))completion {
    // UIKit drops a dismissal that arrives while the alert is still animating in, and never calls the completion.
    if (alert.beingPresented) {
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.1 * NSEC_PER_SEC)), dispatch_get_main_queue(),
                       ^{ [self dismissProgressAlert:alert completion:completion]; });
        return;
    }
    [alert dismissViewControllerAnimated:YES completion:completion];
}

- (void)updateProgressAlert:(UIAlertController *)alert progress:(float)progress message:(NSString *)message {
    alert.message = message;
    UIProgressView *progressView = [alert.view viewWithTag:999];
    if ([progressView isKindOfClass:[UIProgressView class]]) {
        progressView.progress = progress;
    }
}

- (void)onMods {
    if (self.sidebarOpen) [self toggleSidebar];
    SKModsViewController *mods = [[SKModsViewController alloc] init];
    mods.modalPresentationStyle = UIModalPresentationFullScreen;
    [self presentViewController:mods animated:YES completion:nil];
}

static NSString *const kSilverweaveClass = @"com.lucasluqui.silverweave.SilverweaveTool";

/// Silverweave from SKradle's editors pack: the pack is fetched and kept up to date, then opened over the game's libraries.
- (void)onSilverweave {
    if (self.sidebarOpen) [self toggleSidebar];
    if (![NSFileManager.defaultManager fileExistsAtPath:SKEditorsPack.gameJarPath]) {
        [self showSilverweaveMessage:nil
                                body:NSLocalizedString(@"Launch the game once first: Silverweave uses its files.", nil)];
        return;
    }
    if (!self.runtimeReady) {
        [self showSilverweaveMessage:nil body:NSLocalizedString(@"Setting up runtime…", nil)];
        return;
    }
    UIAlertController *progress = [UIAlertController alertControllerWithTitle:NSLocalizedString(@"Checking Silverweave…", nil)
                                                                      message:nil
                                                               preferredStyle:UIAlertControllerStyleAlert];
    __weak typeof(self) weakSelf = self;
    [self presentViewController:progress animated:YES completion:nil];
    [SKEditorsPack fetchManifest:^(SKEditorsManifest *fetched, NSError *error) {
      dispatch_async(dispatch_get_main_queue(), ^{
        SKEditorsManifest *installed = SKEditorsPack.installedManifest;
        // Offline is fine when a pack is already there.
        SKEditorsManifest *manifest = fetched ?: installed;
        if (!manifest) {
            [progress dismissViewControllerAnimated:YES
                                         completion:^{
                                           [weakSelf showSilverweaveMessage:nil body:[NSString stringWithFormat:NSLocalizedString(@"Silverweave could not start: %@", nil), error.localizedDescription]];
                                         }];
            return;
        }
        if (installed && [installed.jarSha256 isEqualToString:manifest.jarSha256]) {
            [weakSelf checkSilverweaveGame:manifest progress:progress];
            return;
        }
        progress.title = [NSString stringWithFormat:NSLocalizedString(@"Downloading Silverweave… %d%%", nil), 0];
        [SKEditorsPack download:manifest
            progress:^(int percent) {
              dispatch_async(dispatch_get_main_queue(), ^{
                progress.title = [NSString stringWithFormat:NSLocalizedString(@"Downloading Silverweave… %d%%", nil), percent];
              });
            }
            completion:^(NSError *downloadError) {
              dispatch_async(dispatch_get_main_queue(), ^{
                if (downloadError) {
                    [progress dismissViewControllerAnimated:YES
                                                 completion:^{
                                                   [weakSelf showSilverweaveMessage:nil body:[NSString stringWithFormat:NSLocalizedString(@"Silverweave could not start: %@", nil), downloadError.localizedDescription]];
                                                 }];
                    return;
                }
                [weakSelf checkSilverweaveGame:manifest progress:progress];
              });
            }];
      });
    }];
}

/// The pack is compiled against one game version; a different one may fail in odd ways, so the player decides.
- (void)checkSilverweaveGame:(SKEditorsManifest *)manifest progress:(UIAlertController *)progress {
    __weak typeof(self) weakSelf = self;
    dispatch_async(dispatch_get_global_queue(DISPATCH_QUEUE_PRIORITY_DEFAULT, 0), ^{
      NSString *gameSha = SKEditorsPack.gameCodeSha256;
      dispatch_async(dispatch_get_main_queue(), ^{
        BOOL same = gameSha && [gameSha isEqualToString:manifest.gameCodeSha256];
        [progress dismissViewControllerAnimated:YES
                                     completion:^{
                                       if (same) {
                                           [weakSelf openSilverweave];
                                           return;
                                       }
                                       UIAlertController *ask = [UIAlertController
                                           alertControllerWithTitle:NSLocalizedString(@"Different game version", nil)
                                                            message:NSLocalizedString(@"This Silverweave was built for another version of the game, so parts of it may not work. Open it anyway?", nil)
                                                     preferredStyle:UIAlertControllerStyleAlert];
                                       [ask addAction:[UIAlertAction actionWithTitle:NSLocalizedString(@"Cancel", nil)
                                                                               style:UIAlertActionStyleCancel
                                                                             handler:nil]];
                                       [ask addAction:[UIAlertAction actionWithTitle:NSLocalizedString(@"Open anyway", nil)
                                                                               style:UIAlertActionStyleDefault
                                                                             handler:^(UIAlertAction *action) { [weakSelf openSilverweave]; }]];
                                       [weakSelf presentViewController:ask animated:YES completion:nil];
                                     }];
      });
    });
}

- (void)openSilverweave {
    GameViewController *gameVC = [[GameViewController alloc] init];
    gameVC.loginMode = SKLoginModeWeb;
    gameVC.editorClass = kSilverweaveClass;
    gameVC.modalPresentationStyle = UIModalPresentationFullScreen;
    [self presentViewController:gameVC animated:YES completion:nil];
}

- (void)showSilverweaveMessage:(NSString *)title body:(NSString *)body {
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:title ?: NSLocalizedString(@"Silverweave", nil)
                                                                   message:body
                                                            preferredStyle:UIAlertControllerStyleAlert];
    [alert addAction:[UIAlertAction actionWithTitle:NSLocalizedString(@"OK", nil) style:UIAlertActionStyleDefault handler:nil]];
    [self presentViewController:alert animated:YES completion:nil];
}

/// When the mods folder or the game changed (SKModSync.h); quiet when it works, a progress alert while it runs.
- (void)syncModsIfNeeded {
    if (self.modSyncRunning || self.presentedViewController || !self.view.window) return;
    SKModManager *manager = SKModManager.sharedManager;
    SKModSyncAction action = manager.pendingSyncAction;
    NSString *key = manager.syncKey;
    if (action == SKModSyncNone || [key isEqualToString:self.modSyncFailedKey]) return;

    self.modSyncRunning = YES;
    [self setButtonsEnabled:NO];
    BOOL apply = (action == SKModSyncApply);
    UIAlertController *alert =
        [self createProgressAlertWithTitle:apply ? NSLocalizedString(@"Applying Mods", nil)
                                                 : NSLocalizedString(@"Resetting Game Files", nil)];
    [self presentViewController:alert animated:YES completion:nil];

    void (^progress)(float, NSString *) = ^(float value, NSString *status) {
      dispatch_async(dispatch_get_main_queue(), ^{ [self updateProgressAlert:alert progress:value message:status]; });
    };
    void (^finish)(BOOL, NSArray<NSString *> *, NSError *) =
        ^(BOOL success, NSArray<NSString *> *warnings, NSError *error) {
          dispatch_async(dispatch_get_main_queue(), ^{
            [self dismissProgressAlert:alert
                            completion:^{
                              self.modSyncRunning = NO;
                              [self setButtonsEnabled:YES];
                              if (success) {
                                  if (warnings.count > 0) {
                                      [self showAlertWithTitle:NSLocalizedString(@"Mods applied with warnings", nil)
                                                       message:[warnings componentsJoinedByString:@"\n"]];
                                  }
                                  return;
                              }
                              self.modSyncFailedKey = key;
                              if (!((error.code == 5 || error.code == 8 || error.code == 12) && [error.domain isEqualToString:@"SKModManagerDomain"]))
                                  SKReportFailure(apply ? @"mods_apply_failed" : @"mods_reset_failed",
                                                  error.localizedDescription, nil);
                              [self showAlertWithTitle:apply ? NSLocalizedString(@"Apply Failed", nil)
                                                             : NSLocalizedString(@"Reset Failed", nil)
                                               message:error.localizedDescription];
                            }];
          });
        };
    if (apply) {
        [manager applyModsWithProgress:progress
                            completion:^(BOOL ok, NSString *summary, NSArray *warnings, NSError *error) {
                              finish(ok, warnings, error);
                            }];
    } else {
        [manager removeModsWithProgress:progress
                             completion:^(BOOL ok, NSString *summary, NSError *error) { finish(ok, nil, error); }];
    }
}

- (void)onResetGameFiles {
    if (self.modSyncRunning) return;
    self.modSyncRunning = YES;
    [self setButtonsEnabled:NO];
    UIAlertController *alert = [self createProgressAlertWithTitle:NSLocalizedString(@"Resetting Game Files", nil)];
    [self presentViewController:alert animated:YES completion:nil];

    [[SKModManager sharedManager]
        removeModsWithProgress:^(float progress, NSString *status) {
          dispatch_async(dispatch_get_main_queue(),
                         ^{ [self updateProgressAlert:alert progress:progress message:status]; });
        }
        completion:^(BOOL success, NSString *summary, NSError *error) {
          dispatch_async(dispatch_get_main_queue(), ^{
            [self dismissProgressAlert:alert
                            completion:^{
                              self.modSyncRunning = NO;
                              [self setButtonsEnabled:YES];
                              if (success) {
                                  [self showAlertWithTitle:NSLocalizedString(@"Operation completed successfully.", nil)
                                                   message:summary];
                              } else {
                                  if (!((error.code == 5 || error.code == 8 || error.code == 12) && [error.domain isEqualToString:@"SKModManagerDomain"]))
                                      SKReportFailure(@"mods_reset_failed", error.localizedDescription, nil);
                                  [self showAlertWithTitle:NSLocalizedString(@"Reset Failed", nil)
                                                   message:error.localizedDescription];
                              }
                            }];
          });
        }];
}

- (UIInterfaceOrientationMask)supportedInterfaceOrientations {
    return UIInterfaceOrientationMaskAllButUpsideDown;
}

@end
