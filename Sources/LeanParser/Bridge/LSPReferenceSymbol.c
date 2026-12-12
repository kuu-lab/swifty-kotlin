#include "../BridgeSupport.h"

extern uint8_t kswiftk_lean_lsp_reference_symbol_compute(uint8_t identifier, uint8_t call,
                                                        uint8_t callable_target, uint8_t callable_value);

uint8_t kswiftk_lean_lsp_reference_symbol(uint8_t identifier, uint8_t call,
                                         uint8_t callable_target, uint8_t callable_value) {
    if (!kswiftk_lean_bridge_prepare_thread()) {
        return UINT8_MAX;
    }
    return kswiftk_lean_lsp_reference_symbol_compute(identifier, call, callable_target, callable_value);
}
