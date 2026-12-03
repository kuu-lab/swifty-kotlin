#include "../BridgeSupport.h"

extern uint8_t kswiftk_lean_type_ref_argument_step(uint8_t phase, uint8_t kind);
int32_t kswiftk_lean_parser_type_ref_argument_step(uint8_t phase, uint8_t kind) {
    if (!kswiftk_lean_bridge_prepare_thread()) {
        return -1;
    }
    return kswiftk_lean_type_ref_argument_step(phase, kind);
}

