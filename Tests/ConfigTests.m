#import "../Shared/AVSConfig.h"
#import "../Shared/AVSLocalization.h"
#import <assert.h>
#import <stdio.h>

int main(void) {
    @autoreleasepool {
        assert([AVSNormalizeVersion(@" 1,2.3 ") isEqual:@"1.2.3"]);
        for (id bad in @[@0, @YES, @{}, @[], @"0", @"", @"1..2", @".1", @"1.", @"v2", @"2\n3"])
            assert(AVSNormalizeVersion(bad) == nil);
        assert(AVSValidBundleID(@"com.example.Test-app"));
        for (id bad in @[@0, @"Executable", @"com..app", @"../com.test", @"com.test/other"])
            assert(!AVSValidBundleID(bad));
        NSDictionary *legacy = @{@"com.example.app":@"9.1",
                                 @"Executable":@{@"appBundle":@"com.example.app", AVSAppVersion:@"3.2", AVSiOSVersion:@"17,2", @"ExperimentalSpoof":@YES},
                                 @"Unsafe":@{AVSAppVersion:@"100"},
                                 @"com.example.unrelated":@[@"bad"], AVSEnabled:@NO, AVSMenuEnabled:@[]};
        NSDictionary *canonical = AVSCanonicalConfig(legacy);
        NSDictionary *app = AVSVersions(canonical, @"com.example.app");
        assert([app[AVSAppVersion] isEqual:@"9.1"] && [app[AVSiOSVersion] isEqual:@"17.2"]);
        assert(app[@"ExperimentalSpoof"] == nil && canonical[@"Unsafe"] == nil);
        assert(!AVSSetting(canonical, AVSEnabled) && AVSSetting(canonical, AVSMenuEnabled));
        assert(AVSVersions(canonical, @"com.example.unrelated").count == 0);
        assert([canonical isEqual:AVSCanonicalConfig(canonical)]);
        assert([AVSVersions(AVSCanonicalConfig(@{@"Executable":legacy[@"Executable"], @"com.example.app":@"0"}), @"com.example.app")[AVSAppVersion] isEqual:@"3.2"]);
        assert(AVSVersions(AVSCanonicalConfig(@{@"Executable":legacy[@"Executable"], @"Duplicate":legacy[@"Executable"], @"com.example.app":@"9.1"}), @"com.example.app").count == 0);
        assert(AVSVersions(AVSCanonicalConfig(@{@"appsByBundleID":@{}, @"com.example.app":@"9.1"}), @"com.example.app").count == 0);
        NSDictionary *iosOnly = AVSCanonicalConfig(@{@"appsByBundleID":@{@"com.example.app":@{AVSAppVersion:@"", AVSiOSVersion:@"17.2"}}});
        assert([AVSVersions(iosOnly, @"com.example.app") isEqual:@{AVSiOSVersion:@"17.2"}]);
        NSDictionary *appOnly = AVSCanonicalConfig(@{@"appsByBundleID":@{@"com.example.app":@{AVSAppVersion:@"9.1", AVSiOSVersion:@"0"}}});
        assert([AVSVersions(appOnly, @"com.example.app") isEqual:@{AVSAppVersion:@"9.1"}]);
        NSBundle *resources = [NSBundle bundleWithPath:[NSFileManager.defaultManager.currentDirectoryPath stringByAppendingPathComponent:@"layout/Library/Application Support/3DAppVersionSpoofer.bundle"]];
        NSBundle *zh = AVSStringsBundleForLanguages(resources, @[@"zh-Hans-CN"]);
        NSBundle *en = AVSStringsBundleForLanguages(resources, @[@"en-US"]);
        assert([AVSLocalized(zh, @"Spoof App Version") isEqual:@"修改应用版本"]);
        assert([AVSLocalized(en, @"Spoof App Version") isEqual:@"Spoof App Version"]);
        assert([AVSLocalized(zh, @"Untranslated") isEqual:@"Untranslated"]);
        puts("Config and localization tests passed");
    }
    return 0;
}
