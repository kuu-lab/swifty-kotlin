#include "../BridgeSupport.h"

extern uint8_t kswiftk_lean_step_delegate_braces(uint8_t flags, uint8_t previous, uint8_t current,
                                                 uint8_t options);
int32_t kswiftk_lean_parser_step_delegate_braces(uint8_t flags, uint8_t previous, uint8_t current,
                                                uint8_t options) {
    if (!kswiftk_lean_bridge_prepare_thread()) {
        return -1;
    }
    return kswiftk_lean_step_delegate_braces(flags, previous, current, options);
}

