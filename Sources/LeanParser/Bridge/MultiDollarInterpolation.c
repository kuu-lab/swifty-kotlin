#include "../BridgeSupport.h"

extern uint64_t kswiftk_lean_multi_dollar_interpolation(size_t required_width, size_t run_length,
                                                        uint8_t following);
uint64_t kswiftk_lean_parser_multi_dollar_interpolation(size_t required_width, size_t run_length,
                                                        uint8_t following) {
    if (!kswiftk_lean_bridge_prepare_thread()) {
        return UINT64_MAX;
    }
    return kswiftk_lean_multi_dollar_interpolation(required_width, run_length, following);
}

