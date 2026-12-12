#include "../BridgeSupport.h"

extern uint32_t kswiftk_lean_jvm_implicit_receiver_compute(uint8_t member_extension);

uint32_t kswiftk_lean_jvm_implicit_receiver_plan(uint8_t member_extension) {
    if (!kswiftk_lean_bridge_prepare_thread()) {
        return 0;
    }
    return kswiftk_lean_jvm_implicit_receiver_compute(member_extension);
}
