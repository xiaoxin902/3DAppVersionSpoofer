#import "Tweak.h"

__attribute__((constructor)) static void AVSApelinEntry(void) {
    AVSStart();
}
