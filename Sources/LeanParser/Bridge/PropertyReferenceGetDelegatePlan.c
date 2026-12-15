#include "../BridgeSupport.h"

extern uint8_t kswiftk_lean_property_reference_get_delegate_plan_compute(
    uint8_t receiverArity,
    uint8_t hasParameterReceiver,
    uint8_t hasCapturedReceiver,
    uint8_t hasDelegateStorage,
    uint8_t ownerKind,
    uint8_t hasMemberStorageOffset,
    uint8_t hasStorageName);

uint8_t kswiftk_lean_property_reference_get_delegate_plan(
    uint8_t receiverArity,
    uint8_t hasParameterReceiver,
    uint8_t hasCapturedReceiver,
    uint8_t hasDelegateStorage,
    uint8_t ownerKind,
    uint8_t hasMemberStorageOffset,
    uint8_t hasStorageName) {
    if (!kswiftk_lean_bridge_prepare_thread()) return UINT8_MAX;
    return kswiftk_lean_property_reference_get_delegate_plan_compute(
        receiverArity,
        hasParameterReceiver,
        hasCapturedReceiver,
        hasDelegateStorage,
        ownerKind,
        hasMemberStorageOffset,
        hasStorageName);
}
