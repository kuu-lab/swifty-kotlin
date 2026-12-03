#include "../BridgeSupport.h"

extern uint64_t kswiftk_lean_raw_string_quote_body_length(uint64_t length);

uint64_t kswiftk_lean_parser_raw_string_quote_body_length(uint64_t length) {
    if (!kswiftk_lean_bridge_prepare_thread()) {
        return UINT64_MAX;
    }
    return kswiftk_lean_raw_string_quote_body_length(length);
}

