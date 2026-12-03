#import "AVSRootListController.h"
#import "../Shared/AVSConfig.h"
#import "../Shared/AVSLocalization.h"
#import <errno.h>

static NSString *Text(NSString *key) {
    static NSBundle *strings;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ strings = AVSStringsBundle([NSBundle bundleForClass:AVSRootListController.class]); });
    return AVSLocalized(strings, key);
}

@implementation AVSRootListController
- (NSArray *)specifiers {
    if (!_specifiers) {
        _specifiers = [self loadSpecifiersFromPlistName:@"Root" target:self];
        for (PSSpecifier *specifier in _specifiers) {
            if (specifier.name.length) specifier.name = Text(specifier.name);
            id footer = [specifier propertyForKey:@"footerText"];
            if ([footer isKindOfClass:NSString.class]) [specifier setProperty:Text(footer) forKey:@"footerText"];
        }
    }
    return _specifiers;
}

- (id)readPreferenceValue:(PSSpecifier *)specifier {
    NSString *key = [specifier propertyForKey:@"key"];
    return @(AVSSetting(AVSReadConfig(YES, NULL), key));
}

- (void)setPreferenceValue:(id)value specifier:(PSSpecifier *)specifier {
    NSError *error = nil;
    if (!AVSWriteSetting([specifier propertyForKey:@"key"], value, &error)) {
        [self reloadSpecifier:specifier];
        [self avsShowMessage:Text(@"Could Not Save") detail:error.localizedDescription];
    }
}

- (void)avsShowMessage:(NSString *)title detail:(NSString *)detail {
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:title message:detail preferredStyle:UIAlertControllerStyleAlert];
    [alert addAction:[UIAlertAction actionWithTitle:Text(@"OK") style:UIAlertActionStyleCancel handler:nil]];
    [self presentViewController:alert animated:YES completion:nil];
}

- (void)defaultsettings:(__unused PSSpecifier *)specifier {
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:Text(@"Restore Defaults?") message:Text(@"This clears both versions for all apps and restores both switches. Relaunch affected apps afterward.") preferredStyle:UIAlertControllerStyleAlert];
    [alert addAction:[UIAlertAction actionWithTitle:Text(@"Cancel") style:UIAlertActionStyleCancel handler:nil]];
    __weak typeof(self) weakSelf = self;
    [alert addAction:[UIAlertAction actionWithTitle:Text(@"Restore") style:UIAlertActionStyleDestructive handler:^(__unused UIAlertAction *action) {
        NSError *error = nil;
        if (AVSResetConfig(&error)) [weakSelf reloadSpecifiers];
        else dispatch_after(dispatch_time(DISPATCH_TIME_NOW, NSEC_PER_SEC / 2), dispatch_get_main_queue(), ^{
            [weakSelf avsShowMessage:Text(@"Could Not Reset") detail:error.localizedDescription];
        });
    }]];
    [self presentViewController:alert animated:YES completion:nil];
}

- (void)openTwitter { [self avsOpen:@"https://www.twitter.com/omrkujman"]; }
- (void)donationLink { [self avsOpen:@"https://www.paypal.me/0xkuj"]; }
- (void)openGithub { [self avsOpen:@"https://github.com/0xkuj/3DAppVersionSpoofer"]; }
- (void)avsOpen:(NSString *)url { [UIApplication.sharedApplication openURL:[NSURL URLWithString:url] options:@{} completionHandler:nil]; }
@end
