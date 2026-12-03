#include "../BridgeSupport.h"

extern uint8_t kswiftk_lean_can_start_expression(uint8_t token);

uint8_t kswiftk_lean_parser_can_start_expression(uint8_t token) {
    if (!kswiftk_lean_bridge_prepare_thread()) { return UINT8_MAX; }
    return kswiftk_lean_can_start_expression(token);
}
