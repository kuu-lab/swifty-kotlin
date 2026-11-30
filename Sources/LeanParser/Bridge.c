#include <lean/lean.h>
#include <pthread.h>

typedef uint32_t (*read_token_fn)(void *, size_t);
typedef void (*record_cache_fn)(void *, size_t, size_t, uint8_t);
typedef void (*report_budget_fn)(void *, size_t);
typedef uint64_t (*parse_file_item_fn)(void *, uint8_t);
typedef size_t (*emit_file_item_fn)(void *, uint8_t, size_t);

typedef struct {
    void *state;
    read_token_fn read_token;
    record_cache_fn record_cache;
    report_budget_fn report_budget;
    void *file_state;
    parse_file_item_fn parse_file_item;
    emit_file_item_fn emit_file_item;
} parser_callbacks;

typedef struct {
    const uint32_t *parameter_indices;
    const uint32_t *expression_ids;
    uint64_t *parameter_assignments;
    uint64_t *expression_assignments;
    size_t parameter_count;
    size_t expression_count;
} gc_root_plan_callbacks;

extern void lean_initialize_runtime_module(void);
extern void lean_initialize_thread(void);
extern void lean_finalize_thread(void);
extern lean_object *initialize_ParserProofs_Runtime_TypeArgumentsFFI(uint8_t builtin, lean_object *world);
extern lean_object *initialize_ParserProofs_Runtime_SymbolRecognitionFFI(uint8_t builtin, lean_object *world);
extern lean_object *initialize_ParserProofs_Runtime_GCRootFramePlanFFI(uint8_t builtin, lean_object *world);
extern lean_object *initialize_ParserProofs_Runtime_InlineExpansionBudgetFFI(uint8_t builtin, lean_object *world);
extern lean_object *kswiftk_lean_inline_budget_compute(size_t context, uint64_t input_count, lean_object *world);

static uint64_t unpack_scan_result(lean_object *result);
extern lean_object *kswiftk_lean_gc_root_frame_plan_compute(size_t context, size_t parameter_count,
                                                            size_t expression_count, lean_object *world);
extern lean_object *initialize_ParserProofs_Runtime_LEB128FFI(uint8_t builtin, lean_object *world);
extern uint8_t kswiftk_lean_can_start_type_arguments(size_t context, size_t count, size_t start,
                                                     uint8_t has_anchor);
extern uint64_t kswiftk_lean_function_parameter_boundary(size_t context, size_t count,
                                                        size_t start, size_t end_index);
extern size_t kswiftk_lean_parser_lookahead(size_t context, size_t count, size_t start,
                                          uint8_t operation, size_t argument);
extern uint8_t kswiftk_lean_parser_continues_before_newline(uint8_t kind);
extern uint8_t kswiftk_lean_parser_should_split_on_newline(uint8_t kind);
extern uint8_t kswiftk_lean_parser_should_stop_statement(uint8_t kind, uint8_t in_block, uint8_t newline);
extern lean_object *kswiftk_lean_type_arguments(size_t context, size_t count, size_t start,
                                               uint32_t work_limit, lean_object *world);
extern lean_object *kswiftk_lean_genuine_declaration(size_t context, size_t count, size_t start,
                                                    uint8_t mode, uint32_t work_limit,
                                                    lean_object *world);
extern lean_object *kswiftk_lean_parse_file(size_t context, size_t count, size_t start,
                                           uint32_t work_limit, lean_object *world);
extern lean_object *kswiftk_lean_property_accessor(size_t context, size_t count, size_t start,
                                                  uint8_t allows_bodyless, uint32_t work_limit,
                                                  lean_object *world);
extern lean_object *kswiftk_lean_annotation_prefix(size_t context, size_t count, size_t start,
                                                   uint32_t work_limit, lean_object *world);
extern lean_object *kswiftk_lean_balanced_group(size_t context, size_t count, size_t start,
                                               uint8_t opening, uint8_t closing, uint8_t options,
                                               uint32_t work_limit, lean_object *world);
extern uint64_t kswiftk_lean_symbol_recognition_from_bytes(uint8_t first, uint8_t second,
                                                           uint8_t third, uint8_t fourth,
                                                           uint8_t fifth, uint8_t count);
extern lean_object *kswiftk_lean_leb128_unsigned_compute(size_t context, uint64_t value,
                                                        lean_object *world);
extern lean_object *kswiftk_lean_leb128_signed_compute(size_t context, uint64_t bits,
                                                      lean_object *world);

static uint64_t unpack_scan_result(lean_object *result);

typedef struct {
    uint8_t *bytes;
    size_t capacity;
    size_t written;
    int invalid;
} leb128_output;

static pthread_key_t thread_key;

static void finalize_thread(void *state) {
    (void)state;
    lean_finalize_thread();
}

static bool prepare_thread(void) {
    if (pthread_getspecific(thread_key) != NULL) {
        return true;
    }
    lean_initialize_thread();
    if (pthread_setspecific(thread_key, (void *)1) == 0) {
        return true;
    }
    lean_finalize_thread();
    return false;
}

int kswiftk_lean_parser_init(void) {
    lean_initialize_runtime_module();
    if (pthread_key_create(&thread_key, finalize_thread) != 0) {
        return 0;
    }
    lean_object *type_arguments_result = initialize_ParserProofs_Runtime_TypeArgumentsFFI(1, lean_io_mk_world());
    int ok = lean_io_result_is_ok(type_arguments_result);
    lean_dec_ref(type_arguments_result);
    if (!ok) {
        return 0;
    }
    lean_object *symbol_recognition_result = initialize_ParserProofs_Runtime_SymbolRecognitionFFI(1, lean_io_mk_world());
    ok = lean_io_result_is_ok(symbol_recognition_result);
    lean_dec_ref(symbol_recognition_result);
    if (!ok) {
        return 0;
    }
    lean_object *gc_root_result = initialize_ParserProofs_Runtime_GCRootFramePlanFFI(1, lean_io_mk_world());
    ok = lean_io_result_is_ok(gc_root_result);
    lean_dec_ref(gc_root_result);
    if (!ok) {
        return 0;
    }
    lean_object *leb128_result = initialize_ParserProofs_Runtime_LEB128FFI(1, lean_io_mk_world());
    ok = lean_io_result_is_ok(leb128_result);
    lean_dec_ref(leb128_result);
    if (!ok) {
        return 0;
    }
    lean_object *inline_budget_result = initialize_ParserProofs_Runtime_InlineExpansionBudgetFFI(1, lean_io_mk_world());
    ok = lean_io_result_is_ok(inline_budget_result);
    lean_dec_ref(inline_budget_result);
    lean_io_mark_end_initialization();
    return ok;
}

uint64_t kswiftk_lean_parser_symbol_recognition(uint8_t first, uint8_t second,
                                               uint8_t third, uint8_t fourth,
                                               uint8_t fifth, uint8_t count) {
    if (!prepare_thread()) {
        return UINT64_MAX;
    }
    return kswiftk_lean_symbol_recognition_from_bytes(first, second, third, fourth, fifth, count);
}

uint32_t kswiftk_lean_gc_root_parameter_at(size_t context, size_t ordinal) {
    gc_root_plan_callbacks *callbacks = (gc_root_plan_callbacks *)context;
    if (ordinal >= callbacks->parameter_count) return 0;
    return callbacks->parameter_indices[ordinal];
}

uint32_t kswiftk_lean_gc_root_expression_at(size_t context, size_t ordinal) {
    gc_root_plan_callbacks *callbacks = (gc_root_plan_callbacks *)context;
    if (ordinal >= callbacks->expression_count) return 0;
    return callbacks->expression_ids[ordinal];
}

lean_object *kswiftk_lean_gc_root_write_parameter_assignment(
    size_t context, size_t ordinal, uint64_t assignment, lean_object *world) {
    (void)world;
    gc_root_plan_callbacks *callbacks = (gc_root_plan_callbacks *)context;
    if (ordinal < callbacks->parameter_count) {
        callbacks->parameter_assignments[ordinal] = assignment;
    }
    return lean_io_result_mk_ok(lean_box(0));
}

lean_object *kswiftk_lean_gc_root_write_expression_assignment(
    size_t context, size_t ordinal, uint64_t assignment, lean_object *world) {
    (void)world;
    gc_root_plan_callbacks *callbacks = (gc_root_plan_callbacks *)context;
    if (ordinal < callbacks->expression_count) {
        callbacks->expression_assignments[ordinal] = assignment;
    }
    return lean_io_result_mk_ok(lean_box(0));
}

static uint64_t unpack_gc_root_plan_result(lean_object *result) {
    uint64_t status = lean_io_result_is_ok(result)
        ? lean_unbox_uint64(lean_io_result_get_value(result))
        : UINT64_MAX;
    lean_dec_ref(result);
    return status;
}

uint64_t kswiftk_lean_gc_root_frame_plan(
    const uint32_t *parameter_indices, size_t parameter_count,
    const uint32_t *expression_ids, size_t expression_count,
    uint64_t *parameter_assignments, uint64_t *expression_assignments) {
    if (!prepare_thread()) return UINT64_MAX;
    gc_root_plan_callbacks callbacks = {
        .parameter_indices = parameter_indices,
        .expression_ids = expression_ids,
        .parameter_assignments = parameter_assignments,
        .expression_assignments = expression_assignments,
        .parameter_count = parameter_count,
        .expression_count = expression_count
    };
    return unpack_gc_root_plan_result(kswiftk_lean_gc_root_frame_plan_compute(
        (size_t)&callbacks, parameter_count, expression_count, lean_io_mk_world()));
}

lean_object *kswiftk_lean_leb128_write_bytes(
    size_t context, uint32_t b0, uint32_t b1, uint32_t b2, uint32_t b3, uint32_t b4,
    uint32_t b5, uint32_t b6, uint32_t b7, uint32_t b8, uint32_t b9,
    uint64_t count, lean_object *world
) {
    (void)world;
    leb128_output *output = (leb128_output *)context;
    uint32_t encoded[10] = {b0, b1, b2, b3, b4, b5, b6, b7, b8, b9};
    if (count > 10 || count > output->capacity) {
        output->invalid = 1;
    } else {
        for (size_t index = 0; index < count; index++) {
            if (encoded[index] > 255) {
                output->invalid = 1;
            } else {
                output->bytes[index] = (uint8_t)encoded[index];
            }
        }
    }
    output->written += (size_t)count;
    return lean_io_result_mk_ok(lean_box(0));
}

static size_t finish_leb128(lean_object *result, leb128_output *output) {
    uint64_t count = unpack_scan_result(result);
    if (count == UINT64_MAX || count == 0 || output->invalid ||
        output->written != count || count > output->capacity) {
        return 0;
    }
    return (size_t)count;
}

size_t kswiftk_lean_parser_leb128_unsigned(uint64_t value, uint8_t *bytes, size_t capacity) {
    if (!prepare_thread()) {
        return 0;
    }
    leb128_output output = {.bytes = bytes, .capacity = capacity, .written = 0, .invalid = 0};
    lean_object *result = kswiftk_lean_leb128_unsigned_compute((size_t)&output, value, lean_io_mk_world());
    return finish_leb128(result, &output);
}

size_t kswiftk_lean_parser_leb128_signed(uint64_t bits, uint8_t *bytes, size_t capacity) {
    if (!prepare_thread()) {
        return 0;
    }
    leb128_output output = {.bytes = bytes, .capacity = capacity, .written = 0, .invalid = 0};
    lean_object *result = kswiftk_lean_leb128_signed_compute((size_t)&output, bits, lean_io_mk_world());
    return finish_leb128(result, &output);
}

typedef struct {
    const uint64_t *input;
    size_t input_count;
    uint64_t *output;
    size_t capacity;
    size_t written;
    int invalid;
} inline_budget_io;

uint64_t kswiftk_lean_inline_budget_read_input(size_t context, uint64_t index) {
    inline_budget_io *io = (inline_budget_io *)context;
    if (index >= io->input_count) {
        io->invalid = 1;
        return UINT64_MAX;
    }
    return io->input[index];
}

lean_object *kswiftk_lean_inline_budget_write_output(size_t context, uint64_t index, uint64_t value,
                                                     lean_object *world) {
    (void)world;
    inline_budget_io *io = (inline_budget_io *)context;
    if (index >= io->capacity) {
        io->invalid = 1;
    } else {
        io->output[index] = value;
    }
    io->written += 1;
    return lean_io_result_mk_ok(lean_box(0));
}

uint64_t kswiftk_lean_parser_inline_budget(const uint64_t *input, size_t input_count,
                                           uint64_t *output, size_t capacity) {
    if (!prepare_thread()) {
        return UINT64_MAX;
    }
    inline_budget_io io = {.input = input, .input_count = input_count, .output = output,
                           .capacity = capacity, .written = 0, .invalid = 0};
    lean_object *result = kswiftk_lean_inline_budget_compute((size_t)&io, input_count, lean_io_mk_world());
    uint64_t encoded = unpack_scan_result(result);
    if (encoded == UINT64_MAX || io.invalid || io.written != encoded || encoded > capacity) {
        return UINT64_MAX;
    }
    return encoded;
}

uint32_t kswiftk_lean_read_token(size_t context, size_t index) {
    parser_callbacks *callbacks = (parser_callbacks *)context;
    return callbacks->read_token(callbacks->state, index);
}

lean_object *kswiftk_lean_record_cache(size_t context, size_t start, size_t end,
                                      uint8_t declares, lean_object *world) {
    (void)world;
    parser_callbacks *callbacks = (parser_callbacks *)context;
    callbacks->record_cache(callbacks->state, start, end, declares);
    return lean_io_result_mk_ok(lean_box(0));
}

lean_object *kswiftk_lean_report_budget(size_t context, size_t index, lean_object *world) {
    (void)world;
    parser_callbacks *callbacks = (parser_callbacks *)context;
    callbacks->report_budget(callbacks->state, index);
    return lean_io_result_mk_ok(lean_box(0));
}

static uint64_t unpack_scan_result(lean_object *result) {
    uint64_t packed = lean_io_result_is_ok(result)
        ? lean_unbox_uint64(lean_io_result_get_value(result))
        : UINT64_MAX;
    lean_dec_ref(result);
    return packed;
}

lean_object *kswiftk_lean_parse_file_item(size_t context, uint8_t dispatch, lean_object *world) {
    (void)world;
    parser_callbacks *callbacks = (parser_callbacks *)context;
    return lean_io_result_mk_ok(lean_box_uint64(callbacks->parse_file_item(callbacks->file_state, dispatch)));
}

lean_object *kswiftk_lean_emit_file_item(size_t context, uint8_t action, size_t separators, lean_object *world) {
    (void)world;
    parser_callbacks *callbacks = (parser_callbacks *)context;
    return lean_io_result_mk_ok(lean_box_usize(callbacks->emit_file_item(callbacks->file_state, action, separators)));
}

uint64_t kswiftk_lean_parser_parse_file(void *state, void *file_state, read_token_fn read_token,
                                       record_cache_fn record_cache, report_budget_fn report_budget,
                                       parse_file_item_fn parse_file_item, emit_file_item_fn emit_file_item,
                                       size_t count, size_t start, uint32_t work_limit) {
    if (!prepare_thread()) {
        return UINT64_MAX;
    }
    parser_callbacks callbacks = {
        .state = state, .read_token = read_token, .record_cache = record_cache, .report_budget = report_budget,
        .file_state = file_state, .parse_file_item = parse_file_item, .emit_file_item = emit_file_item
    };
    return unpack_scan_result(kswiftk_lean_parse_file((size_t)&callbacks, count, start, work_limit, lean_io_mk_world()));
}

uint64_t kswiftk_lean_parser_scan_group(void *state, read_token_fn read_token,
                                       record_cache_fn record_cache, report_budget_fn report_budget,
                                       size_t count, size_t start, uint8_t opening, uint8_t closing,
                                       uint8_t options, uint32_t work_limit) {
    if (!prepare_thread()) {
        return UINT64_MAX;
    }
    parser_callbacks callbacks = {
        .state = state, .read_token = read_token, .record_cache = record_cache, .report_budget = report_budget
    };
    return unpack_scan_result(kswiftk_lean_balanced_group((size_t)&callbacks, count, start,
                                                         opening, closing, options, work_limit, lean_io_mk_world()));
}

int kswiftk_lean_parser_can_start_type_arguments(void *state, read_token_fn read_token,
                                                size_t count, size_t start, uint8_t has_anchor) {
    if (!prepare_thread()) {
        return -1;
    }
    parser_callbacks callbacks = {.state = state, .read_token = read_token};
    return kswiftk_lean_can_start_type_arguments((size_t)&callbacks, count, start, has_anchor);
}

uint64_t kswiftk_lean_parser_function_parameter_boundary(void *state, read_token_fn read_token,
                                                        size_t count, size_t start, size_t end_index) {
    if (!prepare_thread()) {
        return UINT64_MAX;
    }
    parser_callbacks callbacks = {.state = state, .read_token = read_token};
    return kswiftk_lean_function_parameter_boundary((size_t)&callbacks, count, start, end_index);
}

size_t kswiftk_lean_parser_run_lookahead(void *state, read_token_fn read_token, size_t count,
                                       size_t start, uint8_t operation, size_t argument) {
    if (!prepare_thread()) {
        return SIZE_MAX;
    }
    parser_callbacks callbacks = {.state = state, .read_token = read_token};
    return kswiftk_lean_parser_lookahead((size_t)&callbacks, count, start, operation, argument);
}

int32_t kswiftk_lean_parser_classify_before_newline(uint8_t kind) {
    if (!prepare_thread()) {
        return -1;
    }
    return kswiftk_lean_parser_continues_before_newline(kind);
}

int32_t kswiftk_lean_parser_classify_split_on_newline(uint8_t kind) {
    if (!prepare_thread()) {
        return -1;
    }
    return kswiftk_lean_parser_should_split_on_newline(kind);
}

int32_t kswiftk_lean_parser_classify_statement_stop(uint8_t kind, uint8_t in_block, uint8_t newline) {
    if (!prepare_thread()) {
        return -1;
    }
    return kswiftk_lean_parser_should_stop_statement(kind, in_block, newline);
}

uint64_t kswiftk_lean_parser_scan(void *state, read_token_fn read_token,
                                record_cache_fn record_cache, report_budget_fn report_budget,
                                size_t count, size_t start, uint32_t work_limit) {
    if (!prepare_thread()) {
        return UINT64_MAX;
    }
    parser_callbacks callbacks = {
        .state = state, .read_token = read_token, .record_cache = record_cache, .report_budget = report_budget
    };
    return unpack_scan_result(kswiftk_lean_type_arguments((size_t)&callbacks, count, start,
                                                         work_limit, lean_io_mk_world()));
}

uint64_t kswiftk_lean_parser_declaration_prefix(void *state, read_token_fn read_token,
                                              record_cache_fn record_cache, report_budget_fn report_budget,
                                              size_t count, size_t start, uint8_t mode,
                                              uint32_t work_limit) {
    if (!prepare_thread()) {
        return UINT64_MAX;
    }
    parser_callbacks callbacks = {
        .state = state, .read_token = read_token, .record_cache = record_cache, .report_budget = report_budget
    };
    return unpack_scan_result(kswiftk_lean_genuine_declaration((size_t)&callbacks, count, start,
                                                             mode, work_limit, lean_io_mk_world()));
}

uint64_t kswiftk_lean_parser_annotation_prefix(void *state, read_token_fn read_token,
                                             report_budget_fn report_budget,
                                             size_t count, size_t start, uint32_t work_limit) {
    if (!prepare_thread()) {
        return UINT64_MAX;
    }
    parser_callbacks callbacks = {
        .state = state, .read_token = read_token, .report_budget = report_budget
    };
    return unpack_scan_result(kswiftk_lean_annotation_prefix((size_t)&callbacks, count, start,
                                                            work_limit, lean_io_mk_world()));
}

uint64_t kswiftk_lean_parser_property_accessor(void *state, read_token_fn read_token,
                                              record_cache_fn record_cache, report_budget_fn report_budget,
                                              size_t count, size_t start, uint8_t allows_bodyless,
                                              uint32_t work_limit) {
    if (!prepare_thread()) {
        return UINT64_MAX;
    }
    parser_callbacks callbacks = {
        .state = state, .read_token = read_token, .record_cache = record_cache, .report_budget = report_budget
    };
    return unpack_scan_result(kswiftk_lean_property_accessor((size_t)&callbacks, count, start,
                                                            allows_bodyless, work_limit, lean_io_mk_world()));
}
