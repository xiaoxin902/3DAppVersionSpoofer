#import "AVSRootListController.h"
#import "../Shared/AVSConfig.h"

@implementation AVSRootListController
- (NSArray *)specifiers {
    if (!_specifiers) _specifiers = [self loadSpecifiersFromPlistName:@"Root" target:self];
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
        [self avsShowMessage:@"Could Not Save" detail:error.localizedDescription];
    }
}

- (void)avsShowMessage:(NSString *)title detail:(NSString *)detail {
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:title message:detail preferredStyle:UIAlertControllerStyleAlert];
    [alert addAction:[UIAlertAction actionWithTitle:@"OK" style:UIAlertActionStyleCancel handler:nil]];
    [self presentViewController:alert animated:YES completion:nil];
}

- (void)defaultsettings:(__unused PSSpecifier *)specifier {
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:@"Restore Defaults?" message:@"This clears both versions for all apps and restores both switches. Relaunch affected apps afterward." preferredStyle:UIAlertControllerStyleAlert];
    [alert addAction:[UIAlertAction actionWithTitle:@"Cancel" style:UIAlertActionStyleCancel handler:nil]];
    __weak typeof(self) weakSelf = self;
    [alert addAction:[UIAlertAction actionWithTitle:@"Restore" style:UIAlertActionStyleDestructive handler:^(__unused UIAlertAction *action) {
        NSError *error = nil;
        if (AVSResetConfig(&error)) [weakSelf reloadSpecifiers];
        else dispatch_after(dispatch_time(DISPATCH_TIME_NOW, NSEC_PER_SEC / 2), dispatch_get_main_queue(), ^{
            [weakSelf avsShowMessage:@"Could Not Reset" detail:error.localizedDescription];
        });
    }]];
    [self presentViewController:alert animated:YES completion:nil];
}

- (void)openTwitter { [self avsOpen:@"https://www.twitter.com/omrkujman"]; }
- (void)donationLink { [self avsOpen:@"https://www.paypal.me/0xkuj"]; }
- (void)openGithub { [self avsOpen:@"https://github.com/0xkuj/3DAppVersionSpoofer"]; }
- (void)avsOpen:(NSString *)url { [UIApplication.sharedApplication openURL:[NSURL URLWithString:url] options:@{} completionHandler:nil]; }
@end
