#pragma once
#import <Foundation/Foundation.h>

// Select the plugin's localization explicitly; the host bundle may not
// support the device language. The call-site key is also the English fallback.
static inline NSBundle *AVSStringsBundleForLanguages(NSBundle *resourceBundle, NSArray<NSString *> *preferences) {
    if (!resourceBundle) return nil;
    NSArray *languages = [NSBundle preferredLocalizationsFromArray:@[@"en", @"zh-Hans"]
                                                   forPreferences:preferences];
    NSString *language = languages.firstObject ?: @"en";
    NSURL *url = [resourceBundle.resourceURL URLByAppendingPathComponent:[language stringByAppendingPathExtension:@"lproj"] isDirectory:YES];
    return url ? [NSBundle bundleWithURL:url] : nil;
}

static inline NSBundle *AVSStringsBundle(NSBundle *resourceBundle) {
    return AVSStringsBundleForLanguages(resourceBundle, NSLocale.preferredLanguages);
}

static inline NSString *AVSLocalized(NSBundle *stringsBundle, NSString *key) {
    if (!key.length) return key;
    return [stringsBundle localizedStringForKey:key value:key table:@"AVS"] ?: key;
}
