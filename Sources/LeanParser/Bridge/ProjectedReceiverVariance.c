#include "../BridgeSupport.h"

extern lean_object *kswiftk_lean_projected_receiver_variance_rules(lean_object *unit);

typedef void (*emit_projected_receiver_variance)(void *context, const char *rules);

void kswiftk_lean_parser_projected_receiver_variance(void *context, emit_projected_receiver_variance emit) {
    if (!kswiftk_lean_bridge_prepare_thread()) {
        return;
    }
    lean_object *rules = kswiftk_lean_projected_receiver_variance_rules(lean_box(0));
    emit(context, lean_string_cstr(rules));
    lean_dec(rules);
}
