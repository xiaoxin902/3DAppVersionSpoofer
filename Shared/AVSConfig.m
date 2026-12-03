#import "AVSConfig.h"
#import <sys/stat.h>
#import <fcntl.h>
#import <unistd.h>
#import <errno.h>
#import <notify.h>
#import <dlfcn.h>

NSString * const AVSAppVersion = @"appVersionToSpoof";
NSString * const AVSiOSVersion = @"iosVersionToSpoof";
NSString * const AVSEnabled = @"isTweakEnabled";
NSString * const AVSMenuEnabled = @"is3DMenu";
static NSString * const Apps = @"appsByBundleID";
static const size_t MaxBytes = 1024 * 1024;

static NSError *FileError(int code) {
    return [NSError errorWithDomain:NSPOSIXErrorDomain code:code userInfo:nil];
}

NSString *AVSNormalizeVersion(id value) {
    if (![value isKindOfClass:NSString.class] || [value length] > 64) return nil;
    NSString *s = [[value stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet]
                   stringByReplacingOccurrencesOfString:@"," withString:@"."];
    if (s.length == 0 || [s isEqualToString:@"0"]) return nil;
    BOOL digit = NO;
    for (NSUInteger i=0; i<s.length; i++) {
        unichar ch = [s characterAtIndex:i];
        if (ch >= '0' && ch <= '9') digit = YES;
        else if (ch == '.' && digit) digit = NO;
        else return nil;
    }
    return digit ? s : nil;
}

BOOL AVSValidBundleID(id value) {
    if (![value isKindOfClass:NSString.class] || [value length] > 255) return NO;
    NSArray *parts = [value componentsSeparatedByString:@"."];
    if (parts.count < 2) return NO;
    for (NSString *part in parts) {
        if (!part.length) return NO;
        for (NSUInteger i=0; i<part.length; i++) {
            unichar c = [part characterAtIndex:i];
            if (!((c>='0' && c<='9') || (c>='A' && c<='Z') || (c>='a' && c<='z') || c=='-')) return NO;
        }
    }
    return YES;
}

BOOL AVSSetting(NSDictionary *config, NSString *key) {
    id value = config[key];
    return [value isKindOfClass:NSNumber.class] ? [value boolValue] : YES;
}

static NSDictionary *CleanRecord(id src) {
    if (![src isKindOfClass:NSDictionary.class]) return @{};
    NSMutableDictionary *out = [NSMutableDictionary dictionary];
    for (NSString *key in @[AVSAppVersion, AVSiOSVersion]) {
        NSString *value = AVSNormalizeVersion(src[key]);
        if (value) out[key] = value;
    }
    return [out copy];
}

NSDictionary *AVSCanonicalConfig(NSDictionary *config) {
    NSMutableDictionary *apps = [NSMutableDictionary dictionary];
    id current = config[Apps];
    if ([current isKindOfClass:NSDictionary.class]) {
        for (id bundleID in current) {
            if (!AVSValidBundleID(bundleID)) continue;
            NSDictionary *record = CleanRecord(current[bundleID]);
            if (record.count) apps[bundleID] = record;
        }
    } else if (!current) {
        // Legacy executable-keyed records are trusted only with an explicit bundle ID.
        NSMutableSet *seen = [NSMutableSet set];
        NSMutableSet *ambiguous = [NSMutableSet set];
        for (id key in config) {
            id entry = config[key];
            if (![entry isKindOfClass:NSDictionary.class]) continue;
            id bundleID = entry[@"appBundle"];
            if (!AVSValidBundleID(bundleID)) continue;
            if ([seen containsObject:bundleID]) {
                [ambiguous addObject:bundleID];
                [apps removeObjectForKey:bundleID];
                continue;
            }
            [seen addObject:bundleID];
            NSDictionary *record = CleanRecord(entry);
            if (record.count) apps[bundleID] = record;
        }
        // Old direct app entries take precedence for the app-version field. "0"
        // still does not mask a valid executable record, matching the old hook.
        for (id key in config) {
            if (!AVSValidBundleID(key) || [ambiguous containsObject:key]) continue;
            NSString *v = AVSNormalizeVersion(config[key]);
            if (!v) continue;
            NSMutableDictionary *record = [apps[key] mutableCopy] ?: [NSMutableDictionary dictionary];
            record[AVSAppVersion] = v;
            apps[key] = [record copy];
        }
    }
    return @{Apps:[apps copy], AVSEnabled:@(AVSSetting(config, AVSEnabled)), AVSMenuEnabled:@(AVSSetting(config, AVSMenuEnabled))};
}

NSDictionary *AVSVersions(NSDictionary *config, NSString *bundleID) {
    if (!AVSValidBundleID(bundleID)) return @{};
    // All production reads return a canonical snapshot. Do not scan other apps on the UI thread.
    return config[Apps][bundleID] ?: @{};
}

NSString *AVSBootstrapPath(NSString *path) {
#ifdef APELIN_BOOTSTRAP_ROOTHIDE
    static const char anchor = 0;
    Dl_info info;
    if (!dladdr(&anchor, &info) || !info.dli_fname) return nil;
    NSArray *parts = [@(info.dli_fname) componentsSeparatedByString:@"/"];
    for (NSUInteger i=0; i<parts.count; i++) {
        if ([parts[i] hasPrefix:@".jbroot-"])
            return [[[parts subarrayWithRange:NSMakeRange(0,i+1)] componentsJoinedByString:@"/"] stringByAppendingString:path];
    }
    return nil;
#else
    return [@"/var/jb" stringByAppendingString:path];
#endif
}

static NSString *ConfigPath(void) {
    return AVSBootstrapPath(@"/var/mobile/Library/Preferences/" @AVS_PACKAGE_ID @".plist");
}

static NSDictionary *ReadFile(NSString *path, NSError **error) {
    if (!path) { if (error) *error = FileError(ENOTSUP); return nil; }
    int fd = open(path.fileSystemRepresentation, O_RDONLY | O_CLOEXEC | O_NOFOLLOW | O_NONBLOCK);
    if (fd < 0) { if (error) *error = FileError(errno); return nil; }
    struct stat st;
    int issue = 0;
    if (fstat(fd, &st) < 0) issue = errno;
    else if (!S_ISREG(st.st_mode) || st.st_size <= 0 || (uint64_t)st.st_size > MaxBytes) issue = EINVAL;
    NSMutableData *data = issue ? nil : [NSMutableData dataWithLength:(NSUInteger)st.st_size];
    size_t pos = 0;
    while (pos < data.length) {
        ssize_t n = read(fd, (uint8_t *)data.mutableBytes + pos, data.length - pos);
        if (n < 0 && errno == EINTR) continue;
        if (n <= 0) { issue = n < 0 ? errno : EIO; break; }
        pos += (size_t)n;
    }
    close(fd);
    if (issue) { if (error) *error = FileError(issue); return nil; }
    id plist = [NSPropertyListSerialization propertyListWithData:data options:NSPropertyListImmutable format:NULL error:error];
    if ([plist isKindOfClass:NSDictionary.class]) return plist;
    if (plist && error) *error = FileError(EINVAL);
    return nil;
}

static BOOL Missing(NSError *error) {
    return [error.domain isEqualToString:NSPOSIXErrorDomain] && error.code == ENOENT;
}

NSDictionary *AVSReadConfig(BOOL allowStockMigration, NSError **error) {
    NSError *failure = nil;
    NSDictionary *config = ReadFile(ConfigPath(), &failure);
    if (!config && allowStockMigration && Missing(failure)) {
        failure = nil;
        config = ReadFile(@"/var/mobile/Library/Preferences/" @AVS_PACKAGE_ID @".plist", &failure);
    }
    if (error) *error = failure;
    return config ? AVSCanonicalConfig(config) : nil;
}

static BOOL UpdateConfig(BOOL reset, void (^change)(NSMutableDictionary *), NSError **error) {
    NSString *path = ConfigPath();
    if (!path) { if (error) *error = FileError(ENOTSUP); return NO; }
    // Cooperating writers hold the same sidecar lock across read/modify/replace.
    NSString *lock = [path stringByAppendingString:@".lock"];
    int fd = open(lock.fileSystemRepresentation, O_WRONLY | O_CREAT | O_CLOEXEC | O_NOFOLLOW | O_NONBLOCK, 0600);
    if (fd < 0) { if (error) *error = FileError(errno); return NO; }
    BOOL ok = NO;
    NSError *failure = nil;
    if (flock(fd, LOCK_EX | LOCK_NB) < 0) failure = FileError(errno);
    else {
        NSDictionary *old = reset ? nil : AVSReadConfig(YES, &failure);
        if (reset || old || Missing(failure)) {
            failure = nil;
            NSMutableDictionary *config = [AVSCanonicalConfig(old) mutableCopy];
            if (change) change(config);
            NSData *data = [NSPropertyListSerialization dataWithPropertyList:config format:NSPropertyListBinaryFormat_v1_0 options:0 error:&failure];
            if (data.length > MaxBytes) failure = FileError(EFBIG);
            else if (data) {
                ok = [data writeToFile:path options:NSDataWritingAtomic error:&failure];
            }
        }
    }
    close(fd);
    if (error) *error = failure;
    if (ok) notify_post(AVS_CHANGED);
    return ok;
}

BOOL AVSWriteVersions(NSString *bundleID, NSDictionary *changes, NSError **error) {
    if (!AVSValidBundleID(bundleID)) { if (error) *error = FileError(EINVAL); return NO; }
    for (id key in changes) {
        id value = changes[key];
        if ((![key isEqual:AVSAppVersion] && ![key isEqual:AVSiOSVersion]) ||
            (![value isKindOfClass:NSString.class] ||
             (![[value stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet] isEqual:@""] &&
              ![value isEqual:@"0"] && !AVSNormalizeVersion(value)))) {
            if (error) *error = FileError(EINVAL);
            return NO;
        }
    }
    return UpdateConfig(NO, ^(NSMutableDictionary *config) {
        NSMutableDictionary *apps = [config[Apps] mutableCopy];
        NSMutableDictionary *record = [apps[bundleID] mutableCopy] ?: [NSMutableDictionary dictionary];
        for (NSString *key in changes) record[key] = AVSNormalizeVersion(changes[key]);
        apps[bundleID] = record.count ? record : nil;
        config[Apps] = apps;
    }, error);
}

BOOL AVSWriteSetting(NSString *key, id value, NSError **error) {
    if ((![key isEqual:AVSEnabled] && ![key isEqual:AVSMenuEnabled]) || ![value isKindOfClass:NSNumber.class]) {
        if (error) *error = FileError(EINVAL);
        return NO;
    }
    return UpdateConfig(NO, ^(NSMutableDictionary *config) { config[key] = @([value boolValue]); }, error);
}

BOOL AVSResetConfig(NSError **error) { return UpdateConfig(YES, nil, error); }
