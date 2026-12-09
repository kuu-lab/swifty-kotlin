#include "../BridgeSupport.h"

extern size_t kswiftk_lean_skip_template_quoted_literal(size_t buffer, size_t count, size_t start);

uint8_t kswiftk_lean_template_quoted_literal_byte_at(size_t buffer, size_t index) {
    return ((const uint8_t *)buffer)[index];
}

size_t kswiftk_lean_parser_skip_template_quoted_literal(const uint8_t *buffer, size_t count, size_t start) {
    if (!kswiftk_lean_bridge_prepare_thread()) return SIZE_MAX;
    return kswiftk_lean_skip_template_quoted_literal((size_t)buffer, count, start);
}
