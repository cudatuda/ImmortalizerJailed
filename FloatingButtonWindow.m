/* 
    Copyright (C) 2025  Serge Alagon

    This program is free software: you can redistribute it and/or modify
    it under the terms of the GNU General Public License as published by
    the Free Software Foundation, either version 3 of the License, or
    (at your option) any later version.

    This program is distributed in the hope that it will be useful,
    but WITHOUT ANY WARRANTY; without even the implied warranty of
    MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the
    GNU General Public License for more details.

    You should have received a copy of the GNU General Public License
    along with this program.  If not, see <https://www.gnu.org/licenses/>. 
*/
#import "FloatingButtonWindow.h"

static const CGFloat kFloatingButtonSize = 50.0;
static const CGFloat kHandleWidth = 15.0;
static const CGFloat kHandleHeight = 50.0;
static const CGFloat kOverlayEdgePadding = 4.0;

@class FloatingButtonWindow;

@interface ImmortalizerOverlayViewController : UIViewController
@property (nonatomic, weak) FloatingButtonWindow *overlayWindow;
@end

@interface FloatingButtonWindow ()
@property (nonatomic, strong) UIButton *floatingButton;
@property (nonatomic, strong) UIView *handleView;
@property (nonatomic, assign) BOOL isImmortalized;
@property (nonatomic, assign) BOOL isDocked;
@property (nonatomic, strong) AVAudioPlayer *audioPlayer;
@property (nonatomic, strong) NSTimer *timer;
@property (nonatomic, strong) NSTimer *dockTimer;
@property (nonatomic, assign) BOOL dockedOnLeft;
@property (nonatomic, assign) CGFloat relativeY;
@property (nonatomic, assign) BOOL isDragging;
@property (nonatomic, assign) CGPoint dragStartCenter;
@property (nonatomic, assign) NSUInteger animationGeneration;
@property (nonatomic, assign) BOOL didShowLaunchToast;
@property (nonatomic, assign) BOOL attachRetryScheduled;
@property (nonatomic, assign) NSInteger attachRetryCount;
@property (nonatomic, assign) CGRect lastSyncedBounds;
@property (nonatomic, assign) UIEdgeInsets lastSafeAreaInsets;
- (void)syncToSceneBounds;
- (void)restoreOverlayPosition;
- (void)handleSceneGeometryChange;
- (void)undockButtonAnimated:(BOOL)animated;
@end

@implementation ImmortalizerOverlayViewController

- (void)viewDidLayoutSubviews {
    [super viewDidLayoutSubviews];
    [self.overlayWindow handleSceneGeometryChange];
}

- (void)viewSafeAreaInsetsDidChange {
    [super viewSafeAreaInsetsDidChange];
    [self.overlayWindow handleSceneGeometryChange];
}

- (void)viewWillTransitionToSize:(CGSize)size withTransitionCoordinator:(id<UIViewControllerTransitionCoordinator>)coordinator {
    [super viewWillTransitionToSize:size withTransitionCoordinator:coordinator];
    FloatingButtonWindow *overlayWindow = self.overlayWindow;
    [coordinator animateAlongsideTransition:^(id<UIViewControllerTransitionCoordinatorContext> context) {
        [overlayWindow syncToSceneBounds];
        [overlayWindow restoreOverlayPosition];
    } completion:^(id<UIViewControllerTransitionCoordinatorContext> context) {
        [overlayWindow syncToSceneBounds];
        [overlayWindow restoreOverlayPosition];
    }];
}

@end

static void vibrateDevice() {
    UIImpactFeedbackGenerator *feedback = [[UIImpactFeedbackGenerator alloc] initWithStyle:UIImpactFeedbackStyleHeavy];
    [feedback prepare];
    [feedback impactOccurred];
}

static BOOL IsOverlayWindow(UIWindow *window) {
    return window && [NSStringFromClass(window.class) isEqualToString:@"FloatingButtonWindow"];
}

static NSArray<UIWindow *> *AllApplicationWindows(void) {
    NSMutableArray<UIWindow *> *windows = [NSMutableArray array];
    NSHashTable<UIWindow *> *seen = [NSHashTable weakObjectsHashTable];

    for (UIScene *scene in UIApplication.sharedApplication.connectedScenes) {
        if (![scene isKindOfClass:[UIWindowScene class]]) {
            continue;
        }
        for (UIWindow *window in ((UIWindowScene *)scene).windows) {
            if (window && ![seen containsObject:window]) {
                [seen addObject:window];
                [windows addObject:window];
            }
        }
    }

    for (UIWindow *window in UIApplication.sharedApplication.windows) {
        if (window && ![seen containsObject:window]) {
            [seen addObject:window];
            [windows addObject:window];
        }
    }

    return windows;
}

@implementation FloatingButtonWindow

+ (instancetype)sharedInstance {
    static FloatingButtonWindow *sharedInstance = nil;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        sharedInstance = [[FloatingButtonWindow alloc] init];
    });
    return sharedInstance;
}

- (instancetype)init {
    self = [super initWithFrame:UIScreen.mainScreen.bounds];
    if (self) {
        self.isImmortalized = [[NSUserDefaults standardUserDefaults] boolForKey:@"immortalized"];
        self.dockedOnLeft = NO;
        self.relativeY = 0.28;
        [self setupWindow];
        [self setupButton];
        [self setupHandle];
        [self registerOverlayObservers];
        [self captureRelativePosition];
    }
    return self;
}

- (void)dealloc {
    [[NSNotificationCenter defaultCenter] removeObserver:self];
}

- (void)registerOverlayObservers {
    NSNotificationCenter *center = [NSNotificationCenter defaultCenter];
    [center addObserver:self selector:@selector(handleSceneLifecycle:) name:UISceneDidActivateNotification object:nil];
    [center addObserver:self selector:@selector(handleSceneLifecycle:) name:UISceneWillEnterForegroundNotification object:nil];
    [center addObserver:self selector:@selector(handleSceneLifecycle:) name:UISceneWillConnectNotification object:nil];
    [center addObserver:self selector:@selector(handleSceneGeometryChange) name:UIDeviceOrientationDidChangeNotification object:nil];
}

- (UIWindowScene *)preferredForegroundScene {
    UIWindowScene *inactiveScene = nil;
    UIWindowScene *fallbackScene = nil;

    for (UIScene *scene in UIApplication.sharedApplication.connectedScenes) {
        if (![scene isKindOfClass:[UIWindowScene class]]) {
            continue;
        }

        UIWindowScene *windowScene = (UIWindowScene *)scene;
        if (windowScene.activationState == UISceneActivationStateForegroundActive) {
            return windowScene;
        }
        if (!inactiveScene && windowScene.activationState == UISceneActivationStateForegroundInactive) {
            inactiveScene = windowScene;
        }
        if (!fallbackScene) {
            fallbackScene = windowScene;
        }
    }

    return inactiveScene ?: fallbackScene;
}

- (BOOL)anotherOverlayExists {
    for (UIWindow *window in AllApplicationWindows()) {
        if (window != self && IsOverlayWindow(window) && !window.hidden) {
            return YES;
        }
    }
    return NO;
}

- (void)hideDuplicateOverlaysIfNeeded {
    NSArray<UIWindow *> *windows = AllApplicationWindows();
    UIWindow *keeper = nil;

    for (UIWindow *window in windows) {
        if (IsOverlayWindow(window) && !window.hidden) {
            keeper = window;
            break;
        }
    }

    if (!keeper) {
        return;
    }

    for (UIWindow *window in windows) {
        if (IsOverlayWindow(window) && window != keeper) {
            window.hidden = YES;
        }
    }

    if (keeper != self) {
        self.hidden = YES;
        [self.dockTimer invalidate];
    }
}

- (BOOL)attachToActiveScene {
    UIWindowScene *scene = [self preferredForegroundScene];
    if (!scene) {
        return NO;
    }

    if (scene.activationState != UISceneActivationStateForegroundActive &&
        scene.activationState != UISceneActivationStateForegroundInactive) {
        return NO;
    }

    for (UIWindow *window in scene.windows) {
        if (window != self && IsOverlayWindow(window) && !window.hidden) {
            self.hidden = YES;
            return NO;
        }
    }

    if (self.windowScene != scene) {
        self.windowScene = scene;
    }

    [self syncToSceneBounds];
    return YES;
}

- (void)scheduleAttachRetry {
    if (self.attachRetryScheduled || self.attachRetryCount >= 20) {
        return;
    }

    self.attachRetryScheduled = YES;
    self.attachRetryCount += 1;
    __weak typeof(self) weakSelf = self;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.25 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        FloatingButtonWindow *strongSelf = weakSelf;
        if (!strongSelf) return;
        strongSelf.attachRetryScheduled = NO;
        [strongSelf showButton];
    });
}

- (CGRect)currentSceneBounds {
    if (self.windowScene) {
        return self.windowScene.coordinateSpace.bounds;
    }
    return UIScreen.mainScreen.bounds;
}

- (void)syncToSceneBounds {
    CGRect bounds = [self currentSceneBounds];
    if (CGRectIsEmpty(bounds)) {
        return;
    }
    if (!CGRectEqualToRect(self.frame, bounds)) {
        self.frame = bounds;
    }
    if (self.rootViewController.view && !CGRectEqualToRect(self.rootViewController.view.frame, self.bounds)) {
        self.rootViewController.view.frame = self.bounds;
    }
}

- (UIEdgeInsets)overlaySafeAreaInsets {
    UIEdgeInsets insets = self.safeAreaInsets;
    if (UIEdgeInsetsEqualToEdgeInsets(insets, UIEdgeInsetsZero) && self.rootViewController.view) {
        insets = self.rootViewController.view.safeAreaInsets;
    }
    return insets;
}

- (CGRect)usableBounds {
    return UIEdgeInsetsInsetRect(self.bounds, [self overlaySafeAreaInsets]);
}

- (CGPoint)clampedButtonCenter:(CGPoint)center {
    CGRect usable = [self usableBounds];
    CGFloat half = kFloatingButtonSize / 2.0;
    CGFloat minX = CGRectGetMinX(usable) + half;
    CGFloat maxX = CGRectGetMaxX(usable) - half;
    CGFloat minY = CGRectGetMinY(usable) + half;
    CGFloat maxY = CGRectGetMaxY(usable) - half;

    if (maxX < minX) {
        minX = maxX = CGRectGetMidX(self.bounds);
    }
    if (maxY < minY) {
        minY = maxY = CGRectGetMidY(self.bounds);
    }

    center.x = MIN(MAX(center.x, minX), maxX);
    center.y = MIN(MAX(center.y, minY), maxY);
    return center;
}

- (void)captureRelativePosition {
    CGRect usable = [self usableBounds];
    CGFloat half = kFloatingButtonSize / 2.0;
    CGFloat minY = CGRectGetMinY(usable) + half;
    CGFloat maxY = CGRectGetMaxY(usable) - half;
    CGFloat currentY = self.isDocked ? self.handleView.center.y : self.floatingButton.center.y;
    CGFloat currentX = self.isDocked ? self.handleView.center.x : self.floatingButton.center.x;

    if (maxY > minY) {
        self.relativeY = MIN(MAX((currentY - minY) / (maxY - minY), 0.0), 1.0);
    }
    self.dockedOnLeft = currentX < CGRectGetMidX(self.bounds);
}

- (CGFloat)resolvedButtonCenterY {
    CGRect usable = [self usableBounds];
    CGFloat half = kFloatingButtonSize / 2.0;
    CGFloat minY = CGRectGetMinY(usable) + half;
    CGFloat maxY = CGRectGetMaxY(usable) - half;
    if (maxY < minY) {
        return CGRectGetMidY(self.bounds);
    }
    return minY + (self.relativeY * (maxY - minY));
}

- (CGPoint)snappedButtonCenter {
    CGRect usable = [self usableBounds];
    CGFloat half = kFloatingButtonSize / 2.0;
    CGFloat y = [self resolvedButtonCenterY];
    CGFloat x = self.dockedOnLeft ? (CGRectGetMinX(usable) + half) : (CGRectGetMaxX(usable) - half);
    return [self clampedButtonCenter:CGPointMake(x, y)];
}

- (void)layoutHandleForCurrentButton {
    UIEdgeInsets insets = [self overlaySafeAreaInsets];
    CGFloat handleX = self.dockedOnLeft ? insets.left : (CGRectGetWidth(self.bounds) - insets.right - kHandleWidth);
    CGFloat handleY = self.floatingButton.center.y - (kHandleHeight / 2.0);
    CGFloat minY = insets.top + kOverlayEdgePadding;
    CGFloat maxY = CGRectGetHeight(self.bounds) - insets.bottom - kHandleHeight - kOverlayEdgePadding;
    if (maxY < minY) {
        handleY = (CGRectGetHeight(self.bounds) - kHandleHeight) / 2.0;
    } else {
        handleY = MIN(MAX(handleY, minY), maxY);
    }
    self.handleView.frame = CGRectMake(handleX, handleY, kHandleWidth, kHandleHeight);
}

- (void)restoreOverlayPosition {
    if (self.isDragging) {
        self.floatingButton.center = [self clampedButtonCenter:self.floatingButton.center];
        [self layoutHandleForCurrentButton];
        return;
    }

    CGPoint snapped = [self snappedButtonCenter];
    self.floatingButton.center = snapped;
    [self layoutHandleForCurrentButton];

    if (self.isDocked) {
        self.floatingButton.hidden = YES;
        self.floatingButton.alpha = 0;
        self.handleView.hidden = NO;
        self.handleView.alpha = 1;
    } else {
        self.floatingButton.hidden = NO;
        self.floatingButton.alpha = 1;
        self.floatingButton.transform = CGAffineTransformIdentity;
        self.handleView.hidden = YES;
        self.handleView.alpha = 0;
    }
}

- (BOOL)sceneGeometryDidChange {
    CGRect bounds = [self currentSceneBounds];
    UIEdgeInsets insets = [self overlaySafeAreaInsets];
    BOOL boundsChanged = !CGRectEqualToRect(self.lastSyncedBounds, bounds) || !CGRectEqualToRect(self.frame, bounds);
    BOOL insetsChanged = !UIEdgeInsetsEqualToEdgeInsets(self.lastSafeAreaInsets, insets);
    return boundsChanged || insetsChanged;
}

- (void)handleSceneGeometryChange {
    BOOL geometryChanged = [self sceneGeometryDidChange];
    [self syncToSceneBounds];
    self.lastSyncedBounds = self.bounds;
    self.lastSafeAreaInsets = [self overlaySafeAreaInsets];

    if (self.hidden) {
        return;
    }

    if (geometryChanged && !self.isDragging) {
        [self cancelOverlayAnimations];
        [self restoreOverlayPosition];
    } else if (self.isDragging) {
        self.floatingButton.center = [self clampedButtonCenter:self.floatingButton.center];
        [self layoutHandleForCurrentButton];
    }

    if (geometryChanged) {
        for (UIView *subview in self.rootViewController.view.subviews) {
            if ([NSStringFromClass(subview.class) isEqualToString:@"CustomToastView"]) {
                [subview setNeedsLayout];
                [subview invalidateIntrinsicContentSize];
            }
        }
    }
}

- (void)handleSceneLifecycle:(NSNotification *)notification {
    if (!self.hidden || self.attachRetryCount < 20) {
        [self showButton];
    }
}

- (void)layoutSubviews {
    [super layoutSubviews];
    [self handleSceneGeometryChange];
}

- (void)setupWindow {
    ImmortalizerOverlayViewController *rootViewController = [[ImmortalizerOverlayViewController alloc] init];
    rootViewController.overlayWindow = self;
    rootViewController.view.backgroundColor = [UIColor clearColor];

    self.windowLevel = UIWindowLevelAlert + 1;
    self.userInteractionEnabled = YES;
    self.backgroundColor = [UIColor clearColor];
    self.rootViewController = rootViewController;
    self.hidden = YES;

    [self attachToActiveScene];
}

- (void)setupButton {
    _floatingButton = [UIButton buttonWithType:UIButtonTypeCustom];
    _floatingButton.frame = CGRectMake(0, 0, kFloatingButtonSize, kFloatingButtonSize);
    _floatingButton.backgroundColor = [UIColor colorWithRed:0.125 green:0.125 blue:0.125 alpha:1.0];
    [self updateButtonColor];
    _floatingButton.layer.cornerRadius = kFloatingButtonSize / 2.0;
    _floatingButton.layer.masksToBounds = YES;

    UIImage *icon = [UIImage systemImageNamed:@"hourglass.tophalf.fill"];
    [_floatingButton setImage:icon forState:UIControlStateNormal];
    
    UIPanGestureRecognizer *pan = [[UIPanGestureRecognizer alloc] initWithTarget:self action:@selector(handlePan:)];
    [_floatingButton addGestureRecognizer:pan];
    
    [_floatingButton addTarget:self action:@selector(buttonTapped) forControlEvents:UIControlEventTouchUpInside];
    
    [self.rootViewController.view addSubview:_floatingButton];
    [self restoreOverlayPosition];
}

- (void)setupHandle {
    _handleView = [[UIView alloc] initWithFrame:CGRectMake(0, 0, kHandleWidth, kHandleHeight)];
    _handleView.backgroundColor = [UIColor colorWithWhite:0.2 alpha:0.7];
    _handleView.layer.cornerRadius = 6;
    _handleView.layer.masksToBounds = YES;
    _handleView.alpha = 0;
    _handleView.hidden = YES;  

    UIView *line = [[UIView alloc] initWithFrame:CGRectMake((_handleView.frame.size.width - 2)/2, 
                                                          (_handleView.frame.size.height - 30)/2, 
                                                          3, 30)];
    line.backgroundColor = [UIColor whiteColor];
    line.layer.cornerRadius = 1;
    line.autoresizingMask = UIViewAutoresizingFlexibleTopMargin | UIViewAutoresizingFlexibleBottomMargin;
    [_handleView addSubview:line];

    UIPanGestureRecognizer *handlePan = [[UIPanGestureRecognizer alloc] initWithTarget:self action:@selector(handleHandlePan:)];
    [_handleView addGestureRecognizer:handlePan];
    
    UITapGestureRecognizer *tap = [[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(undockButton)];
    [_handleView addGestureRecognizer:tap];

    [self.rootViewController.view addSubview:_handleView];
}

- (void)cancelOverlayAnimations {
    self.animationGeneration += 1;
    [self.floatingButton.layer removeAllAnimations];
    [self.handleView.layer removeAllAnimations];
}

- (void)applyDragTranslation:(CGPoint)translation {
    CGPoint newCenter = CGPointMake(self.dragStartCenter.x + translation.x,
                                    self.dragStartCenter.y + translation.y);
    self.floatingButton.center = [self clampedButtonCenter:newCenter];
}

- (BOOL)isTerminalPanState:(UIGestureRecognizerState)state {
    return state == UIGestureRecognizerStateEnded ||
           state == UIGestureRecognizerStateCancelled ||
           state == UIGestureRecognizerStateFailed;
}

- (void)finishDrag {
    self.isDragging = NO;
    [self snapButtonToNearestEdge:self.floatingButton];
    [self startDockTimer];
}

- (void)handlePan:(UIPanGestureRecognizer *)gesture {
    CGPoint translation = [gesture translationInView:self];

    if (gesture.state == UIGestureRecognizerStateBegan) {
        [self.dockTimer invalidate];
        [self cancelOverlayAnimations];
        self.floatingButton.hidden = NO;
        self.floatingButton.alpha = 1;
        self.floatingButton.transform = CGAffineTransformIdentity;
        self.isDragging = YES;
        self.dragStartCenter = self.floatingButton.center;
        return;
    }

    if (gesture.state == UIGestureRecognizerStateChanged) {
        [self applyDragTranslation:translation];
        return;
    }

    if ([self isTerminalPanState:gesture.state]) {
        [self applyDragTranslation:translation];
        [self finishDrag];
    }
}

- (void)handleHandlePan:(UIPanGestureRecognizer *)gesture {
    CGPoint translation = [gesture translationInView:self];

    if (gesture.state == UIGestureRecognizerStateBegan) {
        [self.dockTimer invalidate];
        if (self.isDocked) {
            [self undockButtonAnimated:NO];
        }
        self.isDragging = YES;
        self.dragStartCenter = self.floatingButton.center;
        return;
    }

    if (gesture.state == UIGestureRecognizerStateChanged) {
        if (self.isDocked) {
            [self undockButtonAnimated:NO];
            self.dragStartCenter = self.floatingButton.center;
        }
        [self applyDragTranslation:translation];
        return;
    }

    if ([self isTerminalPanState:gesture.state]) {
        [self applyDragTranslation:translation];
        [self finishDrag];
    }
}

- (void)snapButtonToNearestEdge:(UIButton *)button {
    CGPoint currentCenter = button.center;
    self.dockedOnLeft = currentCenter.x < CGRectGetMidX(self.bounds);
    [self captureRelativePosition];

    CGPoint newCenter = [self snappedButtonCenter];
    [UIView animateWithDuration:0.3 animations:^{
        button.center = newCenter;
    } completion:^(BOOL finished) {
        [self captureRelativePosition];
        [self layoutHandleForCurrentButton];
    }];
}

- (void)startDockTimer {
    [self.dockTimer invalidate];
    self.dockTimer = [NSTimer scheduledTimerWithTimeInterval:5.0
                                                    target:self
                                                  selector:@selector(dockButton)
                                                  userInfo:nil
                                                   repeats:NO];
}

- (void)resetDockTimer {
    if (self.isDocked) return;
    [self.dockTimer invalidate];
    [self startDockTimer];
}

- (void)dockButton {
    if (self.isDocked || self.isDragging) return;

    [self cancelOverlayAnimations];
    NSUInteger generation = self.animationGeneration;
    self.isDocked = YES;
    [self captureRelativePosition];
    [self layoutHandleForCurrentButton];
    self.handleView.hidden = NO;
    self.handleView.alpha = 0;
    
    [UIView animateWithDuration:0.3 animations:^{
        self.floatingButton.alpha = 0;
        self.floatingButton.transform = CGAffineTransformMakeScale(0.5, 0.5);
        self.handleView.alpha = 1;
    } completion:^(BOOL finished) {
        if (generation != self.animationGeneration || !self.isDocked) {
            return;
        }
        self.floatingButton.hidden = YES;
        self.floatingButton.transform = CGAffineTransformIdentity;
        self.handleView.hidden = NO;
        self.handleView.alpha = 1;
    }];
}

- (void)undockButton {
    [self undockButtonAnimated:YES];
}

- (void)undockButtonAnimated:(BOOL)animated {
    if (!self.isDocked && !self.floatingButton.hidden) {
        return;
    }

    [self cancelOverlayAnimations];
    NSUInteger generation = self.animationGeneration;
    self.isDocked = NO;
    self.floatingButton.hidden = NO;
    self.floatingButton.center = [self snappedButtonCenter];
    self.handleView.hidden = NO;

    void (^applyUndockedState)(void) = ^{
        self.handleView.alpha = 0;
        self.floatingButton.alpha = 1;
        self.floatingButton.transform = CGAffineTransformIdentity;
    };

    void (^finishUndock)(void) = ^{
        if (generation != self.animationGeneration || self.isDocked) {
            return;
        }
        self.handleView.hidden = YES;
        self.handleView.alpha = 0;
        if (!self.isDragging) {
            [self startDockTimer];
        }
    };

    if (!animated) {
        applyUndockedState();
        finishUndock();
        return;
    }
    
    [UIView animateWithDuration:0.3 animations:applyUndockedState completion:^(BOOL finished) {
        finishUndock();
    }];
}

- (void)showButton {
    [self hideDuplicateOverlaysIfNeeded];
    if ([self anotherOverlayExists]) {
        self.hidden = YES;
        return;
    }

    if (![self attachToActiveScene]) {
        [self scheduleAttachRetry];
        return;
    }

    self.attachRetryCount = 0;
    [self restoreOverlayPosition];
    self.hidden = NO;

    if (!self.didShowLaunchToast) {
        self.didShowLaunchToast = YES;
        [self updateAndShowToast];
    }

    if (!self.isDocked && !self.dockTimer) {
        [self startDockTimer];
    }
}

- (void)hideButton {
    self.hidden = YES;
    [self.dockTimer invalidate];
}


- (UIView *)hitTest:(CGPoint)point withEvent:(UIEvent *)event {
    CGPoint buttonPoint = [self convertPoint:point toView:self.floatingButton];
    if (!self.floatingButton.hidden && [self.floatingButton pointInside:buttonPoint withEvent:event]) {
        return [super hitTest:point withEvent:event];
    }
    
    CGPoint handlePoint = [self convertPoint:point toView:self.handleView];
    if (!self.handleView.hidden && [self.handleView pointInside:handlePoint withEvent:event]) {
        return [super hitTest:point withEvent:event];
    }
    
    return nil;
}

- (void)buttonTapped {
    [self resetDockTimer];
    [self cancelOverlayAnimations];
    self.floatingButton.transform = CGAffineTransformIdentity;

    [UIView animateWithDuration:0.1 animations:^{
        self.floatingButton.transform = CGAffineTransformMakeScale(1.2, 1.2);
        vibrateDevice();
    } completion:^(BOOL finished) {
        [UIView animateWithDuration:0.1 animations:^{
            self.floatingButton.transform = CGAffineTransformIdentity;
        }];
        [[NSUserDefaults standardUserDefaults] setBool:!self.isImmortalized forKey:@"immortalized"];
        self.isImmortalized = !self.isImmortalized;
        notify_post("com.sergy.immortalizerjailed.updateprefs");
        [self updateButtonColor];
        [self updateAndShowToast];
        [self resetDockTimer];
    }];
}

- (void)updateAndShowToast {
    NSString *subtitle = @"";
    NSString *icon = @"";
    NSString *appName = [[NSBundle mainBundle] objectForInfoDictionaryKey:@"CFBundleName"];

    if (self.isImmortalized) {
        subtitle = @"Immortalized";
        icon = @"hourglass.bottomhalf.fill";
        [self startTimer];
    } else {
        subtitle = @"At Rest";
        icon = @"arrow.uturn.left.circle.fill";
        [self stopTimer];
    }

    CustomToastView *toastView = [[CustomToastView alloc] initWithTitle:appName subtitle:subtitle 
                                    icon:[UIImage systemImageNamed:icon] autoHide:3.0];

    [toastView presentToastInViewController:self.rootViewController];
}

- (void)updateButtonColor {
    if (self.isImmortalized) {
        self.floatingButton.tintColor = [UIColor systemBlueColor];
    } else {
        self.floatingButton.tintColor = [UIColor systemRedColor];
    }
}

/* dirty trick to stop apps from being killed, don't judge me */
/* you may wonder why tf i need a timer that keeps calling the play method. */
/* well, there are apps that may play audio, and sometimes it can interfere with the playback of this white noise audio were playing here */
/* removed setActive = NO for AVAudioSession so it will never interfere with apps that plays audio */
/* ^^ this solves the hiccups / freezing of some apps */
/* i said i'll add other options for keeping the apps running, but meh, laziness is still sky high */

- (void)startTimer {
    [self.timer invalidate];
    
    self.timer = [NSTimer scheduledTimerWithTimeInterval:1.0
                                                  target:self
                                                selector:@selector(timerFired)
                                                userInfo:nil
                                                 repeats:YES];
}

- (void)stopTimer {
    [self stopPlayingSilentAudio];
    [self.timer invalidate];
    self.timer = nil;
}

- (void)timerFired {
    [self startPlayingSilentAudio];
}

- (void)startPlayingSilentAudio {
    [[AVAudioSession sharedInstance] setCategory:AVAudioSessionCategoryPlayback withOptions:AVAudioSessionCategoryOptionMixWithOthers error:nil];
    [[AVAudioSession sharedInstance] setActive:YES error:nil];

    NSData *audioData = [[NSData alloc] initWithBase64EncodedString:kBase64Audio options:NSDataBase64DecodingIgnoreUnknownCharacters];

    self.audioPlayer = [[AVAudioPlayer alloc] initWithData:audioData error:nil];
    self.audioPlayer.volume = 0.0; /* no sound should be made */
    [self.audioPlayer prepareToPlay];
    self.audioPlayer.numberOfLoops = -1;
    [self.audioPlayer play];
}

- (void)stopPlayingSilentAudio {
    [self.audioPlayer stop];
}

@end
