#include "BridgeSupport.h"
extern uint32_t kswiftk_scalar_02719ffed554c847_compute(uint16_t occupied, uint16_t existing, uint8_t tag);
uint32_t kswiftk_scalar_02719ffed554c847(uint16_t occupied, uint16_t existing, uint8_t tag) {
    if (!kswiftk_lean_bridge_prepare_thread()) return UINT32_MAX;
    return kswiftk_scalar_02719ffed554c847_compute(occupied, existing, tag);
}
