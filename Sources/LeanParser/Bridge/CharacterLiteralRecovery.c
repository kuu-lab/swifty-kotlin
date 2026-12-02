#include "../BridgeSupport.h"

extern uint64_t kswiftk_lean_character_literal_recovery_from_bytes(size_t buffer, size_t count);

uint8_t kswiftk_lean_character_literal_byte_at(size_t buffer, size_t index) {
    return ((const uint8_t *)buffer)[index];
}

uint64_t kswiftk_lean_character_literal_recovery(const uint8_t *buffer, size_t count) {
    if (!kswiftk_lean_bridge_prepare_thread()) return UINT64_MAX;
    return kswiftk_lean_character_literal_recovery_from_bytes((size_t)buffer, count);
}

