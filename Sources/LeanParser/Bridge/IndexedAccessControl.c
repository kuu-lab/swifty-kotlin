#include "../BridgeSupport.h"

extern uint64_t kswiftk_lean_indexed_access_step(uint8_t stage, uint8_t atClose, uint8_t atComma, uint8_t parseSucceeded, uint8_t hasIndices);

uint64_t kswiftk_lean_parser_indexed_access_step(uint8_t stage, uint8_t atClose, uint8_t atComma, uint8_t parseSucceeded, uint8_t hasIndices) {
    if (!kswiftk_lean_bridge_prepare_thread()) { return UINT64_MAX; }
    return kswiftk_lean_indexed_access_step(stage, atClose, atComma, parseSucceeded, hasIndices);
}
