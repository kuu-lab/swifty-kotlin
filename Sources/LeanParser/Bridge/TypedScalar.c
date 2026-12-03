#include "BridgeSupport.h"
extern uint16_t kswiftk_scalar_56628913fce86da9_compute(uint8_t outer, uint8_t inner);
uint16_t kswiftk_scalar_56628913fce86da9(uint8_t outer, uint8_t inner) {
    if (!kswiftk_lean_bridge_prepare_thread()) return UINT16_MAX;
    return kswiftk_scalar_56628913fce86da9_compute(outer, inner);
}
