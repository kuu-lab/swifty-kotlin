#include "../BridgeSupport.h"

extern uint64_t kswiftk_lean_scan_unicode_escape(uint8_t count, uint8_t first, uint8_t second,
                                                uint8_t third, uint8_t fourth, uint8_t fifth);
extern uint64_t kswiftk_lean_scan_utf8_scalar(uint8_t count, uint8_t first, uint8_t second,
                                              uint8_t third, uint8_t fourth, uint8_t fifth);

uint64_t kswiftk_lean_parser_scan_unicode_escape(uint8_t count, uint8_t first, uint8_t second,
                                                uint8_t third, uint8_t fourth, uint8_t fifth) {
    if (!kswiftk_lean_bridge_prepare_thread()) {
        return UINT64_MAX;
    }
    return kswiftk_lean_scan_unicode_escape(count, first, second, third, fourth, fifth);
}

uint64_t kswiftk_lean_parser_scan_utf8_scalar(uint8_t count, uint8_t first, uint8_t second,
                                              uint8_t third, uint8_t fourth, uint8_t fifth) {
    if (!kswiftk_lean_bridge_prepare_thread()) {
        return UINT64_MAX;
    }
    return kswiftk_lean_scan_utf8_scalar(count, first, second, third, fourth, fifth);
}

