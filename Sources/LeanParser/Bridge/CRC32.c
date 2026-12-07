#include "../BridgeSupport.h"

extern uint32_t kswiftk_lean_crc32_resume(size_t context, size_t count, uint32_t checksum);

uint8_t kswiftk_lean_crc32_read_byte(size_t context, size_t index) {
    return ((const uint8_t *)context)[index];
}

uint64_t kswiftk_lean_parser_crc32_resume(const uint8_t *bytes, size_t count, uint32_t checksum) {
    if ((count != 0 && bytes == NULL) || !kswiftk_lean_bridge_prepare_thread()) {
        return UINT64_MAX;
    }
    return kswiftk_lean_crc32_resume((size_t)bytes, count, checksum);
}
