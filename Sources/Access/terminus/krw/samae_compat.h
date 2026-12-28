#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

// Samae compatibility surface kept on top of the current Terminus engine.
// Terminus no longer selects static device profiles, but Samae still needs
// the process/sandbox offsets to issue its sandbox-extension tokens.
typedef struct {
    uint64_t allproc;
    uint32_t procPidOffset;
    uint32_t procROOffset;
    uint32_t procROCredOffset;
    uint32_t credLabelOffset;
    uint32_t labelSandboxOffset;
} KRWProcessLayout;

FOUNDATION_EXPORT BOOL krw_process_layout(KRWProcessLayout *layout);

// Zero exactly one aligned qword through the active carrier. On socket
// targets this uses the socket; on ANE targets it uses the zero-only carrier.
FOUNDATION_EXPORT int krw_kzero64(uint64_t kaddr);

NS_ASSUME_NONNULL_END
