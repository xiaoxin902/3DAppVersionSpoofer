#import "Tweak.h"
#import <CoreFoundation/CoreFoundation.h>
#import <objc/runtime.h>
#import <substrate.h>
#import <os/log.h>
#import <notify.h>
#import <stdlib.h>
#import <errno.h>
#import "Shared/AVSLocalization.h"

static void AVSInstallMenu(void);
static NSBundle *MenuStrings;
#define MenuText(key) AVSLocalized(MenuStrings, (key))
static NSString * const ShortVersion = @"CFBundleShortVersionString";
static NSString * const ShortcutType = @"com.0xkuj.3DAppVersionSpoofer";

static os_log_t Log(void) {
    static os_log_t log;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ log = os_log_create(AVS_PACKAGE_ID, "runtime"); });
    return log;
}

// Immutable process-lifetime bindings. In particular the CF Get result is
// borrowed; a live replacement would invalidate clients still holding it.
static NSBundle *MainBundle;
static CFBundleRef MainCFBundle;
static NSString *AppVersion;
static NSString *iOSVersion;
static NSDictionary *(*OriginalInfo)(NSBundle *, SEL);
static id (*OriginalObject)(NSBundle *, SEL, NSString *);
static CFTypeRef (*OriginalCFValue)(CFBundleRef, CFStringRef);
static NSString *(*OriginalSystemVersion)(UIDevice *, SEL);

static NSDictionary *HookInfo(NSBundle *bundle, SEL cmd) {
    NSDictionary *original = OriginalInfo(bundle, cmd);
    if (bundle != MainBundle || !original) return original;
    NSMutableDictionary *result = [original mutableCopy];
    result[ShortVersion] = AppVersion;
    return [result copy];
}

static id HookObject(NSBundle *bundle, SEL cmd, NSString *key) {
    if (bundle == MainBundle && [key isEqualToString:ShortVersion]) return AppVersion;
    return OriginalObject(bundle, cmd, key);
}

static CFTypeRef HookCFValue(CFBundleRef bundle, CFStringRef key) {
    if (bundle == MainCFBundle && key && CFEqual(key, CFSTR("CFBundleShortVersionString")))
        return (__bridge CFStringRef)AppVersion;
    return OriginalCFValue(bundle, key);
}

static NSString *HookSystemVersion(__unused UIDevice *device, __unused SEL cmd) {
    return iOSVersion;
}

void AVSStart(void) {
    @autoreleasepool {
        NSBundle *bundle = NSBundle.mainBundle;
        NSString *bundleID = bundle.bundleIdentifier;
#ifdef APELIN_BUILD_ID
        os_log(Log(), "ApelinLoaded %{public}s", APELIN_BUILD_ID);
#endif
        if ([bundleID isEqualToString:@"com.apple.springboard"]) { AVSInstallMenu(); return; }
        if ([bundleID isEqualToString:@"com.apple.Preferences"] ||
            !AVSValidBundleID(bundleID) || ![bundle.bundleURL.pathExtension isEqualToString:@"app"] ||
            ![bundle.infoDictionary[@"CFBundlePackageType"] isEqual:@"APPL"]) return;
        NSError *error = nil;
        NSDictionary *config = AVSReadConfig(NO, &error);
        if (!config) {
            if (![error.domain isEqualToString:NSPOSIXErrorDomain] || error.code != ENOENT)
                os_log_error(Log(), "App config unavailable; using stock values (%{public}@:%ld)", error.domain, (long)error.code);
            return;
        }
        if (!AVSSetting(config, AVSEnabled)) return;
        NSDictionary *versions = AVSVersions(config, bundleID);
        AppVersion = versions[AVSAppVersion];
        iOSVersion = versions[AVSiOSVersion];
        if (AppVersion) {
            MainBundle = bundle;
            MainCFBundle = CFBundleGetMainBundle();
            Class cls = object_getClass(bundle);
            MSHookMessageEx(cls, @selector(infoDictionary), (IMP)HookInfo, (IMP *)&OriginalInfo);
            MSHookMessageEx(cls, @selector(objectForInfoDictionaryKey:), (IMP)HookObject, (IMP *)&OriginalObject);
            if (MainCFBundle) MSHookFunction((void *)&CFBundleGetValueForInfoDictionaryKey, (void *)HookCFValue, (void **)&OriginalCFValue);
        }
        if (iOSVersion)
            MSHookMessageEx(UIDevice.class, @selector(systemVersion), (IMP)HookSystemVersion, (IMP *)&OriginalSystemVersion);
        if (AppVersion || iOSVersion)
            os_log(Log(), "Configured %{public}@: app=%d, iOS=%d", bundleID, AppVersion != nil, iOSVersion != nil);
    }
}

static NSDictionary *MenuConfig; // Main queue only.
static int SettingsToken;
static void (*OriginalItems)(SBIconView *, SEL, NSArray *);
static void (*OriginalActivate)(id, SEL, SBSApplicationShortcutItem *, NSString *, SBIconView *);

static BOOL HasSignature(Method method, char result, unsigned int count) {
    if (!method || method_getNumberOfArguments(method) != count) return NO;
    char type[16];
    method_getReturnType(method, type, sizeof(type));
    if (type[0] != result) return NO;
    for (unsigned int i=2; i<count; i++) {
        method_getArgumentType(method, i, type, sizeof(type));
        if (type[0] != '@' || type[1] == '?') return NO;
    }
    return YES;
}

static NSURL *IconAppURL(SBIconView *view) {
    if (![view respondsToSelector:@selector(applicationBundleURLForShortcuts)]) return nil;
    id url = [view applicationBundleURLForShortcuts];
    return [url isKindOfClass:NSURL.class] && [url isFileURL] &&
        [[url pathExtension] isEqualToString:@"app"] ? url : nil;
}

static BOOL IsOwned(id item) {
    Class cls = objc_lookUpClass("SBSApplicationShortcutItem");
    return cls && [item isKindOfClass:cls] && [item respondsToSelector:@selector(type)] &&
        [((SBSApplicationShortcutItem *)item).type isEqual:ShortcutType];
}

static void HookItems(SBIconView *view, SEL cmd, NSArray *items) {
    if (![NSThread isMainThread] || (items && ![items isKindOfClass:NSArray.class])) {
        OriginalItems(view, cmd, items); return;
    }
    NSMutableArray *updated = nil;
    for (id item in items) {
        if (!IsOwned(item)) continue;
        if (!updated) updated = [items mutableCopy];
        [updated removeObjectIdenticalTo:item];
    }
    if (MenuConfig && AVSSetting(MenuConfig, AVSEnabled) && AVSSetting(MenuConfig, AVSMenuEnabled) && IconAppURL(view)) {
        SBSApplicationShortcutItem *item = [[objc_lookUpClass("SBSApplicationShortcutItem") alloc] init];
        if (item) {
            item.type = ShortcutType;
            item.localizedTitle = MenuText(@"Spoof App Version");
            if (!updated) updated = items ? [items mutableCopy] : [NSMutableArray array];
            [updated addObject:item];
        }
    }
    OriginalItems(view, cmd, updated ?: items);
}

static UIViewController *Presenter(SBIconView *view) {
    UIWindowScene *scene = view.window.windowScene;
    if (!scene || scene.activationState != UISceneActivationStateForegroundActive) return nil;
    UIWindow *window = nil;
    for (UIWindow *candidate in scene.windows) {
        if (candidate.isKeyWindow && !candidate.hidden && candidate.rootViewController) { window = candidate; break; }
    }
    UIViewController *vc = window.rootViewController;
    for (NSUInteger i=0; vc && i<24; i++) {
        if (vc.isBeingDismissed) return nil;
        UIViewController *child = vc.presentedViewController;
        if (!child && [vc isKindOfClass:UINavigationController.class]) child = [(UINavigationController *)vc visibleViewController];
        if (!child && [vc isKindOfClass:UITabBarController.class]) child = [(UITabBarController *)vc selectedViewController];
        if (!child || child == vc) return vc.viewIfLoaded.window == window ? vc : nil;
        vc = child;
    }
    return nil;
}

static void SaveResult(SBIconView *view, NSString *bundleID, NSDictionary *changes) {
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
        NSError *error = nil;
        if (AVSWriteVersions(bundleID, changes, &error)) return;
        os_log_error(Log(), "Menu config write failed (%{public}@:%ld)", error.domain, (long)error.code);
        // UIKit invokes action handlers before the editor finishes dismissing.
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, NSEC_PER_SEC / 2), dispatch_get_main_queue(), ^{
            UIViewController *host = Presenter(view);
            if (!host || [host isKindOfClass:UIAlertController.class]) return;
            UIAlertController *alert = [UIAlertController alertControllerWithTitle:MenuText(@"Could Not Save") message:([error.domain isEqual:NSPOSIXErrorDomain] && error.code == EINVAL ? MenuText(@"Use a version such as 17.2.1, or leave the field blank to use its original value.") : error.localizedDescription) preferredStyle:UIAlertControllerStyleAlert];
            [alert addAction:[UIAlertAction actionWithTitle:MenuText(@"OK") style:UIAlertActionStyleCancel handler:nil]];
            [host presentViewController:alert animated:YES completion:nil];
        });
    });
}

static void PresentEditor(SBIconView *view, NSString *bundleID, NSDictionary *info) {
    UIViewController *host = Presenter(view);
    if (!host || [host isKindOfClass:UIAlertController.class]) {
        os_log_error(Log(), "No verified Home Screen presenter for version editor");
        return;
    }
    NSDictionary *versions = AVSVersions(MenuConfig, bundleID);
    NSString *stock = [info[ShortVersion] isKindOfClass:NSString.class] ? info[ShortVersion] : MenuText(@"Unknown");
    NSString *message = [NSString stringWithFormat:MenuText(@"%@ · Installed: %@\nLeave either field empty to use its original value. Relaunch the app after saving."), bundleID, stock];
    UIAlertController *editor = [UIAlertController alertControllerWithTitle:MenuText(@"Spoof App Version") message:message preferredStyle:UIAlertControllerStyleAlert];
    NSArray *keys = @[AVSAppVersion, AVSiOSVersion];
    NSArray *labels = @[MenuText(@"App Version"), MenuText(@"iOS Version (UIDevice)")];
    for (NSUInteger i=0; i<keys.count; i++) {
        [editor addTextFieldWithConfigurationHandler:^(UITextField *field) {
            field.placeholder = labels[i];
            field.text = versions[keys[i]];
            field.keyboardType = UIKeyboardTypeNumbersAndPunctuation;
        }];
    }
    __weak UIAlertController *weakEditor = editor;
    __weak SBIconView *weakView = view;
    [editor addAction:[UIAlertAction actionWithTitle:MenuText(@"Save") style:UIAlertActionStyleDefault handler:^(__unused UIAlertAction *action) {
        NSArray<UITextField *> *fields = weakEditor.textFields;
        if (fields.count != 2) return;
        SaveResult(weakView, bundleID, @{AVSAppVersion: fields[0].text ?: @"", AVSiOSVersion: fields[1].text ?: @""});
    }]];
    [editor addAction:[UIAlertAction actionWithTitle:MenuText(@"Restore Defaults") style:UIAlertActionStyleDestructive handler:^(__unused UIAlertAction *action) {
        SaveResult(weakView, bundleID, @{AVSAppVersion:@"", AVSiOSVersion:@""});
    }]];
    [editor addAction:[UIAlertAction actionWithTitle:MenuText(@"Cancel") style:UIAlertActionStyleCancel handler:nil]];
    [host presentViewController:editor animated:YES completion:nil];
}

static void HookActivate(id cls, SEL cmd, SBSApplicationShortcutItem *item, NSString *bundleID, SBIconView *view) {
    if (!IsOwned(item)) { OriginalActivate(cls, cmd, item, bundleID, view); return; }
    if (![NSThread isMainThread] || !MenuConfig || !AVSSetting(MenuConfig, AVSEnabled) ||
        !AVSSetting(MenuConfig, AVSMenuEnabled) || !AVSValidBundleID(bundleID) ||
        [bundleID isEqualToString:@"com.apple.springboard"] || [bundleID isEqualToString:@"com.apple.Preferences"]) return;
    NSURL *url = IconAppURL(view);
    if (!url) return;
    // Resolve metadata off SpringBoard's main queue. Never infer an ID from an executable name.
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
        NSDictionary *info = CFBridgingRelease(CFBundleCopyInfoDictionaryInDirectory((__bridge CFURLRef)url));
        if (![info[@"CFBundleIdentifier"] isEqual:bundleID] || ![info[@"CFBundlePackageType"] isEqual:@"APPL"]) {
            os_log_error(Log(), "Shortcut metadata did not match the target main app");
            return;
        }
        dispatch_async(dispatch_get_main_queue(), ^{
            if (MenuConfig && AVSSetting(MenuConfig, AVSEnabled) && AVSSetting(MenuConfig, AVSMenuEnabled) &&
                [IconAppURL(view) isEqual:url]) PresentEditor(view, bundleID, info);
        });
    });
}

static void AVSInstallMenu(void) {
    Class view = objc_lookUpClass("SBIconView");
    Class item = objc_lookUpClass("SBSApplicationShortcutItem");
    SEL set = @selector(setApplicationShortcutItems:);
    SEL activate = @selector(activateShortcut:withBundleIdentifier:forIconView:);
    if (!view || !item || !HasSignature(class_getInstanceMethod(view, set), 'v', 3) ||
        !HasSignature(class_getClassMethod(view, activate), 'v', 5) ||
        !HasSignature(class_getInstanceMethod(view, @selector(applicationBundleURLForShortcuts)), '@', 2) ||
        !HasSignature(class_getInstanceMethod(item, @selector(type)), '@', 2) ||
        !HasSignature(class_getInstanceMethod(item, @selector(setType:)), 'v', 3) ||
        !HasSignature(class_getInstanceMethod(item, @selector(setLocalizedTitle:)), 'v', 3)) {
        os_log_error(Log(), "Shortcut hooks disabled: incompatible SpringBoard selectors");
        return;
    }
    NSString *resourcePath = AVSBootstrapPath(@"/Library/Application Support/3DAppVersionSpoofer.bundle");
    if (resourcePath) MenuStrings = AVSStringsBundle([NSBundle bundleWithPath:resourcePath]);
    MSHookMessageEx(object_getClass(view), activate, (IMP)HookActivate, (IMP *)&OriginalActivate);
    MSHookMessageEx(view, set, (IMP)HookItems, (IMP *)&OriginalItems);
    dispatch_queue_t queue = dispatch_queue_create(AVS_PACKAGE_ID ".config", DISPATCH_QUEUE_SERIAL);
    void (^reload)(void) = ^{
        NSError *error = nil;
        NSDictionary *config = AVSReadConfig(YES, &error);
        if (!config && [error.domain isEqualToString:NSPOSIXErrorDomain] && error.code == ENOENT) config = AVSCanonicalConfig(nil);
        else if (!config) os_log_error(Log(), "SpringBoard config unavailable (%{public}@:%ld)", error.domain, (long)error.code);
        dispatch_async(dispatch_get_main_queue(), ^{ MenuConfig = config; });
    };
    if (notify_register_dispatch(AVS_CHANGED, &SettingsToken, queue, ^(__unused int token) { reload(); }) != NOTIFY_STATUS_OK)
        os_log_error(Log(), "Settings notification unavailable; menu settings require respring");
    dispatch_async(queue, reload);
    os_log(Log(), "SpringBoard shortcut selectors matched");
}
