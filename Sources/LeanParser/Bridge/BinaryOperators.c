#include "../BridgeSupport.h"

extern uint8_t kswiftk_lean_binary_operator(uint8_t token, uint8_t identifier);
extern uint8_t kswiftk_lean_binary_precedence(uint8_t operator);
extern uint8_t kswiftk_lean_binary_right_associative(uint8_t operator);

uint8_t kswiftk_lean_parser_binary_operator(uint8_t token, uint8_t identifier) {
    if (!kswiftk_lean_bridge_prepare_thread()) { return UINT8_MAX; }
    return kswiftk_lean_binary_operator(token, identifier);
}

uint8_t kswiftk_lean_parser_binary_precedence(uint8_t operator) {
    if (!kswiftk_lean_bridge_prepare_thread()) { return UINT8_MAX; }
    return kswiftk_lean_binary_precedence(operator);
}

uint8_t kswiftk_lean_parser_binary_right_associative(uint8_t operator) {
    if (!kswiftk_lean_bridge_prepare_thread()) { return UINT8_MAX; }
    return kswiftk_lean_binary_right_associative(operator);
}
