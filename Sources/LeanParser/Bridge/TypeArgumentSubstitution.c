#include "../BridgeSupport.h"
#include <string.h>

extern uint8_t kswiftk_lean_type_argument_substitution_compute(lean_obj_arg chain);

uint8_t kswiftk_lean_type_argument_substitution_projection(const uint8_t *tags, size_t count) {
    if (!kswiftk_lean_bridge_prepare_thread()) return UINT8_MAX;
    lean_object *chain = lean_alloc_sarray(1, count, count);
    if (count != 0) memcpy(lean_sarray_cptr(chain), tags, count);
    return kswiftk_lean_type_argument_substitution_compute(chain);
}
