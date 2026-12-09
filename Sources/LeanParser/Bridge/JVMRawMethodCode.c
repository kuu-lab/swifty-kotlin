#include "../BridgeSupport.h"

typedef uint8_t (*match_name_fn)(void *, uint16_t);
typedef void (*emit_row_fn)(void *, size_t, size_t, size_t, size_t);
typedef lean_object *(*scanner_fn)(size_t, size_t, size_t, lean_object *);

extern lean_object *kswiftk_lean_jvm_raw_method_scan(size_t, size_t, size_t, lean_object *);
extern lean_object *kswiftk_lean_jvm_raw_code_scan(size_t, size_t, size_t, lean_object *);

typedef struct {
    const uint8_t *bytes;
    size_t limit;
    void *state;
    match_name_fn matches_name;
    emit_row_fn emit_row;
    size_t *words;
    bool invalid;
} raw_scan;

uint8_t kswiftk_lean_jvm_raw_read_byte(size_t context, size_t index) {
    raw_scan *scan = (raw_scan *)context;
    if (index >= scan->limit) {
        scan->invalid = true;
        return 0;
    }
    return scan->bytes[index];
}

uint8_t kswiftk_lean_jvm_raw_matches_name(size_t context, uint16_t name) {
    raw_scan *scan = (raw_scan *)context;
    return scan->matches_name(scan->state, name);
}

lean_object *kswiftk_lean_jvm_raw_write_word(size_t context, size_t index, size_t value,
                                             lean_object *world) {
    (void)world;
    raw_scan *scan = (raw_scan *)context;
    if (index >= 6) {
        scan->invalid = true;
    } else {
        scan->words[index] = value;
    }
    return lean_io_result_mk_ok(lean_box(0));
}

lean_object *kswiftk_lean_jvm_raw_emit_row(size_t context, size_t a, size_t b, size_t c, size_t d,
                                           lean_object *world) {
    (void)world;
    raw_scan *scan = (raw_scan *)context;
    scan->emit_row(scan->state, a, b, c, d);
    return lean_io_result_mk_ok(lean_box(0));
}

static uint64_t run_scan(scanner_fn scanner, const uint8_t *bytes, size_t start, size_t limit,
                         void *state, match_name_fn match_name, emit_row_fn emit_row, size_t *words) {
    if (!kswiftk_lean_bridge_prepare_thread()) {
        return UINT64_MAX;
    }
    raw_scan scan = {.bytes = bytes, .limit = limit, .state = state, .matches_name = match_name,
                     .emit_row = emit_row, .words = words, .invalid = false};
    uint64_t status = kswiftk_lean_bridge_unpack_uint64(
        scanner((size_t)&scan, start, limit, lean_io_mk_world()));
    return scan.invalid ? UINT64_MAX : status;
}

uint64_t kswiftk_lean_parser_scan_jvm_raw_method(const uint8_t *bytes, size_t start, size_t limit,
                                                void *state, match_name_fn match_name,
                                                emit_row_fn emit_row, size_t *words) {
    return run_scan(kswiftk_lean_jvm_raw_method_scan, bytes, start, limit, state, match_name, emit_row, words);
}

uint64_t kswiftk_lean_parser_scan_jvm_raw_code(const uint8_t *bytes, size_t start, size_t limit,
                                              void *state, match_name_fn match_name,
                                              emit_row_fn emit_row, size_t *words) {
    return run_scan(kswiftk_lean_jvm_raw_code_scan, bytes, start, limit, state, match_name, emit_row, words);
}
