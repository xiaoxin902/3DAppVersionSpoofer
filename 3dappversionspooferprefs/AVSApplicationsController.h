#import "AVSRootListController.h"
#if __has_include(<AltList/ATLApplicationListSubcontrollerController.h>)
#import <AltList/ATLApplicationListSubcontrollerController.h>
#else
// Apelin links only this class symbol. Behavior comes from installed AltList.
@interface ATLApplicationListSubcontrollerController : PSListController
@end
#endif

@interface AVSApplicationsController : ATLApplicationListSubcontrollerController
@end
