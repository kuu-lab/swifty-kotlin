#include "../BridgeSupport.h"

uint8_t kswiftk_lean_parser_collection_literal_of_invalid_site(uint8_t is_companion_member) {
    if (!kswiftk_lean_bridge_prepare_thread()) {
        return UINT8_MAX;
    }
    return kswiftk_lean_collection_literal_of_invalid_site(is_companion_member);
}
