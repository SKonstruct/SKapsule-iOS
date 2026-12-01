#import "SKControlsEditorViewController.h"
#import "SKLayoutLibrary.h"
#import "SKTouchControlOverlay.h"
#import "utils.h"

/**
 * The same overlay the game uses, in edit mode over a plain backdrop, so controls can be arranged without booting the JVM.
  * Landscape, because layouts are percentages of the landscape surface; inset as GameViewController does, for the same reason.
 */
@interface SKControlsEditorViewController () <SKTouchControlOverlayDelegate>
@property (nonatomic, strong) SKTouchControlOverlay *overlay;
@property (nonatomic, strong) UIView *backdrop;
@property (nonatomic, strong) UIButton *doneButton;
@property (nonatomic, strong) SKLayoutLibrary *layoutLibrary;
@end

@implementation SKControlsEditorViewController

- (void)viewDidLoad {
    [super viewDidLoad];
    self.view.backgroundColor = UIColor.blackColor;

    self.backdrop = [[UIView alloc] initWithFrame:CGRectZero];
    self.backdrop.backgroundColor = [UIColor colorWithWhite:0.04 alpha:1.0];
    self.backdrop.layer.borderWidth = 1;
    self.backdrop.layer.borderColor = [UIColor colorWithWhite:1.0 alpha:0.2].CGColor;
    self.backdrop.layer.cornerRadius = 4;
    [self.view addSubview:self.backdrop];

    // Only re-insets on "Avoid screen edges"; no GL surface for render scale, which the overlay persists itself.
    self.overlay = [[SKTouchControlOverlay alloc] initWithFrame:CGRectZero];
    self.overlay.delegate = self;
    [self.view addSubview:self.overlay];

    self.layoutLibrary = [[SKLayoutLibrary alloc] initWithPresenter:self overlay:self.overlay];
    __weak typeof(self) weakSelf = self;
    self.overlay.layoutLibraryHandler = ^{ [weakSelf.layoutLibrary show]; };

    self.doneButton = [UIButton buttonWithType:UIButtonTypeSystem];
    [self.doneButton setTitle:NSLocalizedString(@"Done", nil) forState:UIControlStateNormal];
    [self.doneButton setTitleColor:UIColor.whiteColor forState:UIControlStateNormal];
    self.doneButton.titleLabel.font = [UIFont boldSystemFontOfSize:16];
    self.doneButton.backgroundColor = [UIColor colorWithRed:171.0 / 255.0
                                                      green:74.0 / 255.0
                                                       blue:129.0 / 255.0
                                                      alpha:1.0];
    self.doneButton.layer.cornerRadius = 12;
    self.doneButton.contentEdgeInsets = UIEdgeInsetsMake(8, 20, 8, 20);
    self.doneButton.translatesAutoresizingMaskIntoConstraints = NO;
    [self.doneButton addTarget:self
                        action:@selector(onDone)
              forControlEvents:UIControlEventTouchUpInside];
    [self.view addSubview:self.doneButton];

    [NSLayoutConstraint activateConstraints:@[
        [self.doneButton.topAnchor constraintEqualToAnchor:self.view.safeAreaLayoutGuide.topAnchor
                                                  constant:16],
        [self.doneButton.trailingAnchor
            constraintEqualToAnchor:self.view.safeAreaLayoutGuide.trailingAnchor
                           constant:-16],
    ]];
}

- (void)viewDidLayoutSubviews {
    [super viewDidLayoutSubviews];

    // Same rect the game gives the overlay, insets included, or a control parked at an edge lands elsewhere in play.
    BOOL avoidEdges = [[NSUserDefaults.standardUserDefaults objectForKey:@"avoid_screen_edges"]
      boolValue];
    CGRect bounds = self.view.bounds;
    if (avoidEdges) {
        bounds = UIEdgeInsetsInsetRect(bounds, SKGameSafeAreaInsets(self.view));
    }
    self.backdrop.frame = CGRectInset(bounds, 4, 4);
    self.overlay.frame = bounds;

    // After the first layout: the overlay places controls from its bounds, so earlier would arrange them in an empty rect.
    if (!self.overlay.isEditing && !CGRectIsEmpty(bounds)) {
        [self.overlay toggleEditMode];
        if (self.opensSettingsPage) [self.overlay showSettingsPage];
    }
}

- (void)viewDidAppear:(BOOL)animated {
    [super viewDidAppear:animated];
    // iOS does not re-evaluate orientations when a modal is presented: ask for landscape outright (the launcher behind is portrait-only).
    [self setNeedsUpdateOfSupportedInterfaceOrientations];
    UIWindowScene *scene = self.view.window.windowScene;
    if (scene) {
        UIWindowSceneGeometryPreferencesIOS *landscape =
          [[UIWindowSceneGeometryPreferencesIOS alloc]
            initWithInterfaceOrientations:UIInterfaceOrientationMaskLandscape];
        [scene requestGeometryUpdateWithPreferences:landscape errorHandler:nil];
    }
}

- (void)touchOverlay:(SKTouchControlOverlay *)overlay didChangeRenderScale:(CGFloat)renderScale {
}

- (void)touchOverlay:(SKTouchControlOverlay *)overlay didChangeAvoidEdges:(BOOL)avoid {
    [self.view setNeedsLayout];  // viewDidLayoutSubviews insets the overlay from the setting
}

- (void)onDone {
    // Leaving edit mode writes the layout: before the controller goes away, exactly once.
    if (self.overlay.isEditing) {
        [self.overlay toggleEditMode];
    }
    [self dismissViewControllerAnimated:YES completion:nil];
}

- (UIInterfaceOrientationMask)supportedInterfaceOrientations {
    return UIInterfaceOrientationMaskLandscape;
}

- (BOOL)prefersStatusBarHidden {
    return YES;
}

- (BOOL)prefersHomeIndicatorAutoHidden {
    return YES;
}

/// The bottom buttons sit by the home indicator: like the game screen, ask for a second swipe so a tap is not taken as a gesture.
- (UIRectEdge)preferredScreenEdgesDeferringSystemGestures {
    return UIRectEdgeAll;
}

@end
