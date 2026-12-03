#include "../BridgeSupport.h"

extern uint8_t kswiftk_lean_postfix_dispatch(uint8_t current, uint8_t next, uint8_t second);
extern uint8_t kswiftk_lean_postfix_suffix_start(uint8_t current);

uint8_t kswiftk_lean_parser_postfix_dispatch(uint8_t current, uint8_t next, uint8_t second) {
    if (!kswiftk_lean_bridge_prepare_thread()) {
        return UINT8_MAX;
    }
    return kswiftk_lean_postfix_dispatch(current, next, second);
}

uint8_t kswiftk_lean_parser_postfix_suffix_start(uint8_t current) {
    if (!kswiftk_lean_bridge_prepare_thread()) {
        return UINT8_MAX;
    }
    return kswiftk_lean_postfix_suffix_start(current);
}
