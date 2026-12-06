#import <UIKit/UIKit.h>
#import <Foundation/Foundation.h>
#import <objc/runtime.h>
#import <unistd.h>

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

/* 让 App 以为整台设备只有一块屏幕（隐藏 HDMI / 外接显示器） */
%hook UIScreen
+ (NSArray *)screens {
    UIScreen *main = [UIScreen mainScreen];
    if (main) return @[ main ];
    return %orig;
}
%end

/* 拦掉“屏幕已连接 / 已被捕获”的通知
   MeloNX 的 Air.didConnect 只要收到这个通知就会把 connected 置 true，
   随后主屏 Metal 视图被隐藏、外接屏又拿不到 scene，于是两边全黑。 */
%hook NSNotificationCenter
- (void)addObserver:(id)observer selector:(SEL)aSelector name:(NSNotificationName)aName object:(id)anObject {
    if (ABIsBlockedNotification(aName)) {
        ABLOG(@"blocked observer %@ -> %@", aName, NSStringFromClass([observer class]));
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
    NSString *bundleID = [[NSBundle mainBundle] bundleIdentifier];

    Class screenCls = objc_getClass("UIScreen");
    if (screenCls) {
        %init(ABUI);

        ABForceOnClass("UIScreen",
                       @[ @"isCaptured", @"_isCaptured", @"isMirrored", @"_isMirrored",
                          @"isExternal", @"_isExternal", @"_isCarPlayScreen" ],
                       @[ @"_isMainScreen" ]);

        ABForceOnClass("RPScreenRecorder",
                       @[ @"isRecording", @"isRecordingScreen", @"isMicrophoneEnabled", @"_isRecording" ],
                       @[ @"isAvailable" ]);

        ABForceOnClass("FBSDisplayIdentity",
                       @[ @"isExternal", @"_isExternal", @"isRemote", @"isCarDisplay", @"isAirPlay" ],
                       @[ @"isMainDisplay", @"isMainRootDisplay", @"_isMainDisplay" ]);

        ABLOG(@"loaded pid=%d bundle=%@", getpid(), bundleID ?: @"-");
    } else {
        ABLOG(@"loaded pid=%d bundle=%@ (no UIKit, skipped)", getpid(), bundleID ?: @"-");
    }
}
