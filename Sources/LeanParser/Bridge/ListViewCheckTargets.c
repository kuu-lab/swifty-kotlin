#include "../BridgeSupport.h"

extern uint8_t kswiftk_lean_list_view_member_needs_check(lean_obj_arg owner, lean_obj_arg member);
extern uint8_t kswiftk_lean_list_view_bridge_checks_itself(lean_obj_arg bridge);
extern uint8_t kswiftk_lean_list_view_argument_needs_check(lean_obj_arg parameter);

static lean_object *list_view_name(const uint8_t *bytes, size_t count) {
    return lean_mk_string_from_bytes_unchecked(count == 0 ? "" : (const char *)bytes, count);
}

uint8_t kswiftk_lean_parser_list_view_member_needs_check(const uint8_t *owner, size_t owner_count,
                                                       const uint8_t *member, size_t member_count) {
    if (!kswiftk_lean_bridge_prepare_thread()) return UINT8_MAX;
    return kswiftk_lean_list_view_member_needs_check(list_view_name(owner, owner_count),
                                                   list_view_name(member, member_count));
}

uint8_t kswiftk_lean_parser_list_view_bridge_checks_itself(const uint8_t *bytes, size_t count) {
    if (!kswiftk_lean_bridge_prepare_thread()) return UINT8_MAX;
    return kswiftk_lean_list_view_bridge_checks_itself(list_view_name(bytes, count));
}

uint8_t kswiftk_lean_parser_list_view_argument_needs_check(const uint8_t *bytes, size_t count) {
    if (!kswiftk_lean_bridge_prepare_thread()) return UINT8_MAX;
    return kswiftk_lean_list_view_argument_needs_check(list_view_name(bytes, count));
}
