#include "../BridgeSupport.h"

extern uint64_t kswiftk_lean_subtype_decomposition_decide(uint64_t flags);

uint64_t kswiftk_lean_parser_subtype_decomposition_decide(uint64_t flags) {
    if (!kswiftk_lean_bridge_prepare_thread()) {
        return UINT64_MAX;
    }
    return kswiftk_lean_subtype_decomposition_decide(flags);
}
