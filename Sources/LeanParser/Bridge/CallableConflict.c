#include "../BridgeSupport.h"

extern uint8_t kswiftk_lean_callable_conflict_comparison(uint8_t incoming, uint8_t existing,
                                                        uint8_t context);

uint8_t kswiftk_lean_parser_callable_conflict_comparison(uint8_t incoming, uint8_t existing,
                                                        uint8_t context) {
    if (!kswiftk_lean_bridge_prepare_thread()) {
        return UINT8_MAX;
    }
    return kswiftk_lean_callable_conflict_comparison(incoming, existing, context);
}
