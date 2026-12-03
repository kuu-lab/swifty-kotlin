#include "../BridgeSupport.h"

extern uint64_t kswiftk_lean_backticked_identifier_scan(size_t context, size_t count);

uint8_t kswiftk_lean_backticked_identifier_byte_at(size_t context, size_t offset) {
    return ((const uint8_t *)context)[offset];
}

uint64_t kswiftk_lean_parser_backticked_identifier(const uint8_t *body, size_t count) {
    if (!kswiftk_lean_bridge_prepare_thread()) {
        return UINT64_MAX;
    }
    // The scan reads indices below count and does not retain the borrowed buffer.
    return kswiftk_lean_backticked_identifier_scan((size_t)body, count);
}

