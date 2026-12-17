// mysupermarket_ios/src/entry.mm
#import <UIKit/UIKit.h>
#import "menu_ui.h"
#include "il2cpp_bridge.hpp"

__attribute__((constructor))
static void kun_mysupermarket_init(void) {
    @autoreleasepool {
        [[NSNotificationCenter defaultCenter]
            addObserverForName:UIApplicationDidFinishLaunchingNotification
                        object:nil
                         queue:[NSOperationQueue mainQueue]
                    usingBlock:^(NSNotification * _Nonnull note) {
            (void)note;
            dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(2.0 * NSEC_PER_SEC)),
                           dispatch_get_main_queue(), ^{
                mysupermarket::Il2CppBridge::shared().initialize();
                [[KunMenuController shared] installOverlay];
            });
        }];
    }
}
