// mysupermarket_ios/src/menu_ui.mm
#import "menu_ui.h"
#include "il2cpp_bridge.hpp"

@interface KunPassThroughWindow : UIWindow
@property (nonatomic, weak) UIView *pillView;
@property (nonatomic, weak) UIView *panelView;
@end

@implementation KunPassThroughWindow

- (UIView *)hitTest:(CGPoint)point withEvent:(UIEvent *)event {
    if (self.panelView && !self.panelView.hidden) {
        CGPoint inPanel = [self convertPoint:point toView:self.panelView];
        if ([self.panelView pointInside:inPanel withEvent:event]) {
            return [self.panelView hitTest:inPanel withEvent:event];
        }
    }
    if (self.pillView && !self.pillView.hidden) {
        CGPoint inPill = [self convertPoint:point toView:self.pillView];
        if ([self.pillView pointInside:inPill withEvent:event]) {
            return [self.pillView hitTest:inPill withEvent:event];
        }
    }
    return nil;
}

@end

@interface KunMenuController ()
@property (nonatomic, strong) KunPassThroughWindow *overlayWindow;
@property (nonatomic, strong) UIButton *pillButton;
@property (nonatomic, strong) UIView *panelView;
@property (nonatomic, strong) UILabel *statusLabel;
@property (nonatomic, strong) NSTimer *adGuardTimer;
@property (nonatomic, assign) BOOL blockAdsEnabled;
@end

@implementation KunMenuController

+ (instancetype)shared {
    static KunMenuController *inst = nil;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        inst = [[KunMenuController alloc] init];
    });
    return inst;
}

- (UIWindowScene *)activeWindowScene {
    if (@available(iOS 13.0, *)) {
        for (UIScene *scene in [UIApplication sharedApplication].connectedScenes) {
            if ([scene isKindOfClass:[UIWindowScene class]] &&
                scene.activationState == UISceneActivationStateForegroundActive) {
                return (UIWindowScene *)scene;
            }
        }
        for (UIScene *scene in [UIApplication sharedApplication].connectedScenes) {
            if ([scene isKindOfClass:[UIWindowScene class]]) {
                return (UIWindowScene *)scene;
            }
        }
    }
    return nil;
}

- (void)installOverlay {
    if (self.overlayWindow) {
        return;
    }

    CGRect bounds = [UIScreen mainScreen].bounds;
    UIWindowScene *scene = [self activeWindowScene];
    if (@available(iOS 13.0, *)) {
        if (scene) {
            self.overlayWindow = [[KunPassThroughWindow alloc] initWithWindowScene:scene];
            self.overlayWindow.frame = bounds;
        }
    }
    if (!self.overlayWindow) {
        self.overlayWindow = [[KunPassThroughWindow alloc] initWithFrame:bounds];
    }

    self.overlayWindow.windowLevel = UIWindowLevelAlert + 120.0;
    self.overlayWindow.backgroundColor = [UIColor clearColor];
    self.overlayWindow.rootViewController = [[UIViewController alloc] init];
    self.overlayWindow.rootViewController.view.backgroundColor = [UIColor clearColor];
    self.overlayWindow.hidden = NO;

    UIView *root = self.overlayWindow.rootViewController.view;

    self.pillButton = [UIButton buttonWithType:UIButtonTypeSystem];
    self.pillButton.frame = CGRectMake(16.0, 76.0, 68.0, 32.0);
    self.pillButton.backgroundColor = [UIColor colorWithRed:0.06 green:0.09 blue:0.13 alpha:0.90];
    self.pillButton.layer.cornerRadius = 16.0;
    self.pillButton.layer.borderWidth = 1.2;
    self.pillButton.layer.borderColor = [UIColor colorWithRed:0.16 green:0.78 blue:0.65 alpha:1.0].CGColor;
    [self.pillButton setTitle:@"KUN" forState:UIControlStateNormal];
    [self.pillButton setTitleColor:[UIColor colorWithRed:0.35 green:0.96 blue:0.82 alpha:1.0] forState:UIControlStateNormal];
    self.pillButton.titleLabel.font = [UIFont boldSystemFontOfSize:13.0];
    [self.pillButton addTarget:self action:@selector(onToggleMenu) forControlEvents:UIControlEventTouchUpInside];

    UIPanGestureRecognizer *pan = [[UIPanGestureRecognizer alloc] initWithTarget:self action:@selector(onPanPill:)];
    [self.pillButton addGestureRecognizer:pan];
    [root addSubview:self.pillButton];

    CGFloat pw = MIN(316.0, bounds.size.width - 32.0);
    CGFloat ph = 492.0;
    self.panelView = [[UIView alloc] initWithFrame:CGRectMake((bounds.size.width - pw) * 0.5, 96.0, pw, ph)];
    self.panelView.backgroundColor = [UIColor colorWithRed:0.07 green:0.09 blue:0.14 alpha:0.95];
    self.panelView.layer.cornerRadius = 12.0;
    self.panelView.layer.borderWidth = 1.3;
    self.panelView.layer.borderColor = [UIColor colorWithRed:0.16 green:0.78 blue:0.65 alpha:0.95].CGColor;
    self.panelView.hidden = YES;

    UILabel *title = [[UILabel alloc] initWithFrame:CGRectMake(14, 12, pw - 70, 22)];
    title.text = @"KUN — MySupermarket 1.6.3";
    title.textColor = [UIColor colorWithRed:0.38 green:0.96 blue:0.82 alpha:1.0];
    title.font = [UIFont boldSystemFontOfSize:14.0];
    [self.panelView addSubview:title];

    UIButton *closeBtn = [UIButton buttonWithType:UIButtonTypeSystem];
    closeBtn.frame = CGRectMake(pw - 54, 10, 42, 26);
    [closeBtn setTitle:@"Close" forState:UIControlStateNormal];
    [closeBtn setTitleColor:[UIColor colorWithRed:1.0 green:0.42 blue:0.42 alpha:1.0] forState:UIControlStateNormal];
    closeBtn.titleLabel.font = [UIFont boldSystemFontOfSize:12.0];
    [closeBtn addTarget:self action:@selector(onToggleMenu) forControlEvents:UIControlEventTouchUpInside];
    [self.panelView addSubview:closeBtn];

    self.statusLabel = [[UILabel alloc] initWithFrame:CGRectMake(14, 38, pw - 28, 34)];
    self.statusLabel.textColor = [UIColor colorWithWhite:0.85 alpha:1.0];
    self.statusLabel.font = [UIFont fontWithName:@"Menlo" size:10.5] ?: [UIFont systemFontOfSize:10.5];
    self.statusLabel.numberOfLines = 2;
    [self.panelView addSubview:self.statusLabel];

    CGFloat y = 80.0;
    CGFloat halfW = (pw - 36.0) * 0.5;

    [self.panelView addSubview:[self makeButton:@"+10K Cash" frame:CGRectMake(14, y, halfW, 34) action:@selector(onAddMoney10k)]];
    [self.panelView addSubview:[self makeButton:@"+1M Cash" frame:CGRectMake(22 + halfW, y, halfW, 34) action:@selector(onAddMoney1m)]];
    y += 42.0;

    [self.panelView addSubview:[self makeButton:@"+1K Diamond" frame:CGRectMake(14, y, halfW, 34) action:@selector(onAddDia1k)]];
    [self.panelView addSubview:[self makeButton:@"+50K Diamond" frame:CGRectMake(22 + halfW, y, halfW, 34) action:@selector(onAddDia50k)]];
    y += 42.0;

    [self.panelView addSubview:[self makeButton:@"+1 Level" frame:CGRectMake(14, y, halfW, 34) action:@selector(onLevelUp)]];
    [self.panelView addSubview:[self makeButton:@"+1000 EXP" frame:CGRectMake(22 + halfW, y, halfW, 34) action:@selector(onAddExp1k)]];
    y += 42.0;

    [self.panelView addSubview:[self makeButton:@"Open Native GMForm (Dev Menu)" frame:CGRectMake(14, y, pw - 28, 34) action:@selector(onOpenNativeGM)]];
    y += 44.0;

    [self addSwitchRow:@"Skip Forced Ads" y:y defaultOn:YES action:@selector(onToggleBlockAds:)];
    y += 38.0;
    [self addSwitchRow:@"Show GM Button" y:y defaultOn:NO action:@selector(onToggleGM:)];
    y += 38.0;
    [self addSwitchRow:@"Auto Stock" y:y defaultOn:NO action:@selector(onToggleAutoStock:)];
    y += 38.0;
    [self addSwitchRow:@"Use Vehicle" y:y defaultOn:NO action:@selector(onToggleVehicle:)];
    y += 44.0;

    UILabel *spdLbl = [[UILabel alloc] initWithFrame:CGRectMake(14, y, 90, 28)];
    spdLbl.text = @"Game Speed";
    spdLbl.textColor = [UIColor whiteColor];
    spdLbl.font = [UIFont systemFontOfSize:12.5];
    [self.panelView addSubview:spdLbl];

    UISegmentedControl *seg = [[UISegmentedControl alloc] initWithItems:@[@"1x", @"2x", @"3x", @"5x"]];
    seg.frame = CGRectMake(110, y, pw - 124, 28);
    seg.selectedSegmentIndex = 0;
    [seg addTarget:self action:@selector(onSpeedChanged:) forControlEvents:UIControlEventValueChanged];
    [self.panelView addSubview:seg];

    [root addSubview:self.panelView];
    self.overlayWindow.pillView = self.pillButton;
    self.overlayWindow.panelView = self.panelView;

    // Enable forced interstitial skip by default
    self.blockAdsEnabled = YES;
    mysupermarket::Il2CppBridge::shared().set_block_ads(true);
    self.adGuardTimer = [NSTimer scheduledTimerWithTimeInterval:2.5
                                                         target:self
                                                       selector:@selector(onAdGuardTick)
                                                       userInfo:nil
                                                        repeats:YES];

    [self refreshStatus];
}

- (UIButton *)makeButton:(NSString *)title frame:(CGRect)frame action:(SEL)sel {
    UIButton *btn = [UIButton buttonWithType:UIButtonTypeSystem];
    btn.frame = frame;
    btn.backgroundColor = [UIColor colorWithRed:0.10 green:0.32 blue:0.28 alpha:1.0];
    btn.layer.cornerRadius = 6.0;
    btn.layer.borderWidth = 1.0;
    btn.layer.borderColor = [UIColor colorWithRed:0.18 green:0.74 blue:0.62 alpha:0.9].CGColor;
    [btn setTitle:title forState:UIControlStateNormal];
    [btn setTitleColor:[UIColor whiteColor] forState:UIControlStateNormal];
    btn.titleLabel.font = [UIFont boldSystemFontOfSize:12.5];
    [btn addTarget:self action:sel forControlEvents:UIControlEventTouchUpInside];
    return btn;
}

- (void)addSwitchRow:(NSString *)label y:(CGFloat)y defaultOn:(BOOL)defaultOn action:(SEL)sel {
    CGFloat pw = self.panelView.bounds.size.width;
    UILabel *lbl = [[UILabel alloc] initWithFrame:CGRectMake(14, y, pw - 84, 30)];
    lbl.text = label;
    lbl.textColor = [UIColor whiteColor];
    lbl.font = [UIFont systemFontOfSize:13.0];
    [self.panelView addSubview:lbl];

    UISwitch *sw = [[UISwitch alloc] init];
    sw.frame = CGRectMake(pw - 64, y, 51, 31);
    sw.on = defaultOn;
    sw.onTintColor = [UIColor colorWithRed:0.16 green:0.78 blue:0.65 alpha:1.0];
    [sw addTarget:self action:sel forControlEvents:UIControlEventValueChanged];
    [self.panelView addSubview:sw];
}

- (void)refreshStatus {
    auto st = mysupermarket::Il2CppBridge::shared().status();
    self.statusLabel.text = [NSString stringWithFormat:@"Lv:%d Exp:%d Cash:%d Dia:%d\n%s",
                             st.current_level,
                             st.current_exp,
                             st.current_money,
                             st.current_diamond,
                             st.last_message.c_str()];
}

- (void)onAdGuardTick {
    if (self.blockAdsEnabled) {
        mysupermarket::Il2CppBridge::shared().set_block_ads(true, true);
    }
}

- (void)onToggleMenu {
    self.panelView.hidden = !self.panelView.hidden;
    if (!self.panelView.hidden) {
        [self refreshStatus];
    }
}

- (void)onPanPill:(UIPanGestureRecognizer *)pan {
    UIView *root = self.overlayWindow.rootViewController.view;
    CGPoint trans = [pan translationInView:root];
    CGPoint center = self.pillButton.center;
    center.x += trans.x;
    center.y += trans.y;
    self.pillButton.center = center;
    [pan setTranslation:CGPointZero inView:root];
}

- (void)onAddMoney10k {
    mysupermarket::Il2CppBridge::shared().add_money(10000);
    [self refreshStatus];
}

- (void)onAddMoney1m {
    mysupermarket::Il2CppBridge::shared().add_money(1000000);
    [self refreshStatus];
}

- (void)onAddDia1k {
    mysupermarket::Il2CppBridge::shared().add_diamond(1000);
    [self refreshStatus];
}

- (void)onAddDia50k {
    mysupermarket::Il2CppBridge::shared().add_diamond(50000);
    [self refreshStatus];
}

- (void)onLevelUp {
    mysupermarket::Il2CppBridge::shared().level_up();
    [self refreshStatus];
}

- (void)onAddExp1k {
    mysupermarket::Il2CppBridge::shared().add_exp(1000);
    [self refreshStatus];
}

- (void)onOpenNativeGM {
    mysupermarket::Il2CppBridge::shared().open_native_gm();
    self.panelView.hidden = YES;
}

- (void)onToggleBlockAds:(UISwitch *)sw {
    self.blockAdsEnabled = sw.isOn;
    mysupermarket::Il2CppBridge::shared().set_block_ads(sw.isOn);
    [self refreshStatus];
}

- (void)onToggleGM:(UISwitch *)sw {
    mysupermarket::Il2CppBridge::shared().set_gm_open(sw.isOn);
    [self refreshStatus];
}

- (void)onToggleAutoStock:(UISwitch *)sw {
    mysupermarket::Il2CppBridge::shared().set_auto_stock(sw.isOn);
    [self refreshStatus];
}

- (void)onToggleVehicle:(UISwitch *)sw {
    mysupermarket::Il2CppBridge::shared().set_use_vehicle(sw.isOn);
    [self refreshStatus];
}

- (void)onSpeedChanged:(UISegmentedControl *)seg {
    const float scales[] = {1.0f, 2.0f, 3.0f, 5.0f};
    NSInteger idx = seg.selectedSegmentIndex;
    if (idx >= 0 && idx < 4) {
        mysupermarket::Il2CppBridge::shared().set_time_scale(scales[idx]);
        [self refreshStatus];
    }
}

@end
