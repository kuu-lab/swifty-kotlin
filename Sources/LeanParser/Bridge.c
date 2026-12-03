#include <lean/lean.h>
#include <pthread.h>
#include <string.h>

#include "BridgeSupport.h"

typedef struct {
    void *state;
    read_string_token_fn read_token;
} string_literal_scan_callbacks;

typedef struct {
    const size_t *successor_offsets;
    const size_t *successor_values;
    const size_t *use_offsets;
    const size_t *use_values;
    const size_t *def_offsets;
    const size_t *def_values;
    uint64_t *live_in_words;
    uint64_t *live_out_words;
    size_t instruction_count;
    size_t variable_count;
    size_t word_count;
} liveness_callbacks;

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
extern lean_object *initialize_ParserProofs_Runtime_WasmBranchDepth(uint8_t builtin, lean_object *world);
extern lean_object *initialize_ParserProofs_Runtime_TypeArgumentsFFI(uint8_t builtin, lean_object *world);
extern uint64_t kswiftk_lean_wasm_branch_depth(size_t context, size_t count, uint32_t target);
extern lean_object *initialize_ParserProofs_Runtime_StringLiteralScanFFI(uint8_t builtin, lean_object *world);
extern lean_object *initialize_ParserProofs_Runtime_LocalDestructuringFFI(uint8_t builtin, lean_object *world);
extern lean_object *kswiftk_lean_local_destructuring(size_t context, size_t count, size_t after_keyword,
                                                    uint8_t bare_full_form, lean_object *world);
extern lean_object *initialize_ParserProofs_Runtime_CoroutineLivenessFFI(uint8_t builtin, lean_object *world);
extern lean_object *kswiftk_lean_coroutine_liveness_compute(size_t context, size_t instruction_count,
                                                           size_t variable_count, lean_object *world);
extern lean_object *initialize_ParserProofs_Runtime_GCRootFramePlanFFI(uint8_t builtin, lean_object *world);
extern lean_object *initialize_ParserProofs_Runtime_ExternalCalleeNamesFFI(uint8_t builtin, lean_object *world);

extern lean_object *initialize_ParserProofs_Runtime_BlockNormalizationFFI(uint8_t builtin, lean_object *world);
extern lean_object *kswiftk_lean_blocknorm_compute(size_t context, uint64_t count, lean_object *world);
extern lean_object *initialize_ParserProofs_Runtime_TailrecPlanFFI(uint8_t builtin, lean_object *world);
extern lean_object *kswiftk_lean_tailrec_compute(size_t context, uint64_t input_count, lean_object *world);
extern lean_object *initialize_ParserProofs_Runtime_ExternalPhysicalSignatureFFI(uint8_t builtin, lean_object *world);
extern lean_object *kswiftk_lean_externsig_compute(size_t context, uint64_t input_count, lean_object *world);

static uint64_t unpack_scan_result(lean_object *result);
extern lean_object *initialize_ParserProofs_Runtime_InlineLabelRelocationFFI(uint8_t builtin, lean_object *world);
extern lean_object *kswiftk_lean_inline_labels_compute(size_t context, uint64_t input_count, lean_object *world);

extern lean_object *kswiftk_lean_gc_root_frame_plan_compute(size_t context, size_t parameter_count,
                                                            size_t expression_count, lean_object *world);

extern lean_object *initialize_ParserProofs_Runtime_VirtualCallPlanFFI(uint8_t builtin, lean_object *world);
extern lean_object *kswiftk_lean_vcall_plan_compute(size_t context, uint64_t input_count, lean_object *world);
extern lean_object *initialize_ParserProofs_Runtime_LEB128FFI(uint8_t builtin, lean_object *world);
extern lean_object *initialize_ParserProofs_Runtime_WasmStaticDataLayoutFFI(uint8_t builtin, lean_object *world);
extern uint64_t kswiftk_lean_wasm_static_data_place(uint64_t cursor, uint64_t length);
extern uint64_t kswiftk_lean_wasm_static_data_finish(uint64_t cursor);
extern lean_object *initialize_ParserProofs_Runtime_JVMModifiedUTF8FFI(uint8_t builtin, lean_object *world);
extern lean_object *kswiftk_lean_jvm_mutf8_encode(size_t input, size_t count, size_t output,
                                               size_t capacity, lean_object *world);
extern lean_object *kswiftk_lean_jvm_mutf8_decode(size_t input, size_t count, size_t output,
                                               size_t capacity, lean_object *world);
extern uint8_t kswiftk_lean_can_start_type_arguments(size_t context, size_t count, size_t start,
                                                     uint8_t has_anchor);
extern uint64_t kswiftk_lean_function_parameter_boundary(size_t context, size_t count,
                                                        size_t start, size_t end_index);
extern uint64_t kswiftk_lean_default_value_separator(size_t context, size_t count);
extern uint64_t kswiftk_lean_string_literal_scan(size_t context, size_t count, size_t start,
                                                uint64_t delimiter);
extern size_t kswiftk_lean_parser_lookahead(size_t context, size_t count, size_t start,
                                          uint8_t operation, size_t argument);
extern uint8_t kswiftk_lean_parser_continues_before_newline(uint8_t kind);
extern uint8_t kswiftk_lean_parser_should_split_on_newline(uint8_t kind);
extern uint8_t kswiftk_lean_parser_should_stop_statement(uint8_t kind, uint8_t in_block, uint8_t newline);
extern uint8_t kswiftk_lean_dispatch_control_flow_body(uint8_t kind);
extern lean_object *kswiftk_lean_type_arguments(size_t context, size_t count, size_t start,
                                               uint32_t work_limit, lean_object *world);
extern lean_object *kswiftk_lean_genuine_declaration(size_t context, size_t count, size_t start,
                                                    uint8_t mode, uint32_t work_limit,
                                                    lean_object *world);
extern lean_object *kswiftk_lean_block_dispatch(size_t context, size_t count, size_t start,
                                                uint8_t flags, uint32_t work_limit, lean_object *world);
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
extern lean_object *initialize_ParserProofs_Runtime_IdentifierRecognitionFFI(uint8_t builtin, lean_object *world);
extern uint64_t kswiftk_lean_identifier_recognition_from_bytes(size_t source, size_t count);

static uint64_t unpack_scan_result(lean_object *result);



typedef struct {
    const uint64_t *input;
    uint64_t *output;
    size_t input_count;
    size_t capacity;
    size_t written;
    int invalid;
} vcall_plan_io;

uint64_t kswiftk_lean_vcall_read_input(size_t context, uint64_t index) {
    vcall_plan_io *io = (vcall_plan_io *)context;
    if (index >= io->input_count) {
        io->invalid = 1;
        return UINT64_MAX;
    }
    return io->input[index];
}

lean_object *kswiftk_lean_vcall_write_output(size_t context, uint64_t value, lean_object *world) {
    (void)world;
    vcall_plan_io *io = (vcall_plan_io *)context;
    if (io->written < io->capacity) {
        io->output[io->written] = value;
    }
    io->written += 1;
    return lean_io_result_mk_ok(lean_box(0));
}

uint64_t kswiftk_lean_parser_vcall_plan(const uint64_t *input, size_t input_count,
                                        uint64_t *output, size_t capacity) {
    if (!prepare_thread()) {
        return UINT64_MAX;
    }
    vcall_plan_io io = {.input = input, .output = output, .input_count = input_count,
                        .capacity = capacity, .written = 0, .invalid = 0};
    lean_object *result = kswiftk_lean_vcall_plan_compute((size_t)&io, input_count, lean_io_mk_world());
    uint64_t encoded = unpack_scan_result(result);
    if (encoded == UINT64_MAX || io.invalid || io.written != encoded || encoded > capacity) {
        return UINT64_MAX;
    }
    return encoded;
}


uint64_t kswiftk_lean_parser_wasm_static_data_place(uint64_t cursor, uint64_t length) {
    return prepare_thread() ? kswiftk_lean_wasm_static_data_place(cursor, length) : UINT64_MAX;
}

uint64_t kswiftk_lean_parser_wasm_static_data_finish(uint64_t cursor) {
    return prepare_thread() ? kswiftk_lean_wasm_static_data_finish(cursor) : UINT64_MAX;
}

uint8_t kswiftk_lean_jvm_mutf8_read_byte(size_t input, size_t index) {
    return ((const uint8_t *)input)[index];
}

uint16_t kswiftk_lean_jvm_mutf8_read_unit(size_t input, size_t index) {
    return ((const uint16_t *)input)[index];
}

lean_object *kswiftk_lean_jvm_mutf8_write_byte(size_t output, size_t index, uint8_t value,
                                            lean_object *world) {
    (void)world;
    ((uint8_t *)output)[index] = value;
    return lean_io_result_mk_ok(lean_box(0));
}

lean_object *kswiftk_lean_jvm_mutf8_write_unit(size_t output, size_t index, uint16_t value,
                                            lean_object *world) {
    (void)world;
    ((uint16_t *)output)[index] = value;
    return lean_io_result_mk_ok(lean_box(0));
}

uint64_t kswiftk_lean_parser_jvm_mutf8_encode(const uint16_t *input, size_t count,
                                            uint8_t *output, size_t capacity) {
    if (!prepare_thread()) {
        return UINT64_MAX;
    }
    return unpack_scan_result(kswiftk_lean_jvm_mutf8_encode(
        (size_t)input, count, (size_t)output, capacity, lean_io_mk_world()));
}

uint64_t kswiftk_lean_parser_jvm_mutf8_decode(const uint8_t *input, size_t count,
                                            uint16_t *output, size_t capacity) {
    if (!prepare_thread()) {
        return UINT64_MAX;
    }
    return unpack_scan_result(kswiftk_lean_jvm_mutf8_decode(
        (size_t)input, count, (size_t)output, capacity, lean_io_mk_world()));
}


typedef struct {
    const uint64_t *input;
    size_t input_count;
    uint64_t *output;
    size_t capacity;
    size_t written;
    int invalid;
} word_plan_io;

uint64_t kswiftk_lean_word_plan_read_input(size_t context, uint64_t index) {
    word_plan_io *io = (word_plan_io *)context;
    if (index >= io->input_count) {
        io->invalid = 1;
        return UINT64_MAX;
    }
    return io->input[index];
}

lean_object *kswiftk_lean_word_plan_write_output(size_t context, uint64_t index, uint64_t value,
                                                    lean_object *world) {
    (void)world;
    word_plan_io *io = (word_plan_io *)context;
    if (index >= io->capacity) {
        io->invalid = 1;
    } else {
        io->output[index] = value;
    }
    io->written += 1;
    return lean_io_result_mk_ok(lean_box(0));
}

static uint64_t run_word_plan(const uint64_t *input, size_t input_count, uint64_t *output,
                              size_t capacity, lean_object *(*compute)(size_t, uint64_t, lean_object *)) {
    if (!prepare_thread()) {
        return UINT64_MAX;
    }
    word_plan_io io = {.input = input, .input_count = input_count, .output = output,
                          .capacity = capacity, .written = 0, .invalid = 0};
    lean_object *result = compute((size_t)&io, input_count, lean_io_mk_world());
    uint64_t encoded = unpack_scan_result(result);
    if (encoded == UINT64_MAX || io.invalid || io.written != encoded || encoded > capacity) {
        return UINT64_MAX;
    }
    return encoded;
}

uint64_t kswiftk_lean_bridge_run_word_plan(const uint64_t *input, size_t input_count, uint64_t *output,
                                           size_t capacity, kswiftk_lean_word_plan_compute compute) {
    return run_word_plan(input, input_count, output, capacity, compute);
}


uint64_t kswiftk_lean_parser_kir_read_plan(const uint64_t *input, size_t input_count,
                                          uint64_t *output, size_t capacity) {
    return run_word_plan(input, input_count, output, capacity, kswiftk_lean_kir_read_plan_compute);
}




typedef struct {
    const uint64_t *input;
    size_t input_count;
    uint64_t *output;
    size_t capacity;
    size_t written;
    bool invalid;
} inline_labels_io;

uint64_t kswiftk_lean_inline_labels_read_input(size_t context, uint64_t index) {
    inline_labels_io *io = (inline_labels_io *)context;
    if (index >= io->input_count) {
        io->invalid = true;
        return 0;
    }
    return io->input[index];
}

lean_object *kswiftk_lean_inline_labels_write_output(size_t context, uint64_t index, uint64_t value,
                                                    lean_object *world) {
    (void)world;
    inline_labels_io *io = (inline_labels_io *)context;
    if (index != io->written || index >= io->capacity) {
        io->invalid = true;
        return lean_io_result_mk_ok(lean_box(0));
    }
    io->output[io->written++] = value;
    return lean_io_result_mk_ok(lean_box(0));
}

uint64_t kswiftk_lean_parser_inline_labels(const uint64_t *input, size_t input_count,
                                         uint64_t *output, size_t capacity) {
    if (input_count < 2 || !prepare_thread()) {
        return UINT64_MAX;
    }
    inline_labels_io io = {
        .input = input, .input_count = input_count, .output = output, .capacity = capacity,
    };
    uint64_t written = unpack_scan_result(kswiftk_lean_inline_labels_compute(
        (size_t)&io, input_count, lean_io_mk_world()));
    return !io.invalid && written == io.written ? written : UINT64_MAX;
}




typedef struct {
    const uint64_t *input;
    size_t input_count;
    uint64_t *output;
    size_t capacity;
    size_t written;
    int invalid;
} externsig_io;

uint64_t kswiftk_lean_externsig_read_input(size_t context, uint64_t index) {
    externsig_io *io = (externsig_io *)context;
    if (index >= io->input_count) {
        io->invalid = 1;
        return UINT64_MAX;
    }
    return io->input[index];
}

lean_object *kswiftk_lean_externsig_write_output(size_t context, uint64_t index, uint64_t value,
                                                 lean_object *world) {
    (void)world;
    externsig_io *io = (externsig_io *)context;
    if (index >= io->capacity) {
        io->invalid = 1;
    } else {
        io->output[index] = value;
    }
    io->written += 1;
    return lean_io_result_mk_ok(lean_box(0));
}

uint64_t kswiftk_lean_parser_externsig(const uint64_t *input, size_t input_count,
                                       uint64_t *output, size_t capacity) {
    if (!prepare_thread()) {
        return UINT64_MAX;
    }
    externsig_io io = {.input = input, .input_count = input_count, .output = output,
                       .capacity = capacity, .written = 0, .invalid = 0};
    lean_object *result = kswiftk_lean_externsig_compute((size_t)&io, input_count, lean_io_mk_world());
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

lean_object *kswiftk_lean_emit_lambda_parameter_range(size_t context, size_t start, size_t finish,
                                                      lean_object *world) {
    (void)world;
    parser_callbacks *callbacks = (parser_callbacks *)context;
    callbacks->emit_lambda_parameter_range(callbacks->state, start, finish);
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

uint64_t kswiftk_lean_parser_lambda_parameter_ranges(void *state, read_token_fn read_token,
                                                     emit_lambda_parameter_range_fn emit_range,
                                                     size_t count, uint8_t preserve_empty) {
    if (!prepare_thread()) {
        return UINT64_MAX;
    }
    parser_callbacks callbacks = {
        .state = state, .read_token = read_token, .emit_lambda_parameter_range = emit_range
    };
    return unpack_scan_result(kswiftk_lean_lambda_parameter_ranges((size_t)&callbacks, count,
                                                                   preserve_empty, lean_io_mk_world()));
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

uint64_t kswiftk_lean_parser_default_value_separator(void *state, read_token_fn read_token,
                                                    size_t count) {
    if (!prepare_thread()) {
        return UINT64_MAX;
    }
    parser_callbacks callbacks = {.state = state, .read_token = read_token};
    return kswiftk_lean_default_value_separator((size_t)&callbacks, count);
}

uint64_t kswiftk_lean_string_literal_read_token(size_t context, size_t index) {
    string_literal_scan_callbacks *callbacks = (string_literal_scan_callbacks *)context;
    return callbacks->read_token(callbacks->state, index);
}

uint64_t kswiftk_lean_parser_scan_string_literal(void *state, read_string_token_fn read_token,
                                                 size_t count, size_t start, uint64_t delimiter) {
    if (!prepare_thread()) {
        return UINT64_MAX;
    }
    string_literal_scan_callbacks callbacks = {.state = state, .read_token = read_token};
    return kswiftk_lean_string_literal_scan((size_t)&callbacks, count, start, delimiter);
}

lean_object *kswiftk_lean_write_local_destructuring(size_t context, size_t first, size_t second,
                                                  size_t third, lean_object *world) {
    (void)world;
    parser_callbacks *callbacks = (parser_callbacks *)context;
    callbacks->write_local_destructuring(callbacks->state, first, second, third);
    return lean_io_result_mk_ok(lean_box(0));
}

uint64_t kswiftk_lean_parser_local_destructuring(void *state, read_token_fn read_token,
                                                write_local_destructuring_fn write_row, size_t count,
                                                size_t after_keyword, uint8_t bare_full_form) {
    if (!prepare_thread()) {
        return UINT64_MAX;
    }
    parser_callbacks callbacks = {.state = state, .read_token = read_token, .write_local_destructuring = write_row};
    return unpack_scan_result(kswiftk_lean_local_destructuring((size_t)&callbacks, count, after_keyword,
                                                            bare_full_form, lean_io_mk_world()));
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

int32_t kswiftk_lean_parser_dispatch_control_flow_body(uint8_t kind) {
    if (!prepare_thread()) {
        return -1;
    }
    return kswiftk_lean_dispatch_control_flow_body(kind);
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

uint64_t kswiftk_lean_parser_block_dispatch(void *state, read_token_fn read_token,
                                            record_cache_fn record_cache, report_budget_fn report_budget,
                                            size_t count, size_t start, uint8_t flags, uint32_t work_limit) {
    if (!prepare_thread()) {
        return UINT64_MAX;
    }
    parser_callbacks callbacks = {
        .state = state, .read_token = read_token, .record_cache = record_cache, .report_budget = report_budget
    };
    return unpack_scan_result(kswiftk_lean_block_dispatch((size_t)&callbacks, count, start,
                                                          flags, work_limit, lean_io_mk_world()));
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



typedef struct {
    const uint64_t *records;
    void *state;
    constraint_bound_subtype_fn is_subtype;
    constraint_bound_output_fn emit;
} constraint_bound_callbacks;

uint64_t kswiftk_lean_constraint_bounds_read(size_t context, size_t index) {
    const constraint_bound_callbacks *callbacks = (const constraint_bound_callbacks *)context;
    return callbacks->records[index];
}

uint8_t kswiftk_lean_constraint_bounds_is_subtype(size_t context, uint32_t left, uint32_t right) {
    const constraint_bound_callbacks *callbacks = (const constraint_bound_callbacks *)context;
    return callbacks->is_subtype(callbacks->state, left, right);
}

lean_object *kswiftk_lean_constraint_bounds_emit(size_t context, uint8_t field, size_t row,
                                                 uint32_t type, uint64_t origin, lean_object *world) {
    (void)world;
    const constraint_bound_callbacks *callbacks = (const constraint_bound_callbacks *)context;
    callbacks->emit(callbacks->state, field, row, type, origin);
    return lean_io_result_mk_ok(lean_box(0));
}

int32_t kswiftk_lean_parser_propagate_constraint_bounds(
    const uint64_t *records, size_t record_count, size_t row_count, size_t variable_count,
    void *state, constraint_bound_subtype_fn is_subtype, constraint_bound_output_fn emit
) {
    if (!prepare_thread() || record_count > SIZE_MAX / 4) {
        return 0;
    }
    constraint_bound_callbacks callbacks = {
        .records = records, .state = state, .is_subtype = is_subtype, .emit = emit,
    };
    lean_object *result = kswiftk_lean_constraint_bounds_compute(
        (size_t)&callbacks, record_count, row_count, variable_count, lean_io_mk_world());
    bool ok = lean_io_result_is_ok(result) && lean_unbox(lean_io_result_get_value(result));
    lean_dec_ref(result);
    return ok ? 1 : 0;
}

typedef uint64_t (*overload_query_fn)(const void *, uint8_t, size_t, size_t);

typedef struct {
    const void *state;
    overload_query_fn query;
} overload_selection_callbacks;

uint64_t kswiftk_lean_overload_selection_query(size_t context, uint8_t kind, size_t left, size_t right) {
    const overload_selection_callbacks *callbacks = (const overload_selection_callbacks *)context;
    return callbacks->query(callbacks->state, kind, left, right);
}

uint64_t kswiftk_lean_parser_select_overload(size_t candidate_count, const void *state, overload_query_fn query) {
    if (!prepare_thread()) {
        return UINT64_MAX;
    }
    overload_selection_callbacks callbacks = {.state = state, .query = query};
    return kswiftk_lean_overload_selection_compute((size_t)&callbacks, candidate_count);
}

int32_t kswiftk_lean_batch_override_default_provider(uint32_t version, const uint64_t *input, size_t input_count,
                                                     uint64_t *output, size_t capacity, size_t *written_count) {
    return run_lean_batch(version, input, input_count, output, capacity, written_count,
                          kswiftk_lean_override_default_provider_compute);
}

uint64_t kswiftk_lean_parser_override_default_provider(const uint64_t *input, size_t input_count,
                                                       uint64_t *output, size_t capacity) {
    size_t written_count;
    int32_t status = kswiftk_lean_batch_override_default_provider(
        LEAN_BATCH_VERSION, input, input_count, output, capacity, &written_count);
    return status == LEAN_BATCH_OK ? written_count : UINT64_MAX;
}

typedef struct {
    const uint64_t *input;
    size_t input_count;
    uint64_t *output;
    size_t capacity;
    size_t written;
    int invalid;
} interface_method_selection_io;

uint64_t kswiftk_lean_interface_method_selection_read_input(size_t context, uint64_t index) {
    interface_method_selection_io *io = (interface_method_selection_io *)context;
    if (index >= io->input_count) {
        io->invalid = 1;
        return 0;
    }
    return io->input[index];
}

lean_object *kswiftk_lean_interface_method_selection_write_output(size_t context, uint64_t index,
                                                                  uint64_t value, lean_object *world) {
    (void)world;
    interface_method_selection_io *io = (interface_method_selection_io *)context;
    if (index >= io->capacity) {
        io->invalid = 1;
        return lean_io_result_mk_ok(lean_box(0));
    }
    io->output[index] = value;
    io->written += 1;
    return lean_io_result_mk_ok(lean_box(0));
}

uint64_t kswiftk_lean_parser_interface_method_selection(const uint64_t *input, size_t input_count,
                                                        uint64_t *output, size_t capacity) {
    if (!prepare_thread()) {
        return UINT64_MAX;
    }
    interface_method_selection_io io = {.input = input, .input_count = input_count, .output = output,
                                        .capacity = capacity, .written = 0, .invalid = 0};
    lean_object *result = kswiftk_lean_interface_method_selection_compute((size_t)&io, input_count, lean_io_mk_world());
    uint64_t encoded = unpack_scan_result(result);
    if (encoded == UINT64_MAX || io.invalid || io.written != encoded || encoded > capacity) {
        return UINT64_MAX;
    }
    return encoded;
}

typedef struct {
    const uint64_t *input;
    size_t input_count;
    uint64_t *output;
    size_t capacity;
    size_t written;
    int invalid;
} finally_cleanup_io;

uint64_t kswiftk_lean_finally_cleanup_read_input(size_t context, uint64_t index) {
    finally_cleanup_io *io = (finally_cleanup_io *)context;
    if (index >= io->input_count) {
        io->invalid = 1;
        return 0;
    }
    return io->input[index];
}

lean_object *kswiftk_lean_finally_cleanup_write_output(size_t context, uint64_t index, uint64_t value,
                                                       lean_object *world) {
    (void)world;
    finally_cleanup_io *io = (finally_cleanup_io *)context;
    if (index >= io->capacity) {
        io->invalid = 1;
        return lean_io_result_mk_ok(lean_box(0));
    }
    io->output[index] = value;
    io->written += 1;
    return lean_io_result_mk_ok(lean_box(0));
}

uint64_t kswiftk_lean_parser_finally_cleanup(const uint64_t *input, size_t input_count,
                                             uint64_t *output, size_t capacity) {
    if (!prepare_thread()) {
        return UINT64_MAX;
    }
    finally_cleanup_io io = {.input = input, .input_count = input_count, .output = output,
                             .capacity = capacity, .written = 0, .invalid = 0};
    lean_object *result = kswiftk_lean_finally_cleanup_compute((size_t)&io, input_count, lean_io_mk_world());
    uint64_t encoded = unpack_scan_result(result);
    if (encoded == UINT64_MAX || io.invalid || io.written != encoded || encoded > capacity) {
        return UINT64_MAX;
    }
    return encoded;
}

typedef struct {
    const uint64_t *input;
    size_t input_count;
    uint64_t *output;
    size_t capacity;
    size_t written;
    int invalid;
} signature_variance_prefix_io;

uint64_t kswiftk_lean_signature_variance_prefix_read_input(size_t context, uint64_t index) {
    signature_variance_prefix_io *io = (signature_variance_prefix_io *)context;
    if (index >= io->input_count) {
        io->invalid = 1;
        return 0;
    }
    return io->input[index];
}

lean_object *kswiftk_lean_signature_variance_prefix_write_output(size_t context, uint64_t index,
                                                                 uint64_t value, lean_object *world) {
    (void)world;
    signature_variance_prefix_io *io = (signature_variance_prefix_io *)context;
    if (index >= io->capacity) {
        io->invalid = 1;
        return lean_io_result_mk_ok(lean_box(0));
    }
    io->output[index] = value;
    io->written += 1;
    return lean_io_result_mk_ok(lean_box(0));
}

uint64_t kswiftk_lean_parser_signature_variance_prefix(const uint64_t *input, size_t input_count,
                                                       uint64_t *output, size_t capacity) {
    if (!prepare_thread()) {
        return UINT64_MAX;
    }
    signature_variance_prefix_io io = {.input = input, .input_count = input_count, .output = output,
                                       .capacity = capacity, .written = 0, .invalid = 0};
    lean_object *result = kswiftk_lean_signature_variance_prefix_compute((size_t)&io, input_count, lean_io_mk_world());
    uint64_t encoded = unpack_scan_result(result);
    if (encoded == UINT64_MAX || io.invalid || io.written != encoded || encoded > capacity) {
        return UINT64_MAX;
    }
    return encoded;
}




typedef struct {
    const uint64_t *input;
    size_t input_count;
    uint64_t *output;
    size_t capacity;
    size_t written;
    int invalid;
} tailrec_io;

uint64_t kswiftk_lean_tailrec_read_input(size_t context, uint64_t index) {
    tailrec_io *io = (tailrec_io *)context;
    if (index >= io->input_count) {
        io->invalid = 1;
        return 0;
    }
    return io->input[index];
}

lean_object *kswiftk_lean_tailrec_write_output(size_t context, uint64_t index,
                                             uint64_t value, lean_object *world) {
    (void)world;
    tailrec_io *io = (tailrec_io *)context;
    if (index >= io->capacity) {
        io->invalid = 1;
        return lean_io_result_mk_ok(lean_box(0));
    }
    io->output[index] = value;
    io->written += 1;
    return lean_io_result_mk_ok(lean_box(0));
}

uint64_t kswiftk_lean_parser_tailrec(const uint64_t *input, size_t input_count,
                                   uint64_t *output, size_t capacity) {
    if (!prepare_thread()) {
        return UINT64_MAX;
    }
    tailrec_io io = {.input = input, .input_count = input_count, .output = output,
                     .capacity = capacity, .written = 0, .invalid = 0};
    lean_object *result = kswiftk_lean_tailrec_compute((size_t)&io, input_count, lean_io_mk_world());
    uint64_t encoded = unpack_scan_result(result);
    if (encoded == UINT64_MAX || io.invalid || io.written != encoded || encoded > capacity) {
        return UINT64_MAX;
    }
    return encoded;
}

typedef struct {
    const uint64_t *input;
    size_t input_count;
    uint64_t *output;
    size_t capacity;
    size_t written;
    int invalid;
} signature_class_refs_io;

uint64_t kswiftk_lean_signature_class_refs_read_input(size_t context, uint64_t index) {
    signature_class_refs_io *io = (signature_class_refs_io *)context;
    if (index >= io->input_count) {
        io->invalid = 1;
        return 0;
    }
    return io->input[index];
}

lean_object *kswiftk_lean_signature_class_refs_write_output(size_t context, uint64_t index,
                                                            uint64_t value, lean_object *world) {
    (void)world;
    signature_class_refs_io *io = (signature_class_refs_io *)context;
    if (index >= io->capacity) {
        io->invalid = 1;
        return lean_io_result_mk_ok(lean_box(0));
    }
    io->output[index] = value;
    io->written += 1;
    return lean_io_result_mk_ok(lean_box(0));
}

uint64_t kswiftk_lean_parser_signature_class_refs(const uint64_t *input, size_t input_count,
                                                  uint64_t *output, size_t capacity) {
    if (!prepare_thread()) {
        return UINT64_MAX;
    }
    signature_class_refs_io io = {.input = input, .input_count = input_count, .output = output,
                                  .capacity = capacity, .written = 0, .invalid = 0};
    lean_object *result = kswiftk_lean_signature_class_refs_compute((size_t)&io, input_count, lean_io_mk_world());
    uint64_t encoded = unpack_scan_result(result);
    if (encoded == UINT64_MAX || io.invalid || io.written != encoded || encoded > capacity) {
        return UINT64_MAX;
    }
    return encoded;
}

uint16_t kswiftk_lean_kotlin_metadata_read_unit(size_t input, size_t index) {
    return ((const uint16_t *)input)[index];
}

size_t kswiftk_lean_parser_kotlin_metadata(const uint16_t *input, size_t count,
                                         uint8_t first_chunk_nonempty, size_t limit,
                                         uint8_t *output, size_t capacity) {
    if (!prepare_thread()) {
        return SIZE_MAX - 1;
    }
    lean_object *result = kswiftk_lean_kotlin_metadata_compute((size_t)input, count, first_chunk_nonempty, limit);
    if (lean_is_scalar(result)) {
        return SIZE_MAX;
    }
    lean_object *bytes = lean_ctor_get(result, 0);
    size_t size = lean_sarray_size(bytes);
    if (size > capacity) {
        lean_dec_ref(result);
        return SIZE_MAX - 1;
    }
    if (size != 0) {
        memcpy(output, lean_sarray_cptr(bytes), size);
    }
    lean_dec_ref(result);
    return size;
}


size_t kswiftk_lean_parser_method_descriptor(const uint8_t *input, size_t length, size_t *ends) {
    if (!prepare_thread()) return SIZE_MAX;
    lean_object *bytes = lean_alloc_sarray(1, length, length);
    if (length) memcpy(lean_sarray_cptr(bytes), input, length);
    lean_object *result = kswiftk_lean_method_descriptor_ends(bytes);
    size_t count = lean_array_size(result);
    if (count <= length) {
        for (size_t i = 0; i < count; ++i) {
            ends[i] = lean_usize_of_nat(lean_array_get_core(result, i));
        }
    }
    lean_dec(result);
    return count <= length ? count : SIZE_MAX;
}

size_t kswiftk_lean_parser_deflate_huffman(const intptr_t *lengths, size_t count,
                                         uint64_t *cells, size_t capacity) {
    if (!prepare_thread()) {
        return 0;
    }
    lean_object *input = lean_alloc_array(count, count);
    for (size_t i = 0; i < count; ++i) {
        lean_array_set_core(input, i, lean_box_uint64((uint64_t)lengths[i]));
    }
    lean_object *output = kswiftk_lean_deflate_huffman_compute(input);
    size_t size = lean_array_size(output);
    if (size > capacity) {
        lean_dec_ref(output);
        return 0;
    }
    for (size_t i = 0; i < size; ++i) {
        cells[i] = lean_unbox_uint64(lean_array_get_core(output, i));
    }
    lean_dec_ref(output);
    return size;
}
