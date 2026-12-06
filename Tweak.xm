#import <UIKit/UIKit.h>
#import <Foundation/Foundation.h>
#import <objc/runtime.h>

#define ABLOG(fmt, ...) NSLog(@"[AntiBlackout] " fmt, ##__VA_ARGS__)

static NSString *const kABDidConnect    = @"UIScreenDidConnectNotification";
static NSString *const kABDidDisconnect = @"UIScreenDidDisconnectNotification";
static NSString *const kABModeChanged   = @"UIScreenModeDidChangeNotification";
static NSString *const kABCaptureChange = @"UIScreenCapturedDidChangeNotification";

static BOOL ABIsBlockedNotification(NSString *name) {
    if (![name isKindOfClass:[NSString class]]) return NO;
    return [name isEqualToString:kABDidConnect]
        || [name isEqualToString:kABDidDisconnect]
        || [name isEqualToString:kABModeChanged]
        || [name isEqualToString:kABCaptureChange];
}

static BOOL ABReturnNO(id self, SEL _cmd) { return NO; }
static BOOL ABReturnYES(id self, SEL _cmd) { return YES; }

/* Replace an existing instance method implementation, silently skip if absent. */
static void ABForce(Class cls, NSString *selName, BOOL value) {
    if (!cls || selName.length == 0) return;
    SEL sel = NSSelectorFromString(selName);
    Method m = class_getInstanceMethod(cls, sel);
    if (!m) return;
    method_setImplementation(m, value ? (IMP)ABReturnYES : (IMP)ABReturnNO);
    ABLOG(@"patched -[%s %s] -> %@", class_getName(cls), selName.UTF8String, value ? @"YES" : @"NO");
}

static void ABForceOnClass(const char *clsName, NSArray<NSString *> *noSels, NSArray<NSString *> *yesSels) {
    Class cls = objc_getClass(clsName);
    if (!cls) return;
    for (NSString *s in noSels)  ABForce(cls, s, NO);
    for (NSString *s in yesSels) ABForce(cls, s, YES);
}

%group ABUI

/* 1. 让 App 以为整台设备只有一块屏幕（隐藏 HDMI / 外接显示器） */
%hook UIScreen
+ (NSArray *)screens {
    UIScreen *main = [UIScreen mainScreen];
    if (main) return @[ main ];
    return %orig;
}
%end

/* 2. 拦掉“屏幕已连接 / 已被捕获”的通知，避免 App 进入黑屏保护模式 */
%hook NSNotificationCenter
- (void)addObserver:(id)observer selector:(SEL)aSelector name:(NSNotificationName)aName object:(id)anObject {
    if (ABIsBlockedNotification(aName)) {
        ABLOG(@"blocked observer for %@", aName);
        return;
    }
    %orig;
}
- (id)addObserverForName:(NSNotificationName)name object:(id)obj queue:(NSOperationQueue *)queue usingBlock:(void (^)(NSNotification *block))block {
    if (ABIsBlockedNotification(name)) {
        ABLOG(@"blocked block-observer for %@", name);
        return [[NSObject alloc] init];
    }
    return %orig;
}
%end

%end

%ctor {
    Class screenCls = objc_getClass("UIScreen");
    if (screenCls) {
        %init(ABUI);

        /* 公开属性 isCaptured + 私有镜像/外接判定，全部压成“没有外接屏、没被录屏” */
        ABForceOnClass("UIScreen",
                       @[ @"isCaptured", @"_isCaptured", @"isMirrored", @"_isMirrored",
                          @"isExternal", @"_isExternal", @"_isCarPlayScreen" ],
                       @[ @"_isMainScreen" ]);

        /* ReplayKit：录屏状态永远为 NO */
        ABForceOnClass("RPScreenRecorder",
                       @[ @"isRecording", @"isRecordingScreen", @"isMicrophoneEnabled", @"_isRecording" ],
                       @[ @"isAvailable" ]);

        /* FrontBoard 的显示身份：外接屏不被识别 */
        ABForceOnClass("FBSDisplayIdentity",
                       @[ @"isExternal", @"_isExternal", @"isRemote", @"isCarDisplay", @"isAirPlay" ],
                       @[ @"isMainDisplay", @"isMainRootDisplay", @"_isMainDisplay" ]);

        ABLOG(@"loaded (pid %d)", getpid());
    }
}
