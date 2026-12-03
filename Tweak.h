#pragma once
#import <UIKit/UIKit.h>
#import "Shared/AVSConfig.h"

// Shared entry point; Theos and Apelin differ only in their constructors.
void AVSStart(void);

@interface SBIconView : UIView
- (NSURL *)applicationBundleURLForShortcuts;
@end

@interface SBSApplicationShortcutItem : NSObject
@property (nonatomic, copy) NSString *type;
@property (nonatomic, copy) NSString *localizedTitle;
@end
