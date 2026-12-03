#pragma once
#import <Foundation/Foundation.h>

#define AVS_PACKAGE_ID "com.0xkuj.3dappversionspoofer"
#define AVS_CHANGED AVS_PACKAGE_ID ".settingschanged"
FOUNDATION_EXPORT NSString * const AVSAppVersion;
FOUNDATION_EXPORT NSString * const AVSiOSVersion;
FOUNDATION_EXPORT NSString * const AVSEnabled;
FOUNDATION_EXPORT NSString * const AVSMenuEnabled;

NSString *AVSNormalizeVersion(id value);
BOOL AVSValidBundleID(id value);
BOOL AVSSetting(NSDictionary *config, NSString *key);
NSDictionary *AVSVersions(NSDictionary *config, NSString *bundleID);
NSDictionary *AVSCanonicalConfig(NSDictionary *config);
// Only privileged UI hosts opt into legacy stock migration; sandboxed apps never do.
NSDictionary *AVSReadConfig(BOOL allowStockMigration, NSError **error);
NSString *AVSBootstrapPath(NSString *path);
BOOL AVSWriteVersions(NSString *bundleID, NSDictionary *changes, NSError **error);
BOOL AVSWriteSetting(NSString *key, id value, NSError **error);
BOOL AVSResetConfig(NSError **error);
