#include "TouchControlVisibility.h"
// Virtual gamepad (Nintendo button positions) + physical controllers (GameController). Both are merged and handed to the host through dm_input_set (hle_hid.c, bit layout in dm_input.h).
//   2D/3D button switches modes and names the active mode. A separate gamepad button hides/restores the touch controls.
//   Connecting a physical controller hides touch controls automatically; the gamepad button remains visible and glows by controller type.
//   Touch size, position and face-button mapping are configurable in the launcher before play.
#import <UIKit/UIKit.h>
#import <GameController/GameController.h>
#import <CoreMotion/CoreMotion.h>
#import <CoreText/CoreText.h>
#include <pthread.h>
#include "dm.h"
#include "dm_input.h"
#include "front.h"
#include "game_profile.h"
#include "haptics_apple.h"

enum { B_A = 0, B_B, B_X, B_Y, B_LS, B_RS, B_L, B_R, B_ZL, B_ZR, B_PLUS, B_MINUS, B_LEFT, B_UP, B_RIGHT, B_DOWN, B_N };
enum { C_NONE = 0, C_STICK, C_DPAD, C_FACE, C_BTN, C_SWAP, C_PAD_TOGGLE, C_EDIT, C_GAME };   // which control a touch holds; C_GAME: none, the touch goes to the game's touch screen (finger slot << 8)

static pthread_mutex_t g_mu = PTHREAD_MUTEX_INITIALIZER;
static CGFloat dist(CGPoint a, CGPoint b);
static uint64_t g_touch_btn, g_pad_btn, g_shake_btn;
static int32_t g_touch_lx, g_touch_ly, g_touch_rx, g_touch_ry, g_pad_lx, g_pad_ly, g_pad_rx, g_pad_ry;
static int tilted(int32_t x, int32_t y) { return (int64_t)x * x + (int64_t)y * y > (int64_t)4000 * 4000; }
static void publish(void) {
    pthread_mutex_lock(&g_mu);
    int32_t lx = g_touch_lx, ly = g_touch_ly, rx = g_touch_rx, ry = g_touch_ry;
    if (tilted(g_pad_lx, g_pad_ly)) { lx = g_pad_lx; ly = g_pad_ly; }   // a tilted physical stick wins
    if (tilted(g_pad_rx, g_pad_ry)) { rx = g_pad_rx; ry = g_pad_ry; }
    dm_input_set(g_touch_btn | g_pad_btn | g_shake_btn, lx, ly, rx, ry);
    pthread_mutex_unlock(&g_mu);
}

// ---- Shaking the phone ----
// The accelerometer at 60 Hz (no gyroscope, no permission prompt): gravity is followed by a slow low-pass (about 0.8 s), and a sample whose acceleration beyond it exceeds DM_SHAKE_G
// (1.5 G by default; Documents/env.txt overrides) is a hit. The controller is shaken until 120 ms after the last hit: a flick is one shake (the host finishes it as a whole cycle)
// and shaking on keeps it going. Holding the phone and pressing the screen stays far below the threshold. Each detected shake is logged with its peak
static CMMotionManager *g_motion;
static void motion_start(void) {
    if (g_motion) return;
    g_motion = [CMMotionManager new];
    if (!g_motion.accelerometerAvailable) { LOG("front end: no accelerometer, shaking the phone does nothing"); return; }
    const char *e = getenv("DM_SHAKE_G"); double thr = e && atof(e) > 0 ? atof(e) : 1.5;
    LOG("front end: shaking the phone shakes the controller (threshold %.2f G)", thr);
    g_motion.accelerometerUpdateInterval = 1.0 / 60;
    NSOperationQueue *q = [NSOperationQueue new]; q.maxConcurrentOperationCount = 1;
    __block double gx = 0, gy = 0, gz = 0, last = -1, peak = 0; __block BOOL init = NO;
    [g_motion startAccelerometerUpdatesToQueue:q withHandler:^(CMAccelerometerData *d, NSError *err) {
        (void)err; if (!d) return;
        CMAcceleration a = d.acceleration;
        if (!init) { gx = a.x; gy = a.y; gz = a.z; init = YES; }
        double dx = a.x - gx, dy = a.y - gy, dz = a.z - gz, g = sqrt(dx * dx + dy * dy + dz * dz);
        gx += (a.x - gx) * 0.02; gy += (a.y - gy) * 0.02; gz += (a.z - gz) * 0.02;
        if (g > thr) { if (last < 0) peak = 0; last = d.timestamp; peak = fmax(peak, g); }
        BOOL on = last >= 0 && d.timestamp - last < 0.12;
        if (!on && last >= 0) { LOG("front end: phone shaken (peak %.1f G)", peak); last = -1; }
        uint64_t want = on ? DM_BTN_SHAKE : 0;
        pthread_mutex_lock(&g_mu); BOOL changed = g_shake_btn != want; g_shake_btn = want; pthread_mutex_unlock(&g_mu);
        if (changed) publish();
    }];
}

// ---- Layout constants (in u; x measured from the outer edge, the right half mirrors) ----
static const CGFloat
    K_ZL_X = 44, K_ZL_Y = 40, K_ZL_R = 26,          // ZL / ZR: centre from the outer edge and the top, radius
    K_L_X = 44, K_L_Y = 108, K_L_R = 24,            // L / R: same column as ZL / ZR
    K_DROP_TIP = 1.45,                              // teardrop tip distance from the centre (times the radius)
    K_CORNER_IN = 0.5,                              // how far the bottom-corner controls reach into the side safe-area inset (in landscape there is only the rounded screen corner there; the Dynamic Island is mid-edge)
    K_FACE_X = 81, K_PAD_Y = 82,                    // diamond centre from the outer edge; diamond and stick centre from the bottom (B's lower edge about 5 above it)
    K_FACE_GAP = 38, K_FACE_R = 22,                 // diamond: key distance from the centre, key radius
    K_PILL_DX = 52, K_PILL_Y = 22, K_PILL_W = 50, K_PILL_H = 28,   // select / start buttons: size
    K_SWAP_R = 15,                                  // 2D/3D mode button
    K_STICK_X = 81, K_STICK_R = 77, K_KNOB_R = 30,  // left stick: mirrors the diamond, the ring as large as the whole diamond (key distance + key radius), the knob a little larger than a diamond key
    K_STICK_GRAB = 1.4,                             // how near the ring centre a touch-down grabs a stick (times the ring radius)
    K_FULL = 0.8,                                   // full tilt at this fraction of the ring radius (the knob still travels to the ring edge)
    K_DEAD = 0.1,                                   // stick dead zone (times the ring radius)
    // controls only the 3D layout has
    K_LOW_X = 231, K_LOW_Y = 64,                    // D-pad centre from the outer edge and the bottom (inward of and below the left stick, as on a Pro Controller)
    K_DPAD_R = 48, K_ARM_W = 17, K_ARM_IN = 11,     // D-pad: arm outer edge from the centre, half-width, tip from the centre
    K_DPAD_GRAB = 1.3,                              // D-pad grab radius (times the outer edge)
    K_RSTICK_R = 77,                                // right stick: match the fixed left-stick ring radius
    K_RSWIPE = 1.0 / 3,                             // right stick hit region: right third, around its fixed home
    K_CLICK_X = 102, K_CLICK_R = 17;                // L3 / R3: centre from the outer edge (level with ZL / ZR), radius
static const int k_btns[] = {B_ZL, B_L, B_ZR, B_R, B_MINUS, B_PLUS, B_LS, B_RS};   // keys locked at touch-down (L3 / R3 only in the 3D layout)
static NSString *const k_layout_key = @"DmPadLayout";   // NSUserDefaults: 0 = 2D, 1 = 3D
static NSString *const k_touch_visible_key = @"DmPadTouchVisible";

@interface DmGamepad : UIView
- (UIView *)makeMappingPanel;
- (void)refreshMappingButtons;
- (int)offsetIDForButton:(int)b;
@end
static __weak DmGamepad *g_view;

@implementation DmGamepad {
    NSMapTable<UITouch *, NSNumber *> *_owner;     // touch → control (with the key for C_BTN or the stick for C_STICK, << 8)
    UITouch *_stick[2]; CGPoint _stickNow[2];      // the touch holding each stick and where it is now (0 left, 1 right)
    
    uint64_t _faceBits, _dpadBits, _btnBits;
    NSMapTable<UITouch *, NSNumber *> *_faceOf;    // which keys each touch on the diamond currently holds
    CAShapeLayer *_key[B_N]; CATextLayer *_label[B_N];   // one layer per key
    CAShapeLayer *_ring, *_knob;                   // the left stick (the right one is drawn only by preference)
    CAShapeLayer *_swap, *_padToggle; CATextLayer *_swapLabel; CALayer *_padToggleIcon; BOOL _swapHeld, _padToggleHeld;
    UIImpactFeedbackGenerator *_touchFeedback;       // one short feedback per touch-control press edge
    unsigned _hapticSticks;
    BOOL _stickShown;                              // the left stick was held at the last refresh
    BOOL _full, _tap;                              // the 3D layout / hidden-controls layout is current
    BOOL _controllerConnected, _manualTouchVisible, _controllerAutoHid, _touchVisibleBeforeController; UIColor *_controllerTint; int _faceMap[4];
    CALayer *_controls;                            // holds every control layer: hidden while a physical controller is connected (the view itself stays, for game touches)
    BOOL _showControls, _showRightStick;
    CAShapeLayer *_rightRing, *_rightKnob;
    BOOL _padOff;                                  // a physical controller is connected: every touch goes to the game
    BOOL _gameTouch;                               // "Enable touchscreen input" (DM_TOUCH_INPUT): the game is sent the touch screen at all
    UITouch *_game[16];                            // touches on the game's touch screen by finger slot
    CGFloat _layoutDX[21], _layoutDY[21];          // normalized, per-control positions so edits survive rotation
    BOOL _positionEditing, _mappingEditing, _longPressConsumed;
    UITouch *_editTouch; int _editTarget; CGPoint _editLast;
    UIView *_editBanner, *_mappingPanel;
    UIButton *_mappingButtons[B_N]; int _buttonMap[B_N];
}

static UIColor *k_idle, *k_on, *k_line, *k_ringFill, *k_text, *k_textOn;
static CAShapeLayer *shape(CALayer *parent) {
    CAShapeLayer *l = [CAShapeLayer layer];
    l.fillColor = k_idle.CGColor; l.strokeColor = k_line.CGColor; l.lineWidth = 1.5;
    l.shadowColor = UIColor.blackColor.CGColor; l.shadowOpacity = 0.2; l.shadowRadius = 3; l.shadowOffset = CGSizeMake(0, 1);
    [parent addSublayer:l]; return l;
}
static CATextLayer *label(CALayer *parent, NSString *s) {
    CATextLayer *t = [CATextLayer layer];
    t.string = s; t.alignmentMode = kCAAlignmentCenter; t.foregroundColor = k_text.CGColor; t.contentsScale = UIScreen.mainScreen.scale;
    [parent addSublayer:t]; return t;
}
static BOOL fullOnly(int b) { return b == B_LS || b == B_RS || b >= B_LEFT; }   // keys shown only in the 3D layout

- (instancetype)initWithFrame:(CGRect)f {
    if ((self = [super initWithFrame:f])) {
        self.multipleTouchEnabled = YES; self.opaque = NO; self.backgroundColor = UIColor.clearColor;
        const char *feedback = getenv("DM_TOUCH_HAPTICS");
        if (!feedback || atoi(feedback)) {
            _touchFeedback = [[UIImpactFeedbackGenerator alloc] initWithStyle:UIImpactFeedbackStyleLight];
            [_touchFeedback prepare];
        }
        _owner = [NSMapTable strongToStrongObjectsMapTable]; _faceOf = [NSMapTable strongToStrongObjectsMapTable];
        static dispatch_once_t once;
        dispatch_once(&once, ^{
            // each colour carries its own low opacity instead of lowering the whole view's alpha (that would add an off-screen pass for the full-screen layer)
            k_idle = [UIColor colorWithWhite:1 alpha:0.14]; k_on = [UIColor colorWithWhite:1 alpha:0.45]; k_line = [UIColor colorWithWhite:1 alpha:0.38];
            k_ringFill = [UIColor colorWithWhite:1 alpha:0.06]; k_text = [UIColor colorWithWhite:1 alpha:0.6]; k_textOn = [UIColor colorWithWhite:0 alpha:0.7];
        });
        const char *show = getenv("DM_TOUCH_CONTROLS"), *right = getenv("DM_RIGHT_STICK_VISIBLE");
        NSString *savedShow = [NSUserDefaults.standardUserDefaults stringForKey:@"launcher.DM_TOUCH_CONTROLS"];
        NSString *savedRight = [NSUserDefaults.standardUserDefaults stringForKey:@"launcher.DM_RIGHT_STICK_VISIBLE"];
        _showControls = show ? atoi(show) != 0 : savedShow ? savedShow.boolValue : YES;
        _showRightStick = right ? atoi(right) != 0 : (savedRight ? savedRight.boolValue : YES);
        // "Enable touchscreen input": on unless turned off; the launcher sets the environment variable before the game
        // starts, the saved choice covers an App started without it. Independent of the overlay's own two switches.
        const char *input = getenv("DM_TOUCH_INPUT");
        NSString *savedInput = [NSUserDefaults.standardUserDefaults stringForKey:@"launcher.DM_TOUCH_INPUT"];
        _gameTouch = input ? atoi(input) != 0 : savedInput ? savedInput.boolValue : YES;
        _controls = [CALayer layer]; [self.layer addSublayer:_controls];
        _ring = shape(_controls); _ring.fillColor = k_ringFill.CGColor;
        _knob = shape(_controls);
        _rightRing = shape(_controls); _rightRing.fillColor = k_ringFill.CGColor;
        _rightKnob = shape(_controls);
        CAShapeLayer *in = [CAShapeLayer layer]; in.fillColor = nil; in.strokeColor = k_line.CGColor; in.lineWidth = 1.5;   // inner ring of the knob
        [_knob addSublayer:in];
        static NSString *const names[B_N] = {@"A", @"B", @"X", @"Y", @"L3", @"R3", @"L1", @"R1", @"L2", @"R2", @"START", @"SELECT"};
        for (int b = 0; b < B_N; b++) {
            _key[b] = shape(_controls);
            if (names[b]) _label[b] = label(_key[b], names[b]);   // the D-pad arms carry no label
        }
        for (int i = 0; i < 4; i++) { NSString *key = [NSString stringWithFormat:@"DmPadFaceMap%d", i]; id savedMap = [NSUserDefaults.standardUserDefaults objectForKey:key]; NSInteger v = [NSUserDefaults.standardUserDefaults integerForKey:key]; _faceMap[i] = savedMap && v >= 0 && v < B_N ? (int)v : i; }
        NSArray *storedMap = [[NSUserDefaults.standardUserDefaults stringForKey:@"DmTouchButtonMap"] componentsSeparatedByString:@","];
        for (int i = 0; i < B_N; i++) { NSInteger v = i; if (storedMap.count == B_N) v = [storedMap[i] integerValue]; _buttonMap[i] = (v >= 0 && v < B_N) ? (int)v : i; }
        _swap = shape(_controls); _swapLabel = label(_swap, @"");
        _padToggle = shape(_controls); _padToggle.fillColor = k_idle.CGColor;
        UIImage *padImage = [UIImage systemImageNamed:@"gamecontroller.fill"] ?: [UIImage systemImageNamed:@"gamecontroller"];
        if (padImage) { _padToggleIcon = [CALayer layer]; _padToggleIcon.contents = (__bridge id)padImage.CGImage; _padToggleIcon.contentsGravity = kCAGravityResizeAspect; _padToggleIcon.contentsScale = UIScreen.mainScreen.scale; [_controls addSublayer:_padToggleIcon]; }
        for (int i = 0; i < 21; i++) {
            _layoutDX[i] = [NSUserDefaults.standardUserDefaults doubleForKey:[NSString stringWithFormat:@"DmTouchPos.%d.x", i]];
            _layoutDY[i] = [NSUserDefaults.standardUserDefaults doubleForKey:[NSString stringWithFormat:@"DmTouchPos.%d.y", i]];
        }
        _editBanner = [[UIView alloc] initWithFrame:CGRectZero]; _editBanner.backgroundColor = [UIColor colorWithWhite:0 alpha:0.72]; _editBanner.layer.cornerRadius = 12; _editBanner.hidden = YES;
        UILabel *editTitle = [[UILabel alloc] initWithFrame:CGRectZero]; editTitle.text = @"Drag controls · Done"; editTitle.textColor = UIColor.whiteColor; editTitle.font = [UIFont systemFontOfSize:15 weight:UIFontWeightSemibold];
        UIButton *editDone = [UIButton buttonWithType:UIButtonTypeSystem]; [editDone setTitle:@"Done" forState:UIControlStateNormal]; [editDone setTitleColor:UIColor.whiteColor forState:UIControlStateNormal];
        [editDone addAction:[UIAction actionWithHandler:^(__kindof UIAction *a) { (void)a; [self endPositionEditing]; }] forControlEvents:UIControlEventTouchUpInside];
        UIStackView *editBar = [[UIStackView alloc] initWithArrangedSubviews:@[editTitle, editDone]]; editBar.axis = UILayoutConstraintAxisHorizontal; editBar.alignment = UIStackViewAlignmentCenter; editBar.spacing = 12; editBar.translatesAutoresizingMaskIntoConstraints = NO; [_editBanner addSubview:editBar];
        [NSLayoutConstraint activateConstraints:@[[editBar.leadingAnchor constraintEqualToAnchor:_editBanner.leadingAnchor constant:14], [editBar.trailingAnchor constraintEqualToAnchor:_editBanner.trailingAnchor constant:-14], [editBar.topAnchor constraintEqualToAnchor:_editBanner.topAnchor constant:8], [editBar.bottomAnchor constraintEqualToAnchor:_editBanner.bottomAnchor constant:-8]]];
        [self addSubview:_editBanner];
        _mappingPanel = [self makeMappingPanel]; _mappingPanel.hidden = YES; [self addSubview:_mappingPanel];
        _manualTouchVisible = [NSUserDefaults.standardUserDefaults objectForKey:k_touch_visible_key] ? [NSUserDefaults.standardUserDefaults boolForKey:k_touch_visible_key] : YES;
        NSNumber *saved = [NSUserDefaults.standardUserDefaults objectForKey:k_layout_key];
        int l = saved ? (int)saved.integerValue : DM_GAME_PAD_LAYOUT;
        _full = l == 1; _tap = NO;
        [self applyLayout];
        NSNotificationCenter *nc = NSNotificationCenter.defaultCenter;
        [nc addObserver:self selector:@selector(padsChanged) name:GCControllerDidConnectNotification object:nil];
        [nc addObserver:self selector:@selector(padsChanged) name:GCControllerDidDisconnectNotification object:nil];
        [self padsChanged];
        motion_start();
    }
    return self;
}
- (void)applyLayout {   // show / hide the controls for the current layout
    [CATransaction begin]; [CATransaction setDisableActions:YES];
    BOOL controlsHidden = !_manualTouchVisible && !_positionEditing && !_mappingEditing;
    for (int b = 0; b < B_N; b++) _key[b].hidden = controlsHidden || (!(_positionEditing) && fullOnly(b) && !_full);
    _ring.hidden = _knob.hidden = controlsHidden;
    _rightRing.hidden = _rightKnob.hidden = controlsHidden || (!(_positionEditing) && !dm_touch_right_visible(_showRightStick, _full));
    _swap.hidden = controlsHidden;
    _padToggle.hidden = _padOff; _padToggleIcon.hidden = _padOff;
    _swapLabel.string = _full ? @"3D" : @"2D";
    [CATransaction commit];
}
- (void)nextLayout {   // switch between 2D and 3D; button always names the active layout
    int l = _full ? 0 : 1;
    [self reset]; _full = l == 1; _tap = NO;
    [NSUserDefaults.standardUserDefaults setObject:@(l) forKey:k_layout_key];
    [self applyLayout]; [self setNeedsLayout];
}
- (void)beginPositionEditing {
    _positionEditing = YES; _mappingEditing = NO; [self applyLayout]; [self setNeedsLayout];
    _editBanner.hidden = NO;
}
- (void)endPositionEditing { _positionEditing = NO; _editTouch = nil; _editBanner.hidden = YES; [self applyLayout]; [self setNeedsLayout]; }
- (void)beginMappingEditing {
    _mappingEditing = YES; _positionEditing = NO; [self applyLayout]; _mappingPanel.hidden = NO; [self refreshMappingButtons];
}
- (void)endMappingEditing { _mappingEditing = NO; _mappingPanel.hidden = YES; }
- (void)saveTouchMap {
    NSMutableArray *values = [NSMutableArray arrayWithCapacity:B_N];
    for (int i = 0; i < B_N; i++) [values addObject:[NSString stringWithFormat:@"%d", _buttonMap[i]]];
    [NSUserDefaults.standardUserDefaults setObject:[values componentsJoinedByString:@","] forKey:@"DmTouchButtonMap"];
}
- (void)changeMappingRow:(NSInteger)tag {
    if (tag >= 100 && tag < 104) {
        int pos = (int)(tag - 100); _faceMap[pos] = (_faceMap[pos] + 1) % B_N;
        [NSUserDefaults.standardUserDefaults setInteger:_faceMap[pos] forKey:[NSString stringWithFormat:@"DmPadFaceMap%d", pos]];
    } else if (tag >= 0 && tag < B_N) { _buttonMap[tag] = (_buttonMap[tag] + 1) % B_N; [self saveTouchMap]; }
    [self refreshMappingButtons]; [self refresh];
}
- (UIView *)makeMappingPanel {
    UIView *panel = [[UIView alloc] initWithFrame:CGRectZero]; panel.backgroundColor = [UIColor colorWithWhite:0.04 alpha:0.78]; panel.layer.cornerRadius = 16; panel.layer.borderWidth = 1; panel.layer.borderColor = [UIColor whiteColor].CGColor;
    UILabel *title = [[UILabel alloc] initWithFrame:CGRectZero]; title.text = @"Touch mapping · tap a row to cycle"; title.textColor = UIColor.whiteColor; title.font = [UIFont systemFontOfSize:14 weight:UIFontWeightSemibold]; title.textAlignment = NSTextAlignmentCenter;
    UIButton *done = [UIButton buttonWithType:UIButtonTypeSystem]; [done setTitle:@"Done" forState:UIControlStateNormal]; [done setTitleColor:UIColor.whiteColor forState:UIControlStateNormal]; [done addAction:[UIAction actionWithHandler:^(__kindof UIAction *a) { (void)a; [self endMappingEditing]; }] forControlEvents:UIControlEventTouchUpInside];
    UIScrollView *scroll = [[UIScrollView alloc] initWithFrame:CGRectZero]; UIStackView *rows = [[UIStackView alloc] initWithFrame:CGRectZero]; rows.axis = UILayoutConstraintAxisVertical; rows.spacing = 2; rows.alignment = UIStackViewAlignmentFill;
    rows.translatesAutoresizingMaskIntoConstraints = NO; scroll.translatesAutoresizingMaskIntoConstraints = NO;
    for (int i = 0; i < B_N; i++) { UIButton *button = [UIButton buttonWithType:UIButtonTypeSystem]; button.tag = i < 4 ? 100 + i : i; button.contentHorizontalAlignment = UIControlContentHorizontalAlignmentCenter; button.titleLabel.font = [UIFont systemFontOfSize:14 weight:UIFontWeightMedium]; [button setTitleColor:UIColor.whiteColor forState:UIControlStateNormal]; [button addAction:[UIAction actionWithHandler:^(__kindof UIAction *a) { (void)a; [self changeMappingRow:button.tag]; }] forControlEvents:UIControlEventTouchUpInside]; _mappingButtons[i] = button; [rows addArrangedSubview:button]; }
    [scroll addSubview:rows];
    UIStackView *outer = [[UIStackView alloc] initWithArrangedSubviews:@[title, scroll, done]]; outer.axis = UILayoutConstraintAxisVertical; outer.spacing = 6; outer.translatesAutoresizingMaskIntoConstraints = NO; [panel addSubview:outer];
    [NSLayoutConstraint activateConstraints:@[[outer.leadingAnchor constraintEqualToAnchor:panel.leadingAnchor constant:14], [outer.trailingAnchor constraintEqualToAnchor:panel.trailingAnchor constant:-14], [outer.topAnchor constraintEqualToAnchor:panel.topAnchor constant:12], [outer.bottomAnchor constraintEqualToAnchor:panel.bottomAnchor constant:-12], [scroll.heightAnchor constraintGreaterThanOrEqualToConstant:80], [rows.leadingAnchor constraintEqualToAnchor:scroll.contentLayoutGuide.leadingAnchor], [rows.trailingAnchor constraintEqualToAnchor:scroll.contentLayoutGuide.trailingAnchor], [rows.topAnchor constraintEqualToAnchor:scroll.contentLayoutGuide.topAnchor], [rows.bottomAnchor constraintEqualToAnchor:scroll.contentLayoutGuide.bottomAnchor], [rows.widthAnchor constraintEqualToAnchor:scroll.frameLayoutGuide.widthAnchor]]];
    return panel;
}
- (void)refreshMappingButtons {
    static NSString *const positionNames[] = {@"Right face", @"Bottom face", @"Top face", @"Left face"};
    static NSString *const actionNames[] = {@"A", @"B", @"X", @"Y", @"L3", @"R3", @"L1", @"R1", @"L2", @"R2", @"START", @"SELECT", @"LEFT", @"UP", @"RIGHT", @"DOWN"};
    for (int pos = 0; pos < 4; pos++) [_mappingButtons[pos] setTitle:[NSString stringWithFormat:@"%@  →  %@", positionNames[pos], actionNames[_faceMap[pos]]] forState:UIControlStateNormal];
    for (int b = 4; b < B_N; b++) [_mappingButtons[b] setTitle:[NSString stringWithFormat:@"%@  →  %@", actionNames[b], actionNames[_buttonMap[b]]] forState:UIControlStateNormal];
}
- (int)editTargetAt:(CGPoint)p {
    CGFloat r = self.faceR * 1.6;
    for (int i = 0; i < 4; i++) if (dist(p, [self facePos:i]) <= r) return i;
    for (int i = 0; i < (int)(sizeof k_btns / sizeof *k_btns); i++) { int b = k_btns[i]; if ([self btnAt:p] == b) return [self offsetIDForButton:b]; }
    if (hypot(p.x-self.stickHome.x,p.y-self.stickHome.y) <= [self stickR:0]*1.25) return 4;
    if (hypot(p.x-self.rightStickHome.x,p.y-self.rightStickHome.y) <= [self stickR:1]*1.25) return 5;
    for (int b = B_LEFT; b <= B_DOWN; b++) if (dist(p, [self dpadArmHitCenter:b]) <= self.dpadR * .82) return [self dpadPositionID:b];
    if (hypot(p.x-self.dpadCenter.x,p.y-self.dpadCenter.y) <= self.dpadR * .28) return 6;
    if ([self inSwap:p]) return 15; if ([self inPadToggle:p]) return 16; return -1;
}
- (void)moveEditTarget:(int)i by:(CGPoint)delta {
    if (i < 0 || i >= 21 || self.bounds.size.width <= 0 || self.bounds.size.height <= 0) return;
    _layoutDX[i] += delta.x / self.bounds.size.width; _layoutDY[i] += delta.y / self.bounds.size.height; [self savePosition:i]; [self setNeedsLayout];
}
- (void)toggleTouchControls {
    _manualTouchVisible = !_manualTouchVisible;
    _controllerAutoHid = NO;
    [NSUserDefaults.standardUserDefaults setBool:_manualTouchVisible forKey:k_touch_visible_key];
    [self reset]; [self applyLayout]; [self setNeedsLayout];
}

// ---- Layout (points; computed inside the safe area) ----
- (CGRect)safe { return UIEdgeInsetsInsetRect(self.bounds, self.safeAreaInsets); }
- (CGRect)corner { return self.safe; }
- (BOOL)landscape { return self.bounds.size.width >= self.bounds.size.height; }
- (CGFloat)u {
    CGFloat user = [NSUserDefaults.standardUserDefaults doubleForKey:@"DmPadScale"];
    if (user < 0.7 || user > 1.35) user = 1.0;
    CGFloat shortSide = MIN(self.bounds.size.width, self.bounds.size.height);
    return MIN(shortSide / 430.0, 1.3) * user;
}
- (CGPoint)adjust:(CGPoint)p control:(int)i {
    if (i < 0 || i >= 21) return p;
    p.x += _layoutDX[i] * self.bounds.size.width; p.y += _layoutDY[i] * self.bounds.size.height;
    return p;
}
- (void)savePosition:(int)i {
    if (i < 0 || i >= 21) return;
    NSUserDefaults *d = NSUserDefaults.standardUserDefaults;
    [d setDouble:_layoutDX[i] forKey:[NSString stringWithFormat:@"DmTouchPos.%d.x", i]];
    [d setDouble:_layoutDY[i] forKey:[NSString stringWithFormat:@"DmTouchPos.%d.y", i]];
}
static CGPoint side(CGRect s, int right, CGFloat dx, CGFloat y) { return CGPointMake(right ? CGRectGetMaxX(s) - dx : CGRectGetMinX(s) + dx, y); }
- (CGPoint)faceCenter { CGRect s = self.safe; return CGPointMake(CGRectGetMinX(s) + self.bounds.size.width * .85, CGRectGetMinY(s) + self.bounds.size.height * .73); }
- (CGFloat)faceGap { return K_FACE_GAP * self.u; }
- (CGFloat)faceR { return K_FACE_R * self.u; }
- (CGPoint)facePos:(int)b {
    CGPoint c = self.faceCenter; CGFloat g = self.faceGap; CGPoint p;
    switch (b) { case B_A: p = CGPointMake(c.x + g, c.y); break; case B_B: p = CGPointMake(c.x, c.y + g); break; case B_X: p = CGPointMake(c.x, c.y - g); break; default: p = CGPointMake(c.x - g, c.y); break; }
    return [self adjust:p control:b];
}
- (CGPoint)stickHome { CGPoint p = CGPointMake(self.bounds.size.width * (self.landscape ? .34 : .25), self.bounds.size.height * .82); return [self adjust:p control:4]; }
- (CGPoint)rightStickHome { CGPoint p = CGPointMake(self.bounds.size.width * (self.landscape ? .67 : .75), self.bounds.size.height * .82); return [self adjust:p control:5]; }
- (CGPoint)stickCentre:(int)i { return i ? self.rightStickHome : self.stickHome; }
- (CGFloat)stickR:(int)i { return K_STICK_R * self.u; }
- (BOOL)inRightArea:(CGPoint)p { return hypot(p.x - self.rightStickHome.x, p.y - self.rightStickHome.y) <= [self stickR:1] * K_STICK_GRAB; }
- (CGPoint)dpadCenter { CGPoint p = CGPointMake(self.bounds.size.width * (self.landscape ? .16 : .14), self.bounds.size.height * .73); return [self adjust:p control:6]; }
- (CGFloat)dpadR { return K_DPAD_R * self.u; }
- (int)dpadPositionID:(int)b { return b == B_UP ? 17 : b == B_RIGHT ? 18 : b == B_DOWN ? 19 : 20; }
- (CGPoint)dpadArmOrigin:(int)b {
    CGPoint c = self.dpadCenter; CGFloat gap = 6 * self.u;
    if (b == B_UP) c.y -= gap; else if (b == B_RIGHT) c.x += gap; else if (b == B_DOWN) c.y += gap; else c.x -= gap;
    return [self adjust:c control:[self dpadPositionID:b]];
}
- (CGPoint)dpadArmHitCenter:(int)b {
    CGPoint c = self.dpadCenter; CGFloat d = self.dpadR * .5 + 6 * self.u;
    if (b == B_UP) c.y -= d; else if (b == B_RIGHT) c.x += d; else if (b == B_DOWN) c.y += d; else c.x -= d;
    return [self adjust:c control:[self dpadPositionID:b]];
}
- (CGFloat)dpadGrabDistance:(CGPoint)p {
    CGFloat best = dist(p, self.dpadCenter) / (self.dpadR * K_DPAD_GRAB);
    for (int b = B_LEFT; b <= B_DOWN; b++) best = fmin(best, dist(p, [self dpadArmHitCenter:b]) / (self.dpadR * .82));
    return best;
}
static BOOL isDrop(int b) { return b == B_ZL || b == B_L || b == B_ZR || b == B_R; }
static BOOL isClick(int b) { return b == B_LS || b == B_RS; }
- (int)offsetIDForButton:(int)b {
    switch (b) { case B_ZL: return 9; case B_L: return 10; case B_ZR: return 11; case B_R: return 12; case B_LS: return 7; case B_RS: return 8; case B_MINUS: return 13; case B_PLUS: return 14; default: return -1; }
}
- (CGPoint)dropCenter:(int)b {
    CGFloat w = self.bounds.size.width, h = self.bounds.size.height; BOOL left = b == B_ZL || b == B_L;
    CGFloat x = left ? (b == B_ZL ? .10 : .21) : (b == B_ZR ? .90 : .79);
    CGFloat y = self.landscape ? (b == B_ZL || b == B_ZR ? .50 : .50) : .65;
    return [self adjust:CGPointMake(w * x, h * y) control:[self offsetIDForButton:b]];
}
- (CGFloat)dropR:(int)b { return (b == B_ZL || b == B_ZR ? K_ZL_R : K_L_R) * self.u; }
- (CGPoint)clickCenter:(int)b { return [self adjust:CGPointMake(self.bounds.size.width * (b == B_RS ? .70 : .30), self.bounds.size.height * .10) control:[self offsetIDForButton:b]]; }
- (CGRect)pillRect:(int)b { CGFloat u = self.u, w = K_PILL_W * u * 1.05, h = K_PILL_H * u * 1.15;
    CGFloat x = b == B_MINUS ? .465 : .535;
    CGPoint c = [self adjust:CGPointMake(self.bounds.size.width * x, self.bounds.size.height * .10) control:[self offsetIDForButton:b]];
    return CGRectMake(c.x - w / 2, c.y - h / 2, w, h); }
static CGFloat dist(CGPoint a, CGPoint b) { return hypot(a.x - b.x, a.y - b.y); }
- (int)btnAt:(CGPoint)p {   // locked keys (tested on touch-down only, then locked)
    CGFloat u = self.u;
    for (int i = 0; i < (int)(sizeof k_btns / sizeof *k_btns); i++) { int b = k_btns[i];
        if (fullOnly(b) && !_full && !_positionEditing) continue;
        BOOL hit = isDrop(b) ? dist(p, [self dropCenter:b]) <= [self dropR:b] * 1.35
                 : isClick(b) ? dist(p, [self clickCenter:b]) <= K_CLICK_R * u * 1.35
                 : CGRectContainsPoint(CGRectInset([self pillRect:b], -8 * u, -8 * u), p);
        if (hit) return b; }
    return -1;
}
- (CGPoint)swapCenter { CGRect s = self.safe; return [self adjust:CGPointMake(CGRectGetMinX(s) + 28 * self.u, CGRectGetMinY(s) + 28 * self.u) control:15]; }
- (CGPoint)padToggleCenter { CGRect s = self.safe; return [self adjust:CGPointMake(CGRectGetMaxX(s) - 28 * self.u, CGRectGetMinY(s) + 28 * self.u) control:16]; }
- (BOOL)inSwap:(CGPoint)p { return dist(p, self.swapCenter) <= K_SWAP_R * self.u * 1.6; }
- (BOOL)inPadToggle:(CGPoint)p { return dist(p, self.padToggleCenter) <= K_SWAP_R * self.u * 1.6; }
- (uint64_t)faceAt:(CGPoint)p {   // keys under the finger in the diamond (between two keys both count)
    uint64_t m = 0; CGFloat r = self.faceR * 1.25;
    for (int pos = 0; pos < 4; pos++) if (dist(p, [self facePos:pos]) <= r) m |= 1ull << _faceMap[pos];
    return m;
}
- (uint64_t)dpadAt:(CGPoint)p {
    if (dist(p, self.dpadCenter) < self.dpadR * .20) return 0;
    uint64_t m = 0;
    for (int b = B_LEFT; b <= B_DOWN; b++) if (dist(p, [self dpadArmHitCenter:b]) <= self.dpadR * .82) m |= 1ull << b;
    return m;
}
- (CGPoint)knobOffset:(int)i {   // knob offset from the stick centre (clamped to the stick radius)
    if (!_stick[i]) return CGPointZero;
    CGPoint h = [self stickCentre:i]; CGFloat dx = _stickNow[i].x - h.x, dy = _stickNow[i].y - h.y, d = hypot(dx, dy), R = [self stickR:i];
    if (d > R) { dx *= R / d; dy *= R / d; }
    return CGPointMake(dx, dy);
}

// ---- Touch ----
- (void)recompute {
    uint64_t face = 0; for (UITouch *t in _faceOf) face |= [_faceOf objectForKey:t].unsignedLongLongValue;
    uint64_t btn = 0, dpad = 0; BOOL swap = NO;
    for (UITouch *t in _owner) { uint64_t v = [_owner objectForKey:t].unsignedLongLongValue; int c = (int)(v & 0xff);
        if (c == C_BTN) { int src = (int)(v >> 8); btn |= 1ull << _buttonMap[src]; }
        else if (c == C_DPAD) { uint64_t raw = [self dpadAt:[self.layer convertPoint:[t locationInView:self] toLayer:_controls]]; for (int b = 0; b < B_N; b++) if ((raw >> b) & 1) dpad |= 1ull << _buttonMap[b]; }
        else if (c == C_SWAP) swap = YES;
        else if (c == C_PAD_TOGGLE) _padToggleHeld = YES; }
    int32_t ax[4] = {0};
    for (int i = 0; i < 2; i++) {
        CGPoint o = [self knobOffset:i]; CGFloat R = [self stickR:i], d = hypot(o.x, o.y), dz = R * K_DEAD;
        if (d <= dz) continue;
        CGFloat m = fmin((d - dz) / (R * K_FULL - dz), 1) / d;   // outside the dead zone: 0 rising to full at the full-tilt radius
        ax[i * 2] = (int32_t)lrint(o.x * m * 32767); ax[i * 2 + 1] = (int32_t)lrint(-o.y * m * 32767);   // host: up is positive; rounded so full tilt is exactly 32767
    }
    BOOL padToggle = NO; for (UITouch *t in _owner) if (([_owner objectForKey:t].unsignedLongLongValue & 0xff) == C_PAD_TOGGLE) padToggle = YES;
    BOOL changed = face != _faceBits || dpad != _dpadBits || btn != _btnBits || swap != _swapHeld || padToggle != _padToggleHeld;
    uint64_t pressed = (face | dpad | btn) & ~(_faceBits | _dpadBits | _btnBits);
    unsigned gripping = (_stick[0] ? 1u : 0) | (_stick[1] ? 2u : 0);
    if (pressed || (swap && !_swapHeld) || (gripping & ~_hapticSticks)) {
        [_touchFeedback impactOccurredWithIntensity:0.6]; [_touchFeedback prepare];
    }
    _hapticSticks = gripping;
    _faceBits = face; _dpadBits = dpad; _btnBits = btn; _swapHeld = swap;
    _padToggleHeld = padToggle;
    pthread_mutex_lock(&g_mu);
    g_touch_btn = face | dpad | btn; g_touch_lx = ax[0]; g_touch_ly = ax[1]; g_touch_rx = ax[2]; g_touch_ry = ax[3];
    pthread_mutex_unlock(&g_mu);
    publish();
    BOOL stick = _stick[0] != nil || _stick[1] != nil;
    if (changed || stick || _stickShown) [self refresh];   // also refresh on the stick release so the knob returns to the centre
    _stickShown = stick;
}
// Touches no control takes (all of them while a physical controller is connected) go to the game's touch screen, normalized on the 16:9 picture that front_ios.m
// centres in the screen: Super Mario Galaxy's pointer. Every one of them passes through pushGame, the single boundary between this overlay and the host, which is
// where "Enable touchscreen input" (DM_TOUCH_INPUT) is applied: off, the game is sent no point at all, while the controls and the layout button keep working
- (void)pushGame {
    if (!_gameTouch) { dm_touch_set(NULL, 0); return; }   // the player turned the game's touch screen off: nothing reaches the host, not even a stale finger
    CGRect b = self.bounds; CGFloat w = b.size.width, h = b.size.height;
    if (w <= 0 || h <= 0) return;
    if (w / h > 16.0 / 9.0) w = h * 16.0 / 9.0; else h = w * 9.0 / 16.0;
    CGFloat x0 = (b.size.width - w) / 2, y0 = (b.size.height - h) / 2;
    dm_touch t[16]; int n = 0;
    for (int i = 0; i < 16; i++) if (_game[i]) {
        CGPoint p = [_game[i] locationInView:self];
        t[n++] = (dm_touch){(uint32_t)i, (float)fmin(fmax((p.x - x0) / w, 0), 0.999), (float)fmin(fmax((p.y - y0) / h, 0), 0.999)};
    }
    dm_touch_set(t, n);
}
- (BOOL)gameBegin:(UITouch *)t {
    if (!_gameTouch) return NO;   // off: the touch is not even tracked, so a Tap-layout press does nothing at all (the layout button answered before this)
    for (int i = 0; i < 16; i++) if (!_game[i]) { _game[i] = t; [_owner setObject:@(C_GAME | (uint64_t)i << 8) forKey:t]; return YES; }
    return NO;
}
- (void)touchesBegan:(NSSet<UITouch *> *)ts withEvent:(UIEvent *)e {
    BOOL game = NO;
    for (UITouch *t in ts) {
        CGPoint p = [self.layer convertPoint:[t locationInView:self] toLayer:_controls];
        if (_mappingEditing) continue;
        if (_positionEditing) { int target = [self editTargetAt:p]; if (target >= 0) { _editTouch = t; _editTarget = target; _editLast = p; [_owner setObject:@(C_EDIT | (uint64_t)target << 8) forKey:t]; } continue; }
        if ([self inPadToggle:p]) {
            [_owner setObject:@(C_PAD_TOGGLE) forKey:t]; _longPressConsumed = NO;
            __weak DmGamepad *weakSelf = self; dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 4 * NSEC_PER_SEC), dispatch_get_main_queue(), ^{ DmGamepad *strong = weakSelf; if (strong && ([strong->_owner objectForKey:t].unsignedLongLongValue & 0xff) == C_PAD_TOGGLE) { strong->_longPressConsumed = YES; [strong beginMappingEditing]; } });
            continue;
        }
        if (!_padOff && _manualTouchVisible && [self inSwap:p]) {
            [_owner setObject:@(C_SWAP) forKey:t]; _longPressConsumed = NO;
            __weak DmGamepad *weakSelf = self; dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 4 * NSEC_PER_SEC), dispatch_get_main_queue(), ^{ DmGamepad *strong = weakSelf; if (strong && ([strong->_owner objectForKey:t].unsignedLongLongValue & 0xff) == C_SWAP) { strong->_longPressConsumed = YES; [strong beginPositionEditing]; } });
            continue;
        }
        if (_padOff || !_manualTouchVisible) { game |= [self gameBegin:t]; continue; }
        int hit = [self btnAt:p];
        if (hit >= 0) { [_owner setObject:@(C_BTN | (uint64_t)hit << 8) forKey:t]; continue; }
        // diamond, D-pad, left stick: take the one with the smallest distance / grab radius, if it is <= 1
        CGFloat best = 1; int kind = C_NONE, idx = 0;
        CGFloat f = dist(p, self.faceCenter) / (self.faceGap + self.faceR * 1.6); if (f <= best) { best = f; kind = C_FACE; }
        if (_full) { CGFloat d = [self dpadGrabDistance:p]; if (d < best) { best = d; kind = C_DPAD; } }
        if (!_stick[0]) { CGFloat s = dist(p, self.stickHome) / ([self stickR:0] * K_STICK_GRAB); if (s < best) { best = s; kind = C_STICK; } }
        if (kind == C_NONE && _full && !_stick[1] && [self inRightArea:p]) { kind = C_STICK; idx = 1; }
        if (kind == C_FACE) { [_owner setObject:@(C_FACE) forKey:t]; [_faceOf setObject:@([self faceAt:p]) forKey:t]; }
        else if (kind == C_DPAD) [_owner setObject:@(C_DPAD) forKey:t];
        else if (kind == C_STICK) { [_owner setObject:@(C_STICK | (uint64_t)idx << 8) forKey:t]; _stick[idx] = t; _stickNow[idx] = p; }
        else game |= [self gameBegin:t];
    }
    if (game) [self pushGame];
    [self recompute];
}
- (void)touchesMoved:(NSSet<UITouch *> *)ts withEvent:(UIEvent *)e {
    BOOL game = NO;
    for (UITouch *t in ts) {
        uint64_t v = [_owner objectForKey:t].unsignedLongLongValue; int c = (int)(v & 0xff); CGPoint p = [t locationInView:self];
        if (c != C_GAME) p = [self.layer convertPoint:p toLayer:_controls];
        if (_positionEditing && c == C_EDIT) { [self moveEditTarget:(int)(v >> 8) by:CGPointMake(p.x - _editLast.x, p.y - _editLast.y)]; _editLast = p; continue; }
        if (c == C_FACE) [_faceOf setObject:@([self faceAt:p]) forKey:t];
        else if (c == C_STICK) _stickNow[v >> 8] = p;
        else if (c == C_GAME) game = YES;
    }
    if (game) [self pushGame];
    [self recompute];
}
- (void)endTouches:(NSSet<UITouch *> *)ts tapped:(BOOL)ended {
    BOOL swap = NO, padToggle = NO, game = NO;
    for (UITouch *t in ts) {
        uint64_t v = [_owner objectForKey:t].unsignedLongLongValue;
        CGPoint p = [self.layer convertPoint:[t locationInView:self] toLayer:_controls];
        BOOL swapOwner = (v & 0xff) == C_SWAP, padOwner = (v & 0xff) == C_PAD_TOGGLE;
        if (ended && swapOwner && !_longPressConsumed && [self inSwap:p]) swap = YES;
        if (ended && padOwner && !_longPressConsumed && [self inPadToggle:p]) padToggle = YES;
        if (swapOwner || padOwner) _longPressConsumed = NO;
        if ((v & 0xff) == C_EDIT && t == _editTouch) _editTouch = nil;
        if ((v & 0xff) == C_GAME && (v >> 8) < 16) { _game[v >> 8] = nil; game = YES; }
        [_owner removeObjectForKey:t]; [_faceOf removeObjectForKey:t]; for (int i = 0; i < 2; i++) if (t == _stick[i]) _stick[i] = nil;
    }
    if (game) [self pushGame];
    [self recompute];
    if (swap) [self nextLayout];
    if (padToggle) [self toggleTouchControls];
}
- (void)touchesEnded:(NSSet<UITouch *> *)ts withEvent:(UIEvent *)e { [self endTouches:ts tapped:YES]; }
- (void)touchesCancelled:(NSSet<UITouch *> *)ts withEvent:(UIEvent *)e { [self endTouches:ts tapped:NO]; }
- (void)reset { [_owner removeAllObjects]; [_faceOf removeAllObjects]; _stick[0] = _stick[1] = nil; for (int i = 0; i < 16; i++) _game[i] = nil; [self pushGame]; [self recompute]; }

// ---- Shapes ----
static CGPathRef circlePath(CGPoint c, CGFloat r) { return CGPathCreateWithEllipseInRect(CGRectMake(c.x - r, c.y - r, 2 * r, 2 * r), NULL); }
static CGPathRef dropPath(CGPoint c, CGFloat r, CGFloat tipAngle, CGFloat round) {   // teardrop: circle + two tangents meeting at the tip, tip slightly rounded
    CGFloat d = r * K_DROP_TIP, th = acos(r / d);
    CGPoint tip = CGPointMake(c.x + d * cos(tipAngle), c.y + d * sin(tipAngle));
    CGPoint p1 = CGPointMake(c.x + r * cos(tipAngle + th), c.y + r * sin(tipAngle + th)), p2 = CGPointMake(c.x + r * cos(tipAngle - th), c.y + r * sin(tipAngle - th));
    CGMutablePathRef p = CGPathCreateMutable();
    CGPathMoveToPoint(p, NULL, p2.x, p2.y);
    CGPathAddArcToPoint(p, NULL, tip.x, tip.y, p1.x, p1.y, round);
    CGPathAddArc(p, NULL, c.x, c.y, r, tipAngle + th, tipAngle - th + 2 * M_PI, false);
    CGPathCloseSubpath(p); return p;
}
static CGPathRef armPath(CGPoint c, CGFloat R, CGFloat w, CGFloat in, CGFloat angle, CGFloat round) {   // one D-pad arm: an upward pentagon (tip toward the centre) rotated by angle around the centre
    CGPoint v[5] = {{-w, -R}, {w, -R}, {w, -(in + w)}, {0, -in}, {-w, -(in + w)}};
    CGFloat cs = cos(angle), sn = sin(angle);
    for (int i = 0; i < 5; i++) v[i] = CGPointMake(c.x + v[i].x * cs - v[i].y * sn, c.y + v[i].x * sn + v[i].y * cs);
    CGMutablePathRef p = CGPathCreateMutable();
    CGPathMoveToPoint(p, NULL, (v[4].x + v[0].x) / 2, (v[4].y + v[0].y) / 2);
    for (int i = 0; i < 5; i++) CGPathAddArcToPoint(p, NULL, v[i].x, v[i].y, v[(i + 1) % 5].x, v[(i + 1) % 5].y, round);
    CGPathCloseSubpath(p); return p;
}
static void setPath(CAShapeLayer *l, CGPathRef p) { l.path = p; l.shadowPath = p; CGPathRelease(p); }
static void placeLabel(CATextLayer *t, CGPoint c, CGFloat fs) {
    CTFontRef f = CTFontCreateUIFontForLanguage(kCTFontUIFontEmphasizedSystem, fs, NULL);
    t.font = f; t.fontSize = fs;
    CGFloat h = CTFontGetAscent(f) + CTFontGetDescent(f) + CTFontGetLeading(f), w = fs * 3;
    t.frame = CGRectMake(c.x - w / 2, c.y - h / 2, w, h);
    CFRelease(f);
}

- (void)layoutSubviews {
    [super layoutSubviews];
    CGFloat u = self.u;
    [CATransaction begin]; [CATransaction setDisableActions:YES];
    CGFloat ox = [NSUserDefaults.standardUserDefaults doubleForKey:@"DmPadOffsetX"];
    CGFloat oy = [NSUserDefaults.standardUserDefaults doubleForKey:@"DmPadOffsetY"];
    _controls.bounds = self.layer.bounds;
    _controls.position = CGPointMake(CGRectGetMidX(self.layer.bounds) + (CGFloat)MAX(-80, MIN(80, ox)), CGRectGetMidY(self.layer.bounds) + (CGFloat)MAX(-50, MIN(50, oy)));
    _controls.transform = CATransform3DIdentity;
    for (int b = B_A; b <= B_Y; b++) { CGPoint c = [self facePos:b]; setPath(_key[b], circlePath(c, self.faceR)); placeLabel(_label[b], c, 20 * u); }
    for (int i = 0; i < (int)(sizeof k_btns / sizeof *k_btns); i++) { int b = k_btns[i];
        if (isDrop(b)) {
            BOOL right = b == B_ZR || b == B_R; CGPoint c = [self dropCenter:b];
            setPath(_key[b], dropPath(c, [self dropR:b], right ? -M_PI_4 : -3 * M_PI_4, 4 * u)); placeLabel(_label[b], c, 16 * u);   // tip toward the near top corner
        } else if (isClick(b)) {
            CGPoint c = [self clickCenter:b]; setPath(_key[b], circlePath(c, K_CLICK_R * u)); placeLabel(_label[b], c, 13 * u);
        } else {
            CGRect rc = [self pillRect:b];
            setPath(_key[b], CGPathCreateWithRoundedRect(rc, rc.size.height / 2, rc.size.height / 2, NULL)); placeLabel(_label[b], CGPointMake(CGRectGetMidX(rc), CGRectGetMidY(rc)), 18 * u);
        }
    }
    static const struct { int b; CGFloat angle; } arms[] = {{B_UP, 0}, {B_RIGHT, M_PI_2}, {B_DOWN, M_PI}, {B_LEFT, -M_PI_2}};   // the same arm in 90° steps
    for (int i = 0; i < 4; i++) setPath(_key[arms[i].b], armPath([self dpadArmOrigin:arms[i].b], self.dpadR, K_ARM_W * u, K_ARM_IN * u, arms[i].angle, 6 * u));
    CGPoint sc = self.swapCenter; setPath(_swap, circlePath(sc, K_SWAP_R * u)); placeLabel(_swapLabel, sc, 12 * u);
    CGPoint pc = self.padToggleCenter; setPath(_padToggle, circlePath(pc, K_SWAP_R * u));
    CGFloat icon = 18 * u; _padToggleIcon.frame = CGRectMake(pc.x - icon / 2, pc.y - icon / 2, icon, icon);
    setPath(_ring, circlePath(self.stickHome, [self stickR:0]));
    CGFloat k = K_KNOB_R * u; _knob.bounds = CGRectMake(0, 0, 2 * k, 2 * k);
    setPath(_knob, circlePath(CGPointMake(k, k), k));
    CAShapeLayer *in = (CAShapeLayer *)_knob.sublayers.firstObject; CGPathRef ip = circlePath(CGPointMake(k, k), k * 0.62);
    in.frame = _knob.bounds; in.path = ip; CGPathRelease(ip);
    [CATransaction commit];
    _editBanner.frame = CGRectMake(CGRectGetMidX(self.bounds) - 112, self.safeAreaInsets.top + 8, 224, 44);
    _mappingPanel.frame = CGRectMake(CGRectGetMidX(self.bounds) - 160, CGRectGetMidY(self.bounds) - 130, 320, 260);
    [self refresh];
}
- (void)safeAreaInsetsDidChange { [super safeAreaInsetsDidChange]; [self setNeedsLayout]; }
- (void)refresh {   // pressed state → fill, sticks → knob position
    uint64_t all = _faceBits | _dpadBits | _btnBits;
    [CATransaction begin]; [CATransaction setDisableActions:YES];
    for (int b = 0; b < B_N; b++) { BOOL on = (all >> b) & 1;
        _key[b].fillColor = (on ? k_on : k_idle).CGColor; _label[b].foregroundColor = (on ? k_textOn : k_text).CGColor; }
    NSString *vendor = GCController.controllers.firstObject.vendorName.lowercaseString ?: @"";
    BOOL sony = [vendor containsString:@"sony"] || [vendor containsString:@"playstation"] || [vendor containsString:@"dualsense"] || [vendor containsString:@"dualshock"];
    BOOL nintendo = [vendor containsString:@"nintendo"] || [vendor containsString:@"switch"] || [vendor containsString:@"joy-con"];
    static NSString *const xboxFace[] = {@"B", @"A", @"Y", @"X"};
    static NSString *const switchFace[] = {@"A", @"B", @"X", @"Y"};
    static NSString *const sonyFace[] = {@"○", @"×", @"△", @"□"};
    for (int pos = 0; pos < 4; pos++) {
        _label[pos].string = sony ? sonyFace[pos] : nintendo ? switchFace[pos] : xboxFace[pos];
        if (sony) { UIColor *colors[] = {UIColor.systemRedColor, UIColor.systemBlueColor, UIColor.systemGreenColor, [UIColor colorWithRed:1 green:0.2 blue:0.55 alpha:1]}; _label[pos].foregroundColor = colors[pos].CGColor; }
        else _label[pos].foregroundColor = k_text.CGColor;
    }
    static NSString *const actionNames[] = {@"A", @"B", @"X", @"Y", @"L3", @"R3", @"L1", @"R1", @"L2", @"R2", @"START", @"SELECT", @"LEFT", @"UP", @"RIGHT", @"DOWN"};
    for (int b = 4; b < B_N; b++) _label[b].string = actionNames[_buttonMap[b]];
    _swap.fillColor = (_swapHeld ? k_on : k_idle).CGColor; _swapLabel.foregroundColor = (_swapHeld ? k_textOn : k_text).CGColor;
    UIColor *glow = _controllerTint ?: UIColor.whiteColor;
    _padToggle.strokeColor = _controllerConnected ? glow.CGColor : k_line.CGColor;
    _padToggle.shadowColor = _controllerConnected ? glow.CGColor : UIColor.blackColor.CGColor;
    _padToggle.shadowOpacity = _controllerConnected ? 1.0 : 0.2; _padToggle.shadowRadius = _controllerConnected ? 11 : 3; _padToggle.shadowOffset = CGSizeZero;
    _padToggle.fillColor = _padToggleHeld ? k_on.CGColor : k_idle.CGColor;
    _padToggleIcon.opacity = _controllerConnected ? 1.0 : 0.55;
    UIImage *icon = [[( [UIImage systemImageNamed:@"gamecontroller.fill"] ?: [UIImage systemImageNamed:@"gamecontroller"] ) imageWithTintColor:_controllerConnected ? glow : UIColor.whiteColor] imageWithRenderingMode:UIImageRenderingModeAlwaysOriginal];
    _padToggleIcon.contents = (__bridge id)icon.CGImage;
    CGPoint h = self.stickHome, o = [self knobOffset:0];
    _knob.position = CGPointMake(h.x + o.x, h.y + o.y); _knob.fillColor = (_stick[0] ? k_on : k_idle).CGColor;
    CGPoint rh = self.rightStickHome;
    CGPoint ro = [self knobOffset:1];
    setPath(_rightRing, circlePath(rh, [self stickR:1]));
    setPath(_rightKnob, circlePath(CGPointMake(rh.x + ro.x, rh.y + ro.y), K_KNOB_R * self.u));
    _rightKnob.fillColor = (_stick[1] ? k_on : k_idle).CGColor;
    [CATransaction commit];
}

// ---- Physical controllers ----
static int32_t axis(float v) { return (int32_t)(fmaxf(-1.f, fminf(1.f, v)) * 32767); }
static void read_pad(GCExtendedGamepad *g) {
    dm_haptics_apple_controller(0, g.controller);
    uint64_t m = 0;
    #define K(btn, bit) if (btn.isPressed) m |= 1ull << bit
    K(g.buttonB, B_A); K(g.buttonA, B_B); K(g.buttonY, B_X); K(g.buttonX, B_Y);   // by position: right A, bottom B, top X, left Y
    K(g.leftShoulder, B_L); K(g.rightShoulder, B_R); K(g.leftTrigger, B_ZL); K(g.rightTrigger, B_ZR);
    K(g.buttonMenu, B_PLUS); if (g.buttonOptions) K(g.buttonOptions, B_MINUS);
    if (g.leftThumbstickButton) K(g.leftThumbstickButton, B_LS); if (g.rightThumbstickButton) K(g.rightThumbstickButton, B_RS);
    K(g.dpad.left, B_LEFT); K(g.dpad.up, B_UP); K(g.dpad.right, B_RIGHT); K(g.dpad.down, B_DOWN);
    #undef K
    pthread_mutex_lock(&g_mu);
    g_pad_btn = m; g_pad_lx = axis(g.leftThumbstick.xAxis.value); g_pad_ly = axis(g.leftThumbstick.yAxis.value);
    g_pad_rx = axis(g.rightThumbstick.xAxis.value); g_pad_ry = axis(g.rightThumbstick.yAxis.value);
    pthread_mutex_unlock(&g_mu);
    publish();
}
- (void)padsChanged {
    BOOL any = NO;
    for (GCController *c in GCController.controllers) if (c.extendedGamepad) {
        any = YES; c.extendedGamepad.valueChangedHandler = ^(GCExtendedGamepad *g, GCControllerElement *el) { (void)el; read_pad(g); };
        read_pad(c.extendedGamepad);
    }
    if (!any) { dm_haptics_apple_controller(0, nil); pthread_mutex_lock(&g_mu); g_pad_btn = 0; g_pad_lx = g_pad_ly = g_pad_rx = g_pad_ry = 0; pthread_mutex_unlock(&g_mu); publish(); }
    dispatch_async(dispatch_get_main_queue(), ^{
        BOOL wasConnected = self->_controllerConnected;
        if (any && !wasConnected) {
            self->_touchVisibleBeforeController = self->_manualTouchVisible;
            if (self->_manualTouchVisible) { self->_manualTouchVisible = NO; self->_controllerAutoHid = YES; }
        } else if (!any && wasConnected && self->_controllerAutoHid) {
            self->_manualTouchVisible = self->_touchVisibleBeforeController; self->_controllerAutoHid = NO;
            [NSUserDefaults.standardUserDefaults setBool:self->_manualTouchVisible forKey:k_touch_visible_key];
        }
        self->_controllerConnected = any;
        NSString *name = @""; for (GCController *c in GCController.controllers) if (c.extendedGamepad) { name = c.vendorName ?: @""; break; }
        NSString *n = name.lowercaseString;
        self->_controllerTint = ([n containsString:@"xbox"] || [n containsString:@"microsoft"]) ? UIColor.systemGreenColor : ([n containsString:@"playstation"] || [n containsString:@"sony"] || [n containsString:@"dualsense"] || [n containsString:@"dualshock"]) ? UIColor.systemBlueColor : ([n containsString:@"nintendo"] || [n containsString:@"switch"] || [n containsString:@"joy-con"]) ? UIColor.systemRedColor : UIColor.whiteColor;
        self->_padOff = !self->_showControls; self->_controls.hidden = self->_padOff;
        [self applyLayout]; [self refresh]; [self reset]; });
}
@end

UIView *dm_gamepad_view(CGRect frame) { DmGamepad *v = [[DmGamepad alloc] initWithFrame:frame]; g_view = v; return v; }
void dm_gamepad_reset(void) {   // On resign active: release everything (a key held while switching away and released in background gets no "release")
    dispatch_async(dispatch_get_main_queue(), ^{ [g_view reset]; });
    pthread_mutex_lock(&g_mu); g_pad_btn = 0; g_shake_btn = 0; g_pad_lx = g_pad_ly = g_pad_rx = g_pad_ry = 0; pthread_mutex_unlock(&g_mu); publish();
}
