#include "../BridgeSupport.h"

extern uint64_t kswiftk_lean_safe_member_call_strategy(uint64_t flags);

uint64_t kswiftk_lean_parser_safe_member_call_strategy(uint64_t flags) {
    if (!kswiftk_lean_bridge_prepare_thread()) {
        return UINT64_MAX;
    }
    return kswiftk_lean_safe_member_call_strategy(flags);
}
