#include "../BridgeSupport.h"

extern uint64_t kswiftk_lean_local_slot_allocate(uint64_t next_slot, uint64_t width);

uint64_t kswiftk_lean_parser_local_slot_allocate(uint64_t next_slot, uint64_t width) {
    if (!kswiftk_lean_bridge_prepare_thread()) {
        return UINT64_MAX;
    }
    return kswiftk_lean_local_slot_allocate(next_slot, width);
}
