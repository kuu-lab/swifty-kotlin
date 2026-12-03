#include "../BridgeSupport.h"

extern uint64_t kswiftk_lean_numeric_literal_scan_header(size_t buffer, size_t count, size_t start, size_t cursor0);
extern uint64_t kswiftk_lean_numeric_literal_scan_diag(size_t buffer, size_t count, size_t start, size_t cursor0, size_t index);

uint8_t kswiftk_lean_numeric_literal_byte_at(size_t buffer, size_t index) {
    return ((const uint8_t *)buffer)[index];
}

uint64_t kswiftk_lean_parser_numeric_literal_scan_header(const uint8_t *buffer, size_t count, size_t start, size_t cursor0) {
    if (!kswiftk_lean_bridge_prepare_thread()) return UINT64_MAX;
    return kswiftk_lean_numeric_literal_scan_header((size_t)buffer, count, start, cursor0);
}

uint64_t kswiftk_lean_parser_numeric_literal_scan_diag(const uint8_t *buffer, size_t count, size_t start, size_t cursor0, size_t index) {
    if (!kswiftk_lean_bridge_prepare_thread()) return UINT64_MAX;
    return kswiftk_lean_numeric_literal_scan_diag((size_t)buffer, count, start, cursor0, index);
}
