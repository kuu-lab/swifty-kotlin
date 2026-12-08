#include "../BridgeSupport.h"

extern uint64_t kswiftk_lean_lexer_trivia_scan(size_t base, size_t count, size_t start);

uint8_t kswiftk_lean_lexer_trivia_byte(size_t base, size_t count, size_t index) {
    return index < count ? ((const uint8_t *)base)[index] : 0;
}

uint64_t kswiftk_lean_parser_lexer_trivia(const uint8_t *bytes, size_t count, size_t start) {
    // Lean returns the end offset in the high 61 bits and the trivia kind in the low 3 bits.
    if ((bytes == NULL && count != 0) || start > count || count > (UINT64_MAX >> 3) ||
        !kswiftk_lean_bridge_prepare_thread()) {
        return UINT64_MAX;
    }
    return kswiftk_lean_lexer_trivia_scan((size_t)bytes, count, start);
}
