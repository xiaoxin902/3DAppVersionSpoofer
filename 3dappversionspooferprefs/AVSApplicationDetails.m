#import "AVSApplicationDetails.h"
#import "../Shared/AVSConfig.h"
#import "../Shared/AVSLocalization.h"
#import <errno.h>

static NSString *Text(NSString *key) {
    static NSBundle *strings;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ strings = AVSStringsBundle([NSBundle bundleForClass:AVSApplicationDetails.class]); });
    return AVSLocalized(strings, key);
}

@interface PSListController (AVSIncomingSpecifier)
- (PSSpecifier *)specifier;
@end

@interface PSSpecifier (AVSButtonAction)
- (void)setButtonAction:(SEL)action;
@end

@implementation AVSApplicationDetails
- (NSString *)avsBundleID {
    PSSpecifier *src = [self specifier];
    id appID = [src propertyForKey:@"applicationIdentifier"] ?: src.identifier;
    if (!AVSValidBundleID(appID) || [appID isEqual:@"com.apple.Preferences"] || [appID isEqual:@"com.apple.springboard"]) return nil;
    return appID;
}

- (NSArray *)specifiers {
    if (_specifiers) return _specifiers;
    NSString *bundleID = [self avsBundleID];
    if (!bundleID) {
        _specifiers = [NSMutableArray arrayWithObject:[PSSpecifier groupSpecifierWithName:Text(@"Unsupported application")]];
        return _specifiers;
    }
    PSSpecifier *group = [PSSpecifier groupSpecifierWithName:bundleID];
    [group setProperty:Text(@"Leave either field blank to use its original value. Force-quit and reopen the app after editing.") forKey:@"footerText"];
    _specifiers = [NSMutableArray arrayWithObject:group];
    NSArray *keys = @[AVSAppVersion, AVSiOSVersion];
    NSArray *labels = @[Text(@"App Version"), Text(@"iOS Version (UIDevice)")];
    for (NSUInteger i=0; i<keys.count; i++) {
        PSSpecifier *field = [PSSpecifier preferenceSpecifierNamed:labels[i] target:self set:@selector(avsWrite:specifier:) get:@selector(avsRead:) detail:Nil cell:PSEditTextCell edit:Nil];
        [field setProperty:keys[i] forKey:@"key"];
        [field setProperty:Text(@"Default") forKey:@"placeholder"];
        [_specifiers addObject:field];
    }
    PSSpecifier *reset = [PSSpecifier preferenceSpecifierNamed:Text(@"Restore Defaults") target:self set:NULL get:NULL detail:Nil cell:PSButtonCell edit:Nil];
    if ([reset respondsToSelector:@selector(setButtonAction:)]) {
        [reset setButtonAction:@selector(avsReset:)];
        [_specifiers addObject:reset];
    }
    return _specifiers;
}

- (id)avsRead:(PSSpecifier *)specifier {
    return AVSVersions(AVSReadConfig(YES, NULL), [self avsBundleID])[[specifier propertyForKey:@"key"]] ?: @"";
}

- (void)avsWrite:(id)value specifier:(PSSpecifier *)specifier {
    NSError *error = nil;
    NSString *key = [specifier propertyForKey:@"key"];
    if (![key isEqual:AVSAppVersion] && ![key isEqual:AVSiOSVersion]) return;
    if (!AVSWriteVersions([self avsBundleID], @{key:value ?: @""}, &error)) {
        [self reloadSpecifier:specifier];
        [self avsShowError:error];
    }
}

- (void)avsReset:(__unused PSSpecifier *)specifier {
    NSError *error = nil;
    if (AVSWriteVersions([self avsBundleID], @{AVSAppVersion:@"", AVSiOSVersion:@""}, &error)) [self reloadSpecifiers];
    else [self avsShowError:error];
}

- (void)avsShowError:(NSError *)error {
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:Text(@"Could Not Save") message:([error.domain isEqual:NSPOSIXErrorDomain] && error.code == EINVAL ? Text(@"Use a version such as 17.2.1, or leave the field blank to use its original value.") : error.localizedDescription) preferredStyle:UIAlertControllerStyleAlert];
    [alert addAction:[UIAlertAction actionWithTitle:Text(@"OK") style:UIAlertActionStyleCancel handler:nil]];
    [self presentViewController:alert animated:YES completion:nil];
}
@end
