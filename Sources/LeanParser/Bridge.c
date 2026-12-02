#include <lean/lean.h>
#include <pthread.h>
#include <string.h>
#include <stdlib.h>
#include <string.h>

typedef uint32_t (*read_token_fn)(void *, size_t);
typedef uint64_t (*read_string_token_fn)(void *, size_t);
typedef void (*record_cache_fn)(void *, size_t, size_t, uint8_t);
typedef void (*report_budget_fn)(void *, size_t);
typedef void (*emit_lambda_parameter_range_fn)(void *, size_t, size_t);
typedef uint64_t (*parse_file_item_fn)(void *, uint8_t);
typedef size_t (*emit_file_item_fn)(void *, uint8_t, size_t);
typedef uint8_t (*constraint_bound_subtype_fn)(void *, uint32_t, uint32_t);
typedef void (*constraint_bound_output_fn)(void *, uint8_t, size_t, uint32_t, uint64_t);
typedef void (*write_local_destructuring_fn)(void *, size_t, size_t, size_t);
typedef void (*liveness_write_word_fn)(void *, size_t, size_t, uint64_t, uint8_t);

typedef struct {
    void *state;
    read_token_fn read_token;
    record_cache_fn record_cache;
    report_budget_fn report_budget;
    emit_lambda_parameter_range_fn emit_lambda_parameter_range;
    void *file_state;
    parse_file_item_fn parse_file_item;
    emit_file_item_fn emit_file_item;
    write_local_destructuring_fn write_local_destructuring;
} parser_callbacks;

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
extern lean_object *initialize_ParserProofs_Runtime_DeclarationVisibilityFFI(uint8_t builtin, lean_object *world);
extern uint64_t kswiftk_lean_declaration_visibility(uint8_t modifiers);
extern uint8_t kswiftk_lean_accessor_visibility(uint8_t property, uint8_t getter, uint8_t setter);
extern lean_object *initialize_ParserProofs_Runtime_SymbolRecognitionFFI(uint8_t builtin, lean_object *world);
extern lean_object *initialize_ParserProofs_Runtime_LexerTriviaFFI(uint8_t builtin, lean_object *world);
extern lean_object *initialize_ParserProofs_Runtime_GCRootFramePlanFFI(uint8_t builtin, lean_object *world);
extern lean_object *initialize_ParserProofs_Runtime_InlineExpansionBudgetFFI(uint8_t builtin, lean_object *world);
extern lean_object *initialize_ParserProofs_Runtime_ExternalCalleeNamesFFI(uint8_t builtin, lean_object *world);
extern lean_object *kswiftk_lean_inline_budget_compute(size_t context, uint64_t input_count, lean_object *world);

extern lean_object *initialize_ParserProofs_Runtime_BlockNormalizationFFI(uint8_t builtin, lean_object *world);
extern lean_object *kswiftk_lean_blocknorm_compute(size_t context, uint64_t count, lean_object *world);
extern lean_object *initialize_ParserProofs_Runtime_TailrecPlanFFI(uint8_t builtin, lean_object *world);
extern lean_object *kswiftk_lean_tailrec_compute(size_t context, uint64_t input_count, lean_object *world);
extern lean_object *initialize_ParserProofs_Runtime_PropertyAccessorSlotsFFI(uint8_t builtin, lean_object *world);
extern lean_object *kswiftk_lean_propaccessor_slots_compute(size_t context, uint64_t input_count, lean_object *world);
extern lean_object *initialize_ParserProofs_Runtime_ExternalPhysicalSignatureFFI(uint8_t builtin, lean_object *world);
extern lean_object *initialize_ParserProofs_Runtime_PhysicalTypeLoweringFFI(uint8_t builtin, lean_object *world);
extern lean_object *kswiftk_lean_externsig_compute(size_t context, uint64_t input_count, lean_object *world);

extern lean_object *initialize_ParserProofs_Runtime_SourcePositionsFFI(uint8_t builtin, lean_object *world);
extern lean_object *kswiftk_lean_source_compute_line_starts(lean_obj_arg bytes);
extern lean_object *kswiftk_lean_source_compute_window(size_t context, size_t count, size_t file_size,
                                                      lean_obj_arg coordinate, lean_obj_arg character,
                                                      uint8_t by_line);
extern lean_object *kswiftk_lean_source_compute_column(lean_obj_arg text, lean_obj_arg character,
                                                      uint8_t to_utf8);

static uint64_t unpack_scan_result(lean_object *result);
extern lean_object *kswiftk_lean_inline_budget_compute(size_t context, uint64_t input_count, lean_object *world);
extern lean_object *initialize_ParserProofs_Runtime_InlineLabelRelocationFFI(uint8_t builtin, lean_object *world);
extern lean_object *kswiftk_lean_inline_labels_compute(size_t context, uint64_t input_count, lean_object *world);
extern lean_object *initialize_ParserProofs_Runtime_GCFrameExitPlanFFI(uint8_t builtin, lean_object *world);
extern lean_object *initialize_ParserProofs_Runtime_ValueClassReadPlanFFI(uint8_t builtin, lean_object *world);
extern lean_object *initialize_ParserProofs_Runtime_IntegerNarrowingFFI(uint8_t builtin, lean_object *world);
extern lean_object *kswiftk_lean_gcframe_exit_compute(size_t context, uint64_t input_count, lean_object *world);

extern lean_object *kswiftk_lean_gc_root_frame_plan_compute(size_t context, size_t parameter_count,
                                                            size_t expression_count, lean_object *world);
extern lean_object *initialize_ParserProofs_Runtime_StackMapFramesFFI(uint8_t builtin, lean_object *world);
extern lean_object *initialize_ParserProofs_Runtime_JVMConstantPoolFFI(uint8_t builtin, lean_object *world);
extern uint32_t kswiftk_lean_jvm_constant_pool_place(uint16_t occupied, uint16_t existing, uint8_t tag);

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
extern uint64_t kswiftk_lean_symbol_recognition_from_bytes(uint8_t first, uint8_t second,
                                                           uint8_t third, uint8_t fourth,
                                                           uint8_t fifth, uint8_t count);
extern lean_object *initialize_ParserProofs_Runtime_IdentifierRecognitionFFI(uint8_t builtin, lean_object *world);
extern uint64_t kswiftk_lean_identifier_recognition_from_bytes(size_t source, size_t count);
extern uint64_t kswiftk_lean_lexer_trivia_scan(size_t base, size_t count, size_t start);
extern lean_object *kswiftk_lean_stackmap_frames_compute(size_t context, uint64_t count,
                                                        lean_object *world);

static uint64_t unpack_scan_result(lean_object *result);

typedef struct {
    const uint64_t *input;
    uint64_t *output;
    size_t input_count;
    size_t capacity;
    size_t written;
    int invalid;
} stackmap_frames_io;

extern lean_object *kswiftk_lean_leb128_unsigned_compute(size_t context, uint64_t value,
                                                        lean_object *world);
extern lean_object *kswiftk_lean_leb128_signed_compute(size_t context, uint64_t bits,
                                                      lean_object *world);
extern lean_object *initialize_ParserProofs_Runtime_ControlFlowBlocksFFI(uint8_t builtin, lean_object *world);
extern lean_object *kswiftk_lean_control_flow_blocks_compute(size_t context, uint64_t input_count,
                                                             lean_object *world);
extern lean_object *initialize_ParserProofs_Runtime_CoroutineReachabilityFFI(uint8_t builtin, lean_object *world);
extern lean_object *kswiftk_lean_coroutine_reachability_compute(size_t context, uint64_t input_count,
                                                               lean_object *world);
extern lean_object *initialize_ParserProofs_Runtime_KIRReadInputFFI(uint8_t builtin, lean_object *world);
extern lean_object *kswiftk_lean_kir_read_plan_compute(size_t context, uint64_t input_count,
                                                       lean_object *world);
extern lean_object *initialize_ParserProofs_Runtime_ConstructorDelegationFFI(uint8_t builtin, lean_object *world);
extern lean_object *kswiftk_lean_constructor_delegation_compute(size_t context, uint64_t count,
                                                                uint8_t has_primary_syntax, uint8_t has_superclass,
                                                                lean_object *world);
extern lean_object *initialize_ParserProofs_Runtime_NullAssertPlanFFI(uint8_t builtin, lean_object *world);
extern lean_object *initialize_ParserProofs_Runtime_ProjectionCompositionFFI(uint8_t builtin, lean_object *world);
extern lean_object *initialize_ParserProofs_Runtime_OverrideVisibilityFFI(uint8_t builtin, lean_object *world);

extern lean_object *initialize_ParserProofs_Runtime_CoroutineResumePlanFFI(uint8_t builtin, lean_object *world);
extern lean_object *initialize_ParserProofs_Runtime_ClosureCapturePlanFFI(uint8_t builtin, lean_object *world);
extern lean_object *initialize_ParserProofs_Runtime_FinallyCleanupPlanFFI(uint8_t builtin, lean_object *world);
extern lean_object *kswiftk_lean_finally_cleanup_compute(size_t context, uint64_t input_count, lean_object *world);
extern lean_object *initialize_ParserProofs_Runtime_SignatureVariancePrefixFFI(uint8_t builtin, lean_object *world);
extern lean_object *kswiftk_lean_signature_variance_prefix_compute(size_t context, uint64_t input_count,
                                                                   lean_object *world);
extern lean_object *initialize_ParserProofs_Runtime_SuspendArgumentReshapeFFI(uint8_t builtin, lean_object *world);
extern lean_object *kswiftk_lean_suspend_argument_reshape_compute(size_t context, uint64_t input_count,
                                                                  lean_object *world);
extern lean_object *initialize_ParserProofs_Runtime_VerificationTypeTagFFI(uint8_t builtin, lean_object *world);
extern lean_object *kswiftk_lean_verification_type_tag_compute(size_t context, uint64_t input_count,
                                                               lean_object *world);
extern lean_object *initialize_ParserProofs_Runtime_JVMNumericConversionFFI(uint8_t builtin, lean_object *world);
extern uint32_t kswiftk_lean_jvm_numeric_conversion(uint8_t source, uint8_t target);
extern uint8_t kswiftk_lean_jvm_narrowing_opcode(uint8_t kind);
extern lean_object *initialize_ParserProofs_Runtime_ValueClassCarrierFFI(uint8_t builtin, lean_object *world);
extern lean_object *kswiftk_lean_value_class_carrier_compute(size_t context, uint64_t input_count,
                                                             lean_object *world);
extern lean_object *initialize_ParserProofs_Runtime_DefaultMaskLayoutFFI(uint8_t builtin, lean_object *world);
extern lean_object *kswiftk_lean_default_mask_layout_compute(size_t context, uint64_t input_count,
                                                             lean_object *world);
extern lean_object *initialize_ParserProofs_Runtime_ComposeMaskPlanFFI(uint8_t builtin, lean_object *world);
extern lean_object *kswiftk_lean_compose_mask_plan_compute(size_t context, uint64_t input_count,
                                                           lean_object *world);
extern lean_object *initialize_ParserProofs_Runtime_GCRootClearanceFFI(uint8_t builtin, lean_object *world);
extern lean_object *kswiftk_lean_gcroot_clearance_compute(size_t context, uint64_t input_count,
                                                          lean_object *world);
extern lean_object *initialize_ParserProofs_Runtime_AdaptedReferenceRoutingFFI(uint8_t builtin, lean_object *world);
extern lean_object *kswiftk_lean_adapted_reference_routing_compute(size_t context, uint64_t input_count,
                                                                   lean_object *world);
extern lean_object *initialize_ParserProofs_Runtime_ConstraintBoundPropagationFFI(uint8_t builtin, lean_object *world);
extern lean_object *kswiftk_lean_constraint_bounds_compute(size_t context, size_t record_count, size_t row_count,
                                                           size_t variable_count, lean_object *world);
extern lean_object *initialize_ParserProofs_Runtime_OverloadSelectionFFI(uint8_t builtin, lean_object *world);
extern uint64_t kswiftk_lean_overload_selection_compute(size_t context, size_t candidate_count);
extern lean_object *initialize_ParserProofs_Runtime_AnnotationUseSiteTargetFFI(uint8_t builtin, lean_object *world);
extern lean_object *initialize_ParserProofs_Runtime_OverrideDefaultProviderFFI(uint8_t builtin, lean_object *world);
extern lean_object *kswiftk_lean_override_default_provider_compute(size_t context, size_t input_count,
                                                                   lean_object *world);
extern lean_object *initialize_ParserProofs_Runtime_InterfaceMethodSelectionFFI(uint8_t builtin, lean_object *world);
extern lean_object *kswiftk_lean_interface_method_selection_compute(size_t context, uint64_t input_count,
                                                                    lean_object *world);
extern lean_object *initialize_ParserProofs_MethodDescriptor(uint8_t builtin, lean_object *world);
extern lean_object *kswiftk_lean_method_descriptor_ends(lean_obj_arg bytes);
extern lean_object *initialize_ParserProofs_Runtime_DeflateHuffmanFFI(uint8_t builtin, lean_object *world);
extern lean_object *kswiftk_lean_deflate_huffman_compute(lean_object *lengths);
extern lean_object *initialize_ParserProofs_Runtime_WasmControlFlowIntervalsFFI(uint8_t builtin, lean_object *world);
extern lean_object *kswiftk_lean_wasm_control_flow_intervals_compute(size_t context, uint64_t input_count,
                                                                    lean_object *world);
extern lean_object *initialize_ParserProofs_Runtime_SignatureClassRefsFFI(uint8_t builtin, lean_object *world);
extern lean_object *initialize_ParserProofs_Runtime_KotlinMetadataFFI(uint8_t builtin, lean_object *world);
extern lean_object *kswiftk_lean_kotlin_metadata_compute(size_t input, size_t count,
                                                        uint8_t first_chunk_nonempty, size_t limit);
extern lean_object *kswiftk_lean_signature_class_refs_compute(size_t context, uint64_t input_count,
                                                              lean_object *world);
extern lean_object *initialize_ParserProofs_Runtime_ConstantIntegerArithmeticFFI(uint8_t builtin, lean_object *world);
extern lean_object *kswiftk_lean_constant_integer_evaluate(uint8_t width, uint8_t op, uint64_t lhs,
                                                           uint64_t rhs);
extern lean_object *initialize_ParserProofs_Runtime_MavenVersionFFI(uint8_t builtin, lean_object *world);
extern lean_object *kswiftk_lean_maven_version_compute(
    size_t left, size_t left_size, size_t right, size_t right_size, lean_object *world);

static uint64_t unpack_scan_result(lean_object *result);

typedef struct {
    uint8_t *bytes;
    size_t capacity;
    size_t written;
    int invalid;
} leb128_output;
extern lean_object *kswiftk_lean_lambda_parameter_ranges(size_t context, size_t count,
                                                        uint8_t preserve_empty, lean_object *world);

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

typedef enum {
    LEAN_BATCH_OK = 0,
    LEAN_BATCH_UNSUPPORTED_VERSION = 1,
    LEAN_BATCH_INVALID_BUFFER = 2,
    LEAN_BATCH_INPUT_OUT_OF_BOUNDS = 3,
    LEAN_BATCH_OUTPUT_TOO_SMALL = 4,
    LEAN_BATCH_LEAN_FAILURE = 5,
    LEAN_BATCH_RUNTIME_UNAVAILABLE = 6,
} lean_batch_status;

enum { LEAN_BATCH_VERSION = 1 };

typedef struct {
    const uint64_t *input;
    size_t input_count;
    uint64_t *output;
    size_t output_capacity;
    size_t written;
    lean_batch_status status;
} lean_batch_io;

typedef lean_object *(*lean_batch_compute)(size_t, size_t, lean_object *);

static lean_object *batch_error(lean_batch_io *io, lean_batch_status status, const char *message) {
    if (io->status == LEAN_BATCH_OK) {
        io->status = status;
    }
    return lean_io_result_mk_error(lean_mk_io_user_error(lean_mk_string(message)));
}

lean_object *kswiftk_lean_batch_read(size_t context, size_t index, lean_object *world) {
    (void)world;
    lean_batch_io *io = (lean_batch_io *)context;
    if (index >= io->input_count) {
        return batch_error(io, LEAN_BATCH_INPUT_OUT_OF_BOUNDS, "Lean batch input index out of bounds");
    }
    return lean_io_result_mk_ok(lean_box_uint64(io->input[index]));
}

lean_object *kswiftk_lean_batch_append(size_t context, uint64_t value, lean_object *world) {
    (void)world;
    lean_batch_io *io = (lean_batch_io *)context;
    if (io->written >= io->output_capacity) {
        return batch_error(io, LEAN_BATCH_OUTPUT_TOO_SMALL, "Lean batch output buffer too small");
    }
    io->output[io->written++] = value;
    return lean_io_result_mk_ok(lean_box(0));
}

static int32_t run_lean_batch(uint32_t version, const uint64_t *input, size_t input_count,
                              uint64_t *output, size_t output_capacity, size_t *written_count,
                              lean_batch_compute compute) {
    if (written_count == NULL) return LEAN_BATCH_INVALID_BUFFER;
    *written_count = 0;
    if (version != LEAN_BATCH_VERSION) return LEAN_BATCH_UNSUPPORTED_VERSION;
    if ((input == NULL && input_count != 0) || (output == NULL && output_capacity != 0) ||
        input_count > SIZE_MAX / sizeof(*input) || output_capacity > SIZE_MAX / sizeof(*output)) {
        return LEAN_BATCH_INVALID_BUFFER;
    }
    if (!prepare_thread()) return LEAN_BATCH_RUNTIME_UNAVAILABLE;

    lean_batch_io io = {.input = input, .input_count = input_count, .output = output,
                        .output_capacity = output_capacity, .written = 0, .status = LEAN_BATCH_OK};
    lean_object *result = compute((size_t)&io, input_count, lean_io_mk_world());
    bool success = lean_io_result_is_ok(result);
    lean_dec_ref(result);
    if (io.status != LEAN_BATCH_OK) return io.status;
    if (!success) return LEAN_BATCH_LEAN_FAILURE;
    *written_count = io.written;
    return LEAN_BATCH_OK;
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
    lean_object *string_literal_scan_result = initialize_ParserProofs_Runtime_StringLiteralScanFFI(1, lean_io_mk_world());
    ok = lean_io_result_is_ok(string_literal_scan_result);
    lean_dec_ref(string_literal_scan_result);
    if (!ok) {
        return 0;
    }
    lean_object *visibility_result = initialize_ParserProofs_Runtime_DeclarationVisibilityFFI(1, lean_io_mk_world());
    ok = lean_io_result_is_ok(visibility_result);
    lean_dec_ref(visibility_result);
    if (!ok) {
        return 0;
    }
    lean_object *symbol_recognition_result = initialize_ParserProofs_Runtime_SymbolRecognitionFFI(1, lean_io_mk_world());
    ok = lean_io_result_is_ok(symbol_recognition_result);
    lean_dec_ref(symbol_recognition_result);
    if (!ok) {
        return 0;
    }
    lean_object *identifier_recognition_result = initialize_ParserProofs_Runtime_IdentifierRecognitionFFI(1, lean_io_mk_world());
    ok = lean_io_result_is_ok(identifier_recognition_result);
    lean_dec_ref(identifier_recognition_result);
    if (!ok) {
        return 0;
    }

    lean_object *wasm_branch_depth_result = initialize_ParserProofs_Runtime_WasmBranchDepth(1, lean_io_mk_world());
    ok = lean_io_result_is_ok(wasm_branch_depth_result);
    lean_dec_ref(wasm_branch_depth_result);
    if (!ok) {
        return 0;
    }
    lean_object *trivia_result = initialize_ParserProofs_Runtime_LexerTriviaFFI(1, lean_io_mk_world());
    ok = lean_io_result_is_ok(trivia_result);
    lean_dec_ref(trivia_result);
    if (!ok) {
        return 0;
    }
    lean_object *coroutine_liveness_result = initialize_ParserProofs_Runtime_CoroutineLivenessFFI(1, lean_io_mk_world());
    ok = lean_io_result_is_ok(coroutine_liveness_result);
    lean_dec_ref(coroutine_liveness_result);
    if (!ok) {
        return 0;
    }
    lean_object *gc_root_result = initialize_ParserProofs_Runtime_GCRootFramePlanFFI(1, lean_io_mk_world());
    ok = lean_io_result_is_ok(gc_root_result);
    lean_dec_ref(gc_root_result);
    if (!ok) {
        return 0;
    }
    lean_object *blocknorm_result = initialize_ParserProofs_Runtime_BlockNormalizationFFI(1, lean_io_mk_world());
    ok = lean_io_result_is_ok(blocknorm_result);
    lean_dec_ref(blocknorm_result);

    if (!ok) {
        return 0;
    }
    lean_object *tailrec_result = initialize_ParserProofs_Runtime_TailrecPlanFFI(1, lean_io_mk_world());
    ok = lean_io_result_is_ok(tailrec_result);
    lean_dec_ref(tailrec_result);

    if (!ok) {
        return 0;
    }
    lean_object *stackmap_result = initialize_ParserProofs_Runtime_StackMapFramesFFI(1, lean_io_mk_world());
    ok = lean_io_result_is_ok(stackmap_result);
    lean_dec_ref(stackmap_result);

    if (!ok) {
        return 0;
    }
    lean_object *constant_pool_result = initialize_ParserProofs_Runtime_JVMConstantPoolFFI(1, lean_io_mk_world());
    ok = lean_io_result_is_ok(constant_pool_result);
    lean_dec_ref(constant_pool_result);
    if (!ok) {
        return 0;
    }
    lean_object *vcall_result = initialize_ParserProofs_Runtime_VirtualCallPlanFFI(1, lean_io_mk_world());
    ok = lean_io_result_is_ok(vcall_result);
    lean_dec_ref(vcall_result);
    if (!ok) {
        return 0;
    }
    lean_object *leb128_result = initialize_ParserProofs_Runtime_LEB128FFI(1, lean_io_mk_world());
    ok = lean_io_result_is_ok(leb128_result);
    lean_dec_ref(leb128_result);
    if (!ok) {
        return 0;
    }
    lean_object *wasm_data_result = initialize_ParserProofs_Runtime_WasmStaticDataLayoutFFI(1, lean_io_mk_world());
    ok = lean_io_result_is_ok(wasm_data_result);
    lean_dec_ref(wasm_data_result);
    if (!ok) {
        return 0;
    }
    lean_object *mutf8_result = initialize_ParserProofs_Runtime_JVMModifiedUTF8FFI(1, lean_io_mk_world());
    ok = lean_io_result_is_ok(mutf8_result);
    lean_dec_ref(mutf8_result);
    if (!ok) {
        return 0;
    }
    lean_object *control_flow_result = initialize_ParserProofs_Runtime_ControlFlowBlocksFFI(1, lean_io_mk_world());
    ok = lean_io_result_is_ok(control_flow_result);
    lean_dec_ref(control_flow_result);
    if (!ok) {
        return 0;
    }
    lean_object *reachability_result = initialize_ParserProofs_Runtime_CoroutineReachabilityFFI(1, lean_io_mk_world());
    ok = lean_io_result_is_ok(reachability_result);
    lean_dec_ref(reachability_result);

    if (!ok) {
        return 0;
    }
    lean_object *constructor_delegation_result = initialize_ParserProofs_Runtime_ConstructorDelegationFFI(1, lean_io_mk_world());
    ok = lean_io_result_is_ok(constructor_delegation_result);
    lean_dec_ref(constructor_delegation_result);
    if (!ok) {
        return 0;
    }
    lean_object *kir_read_result = initialize_ParserProofs_Runtime_KIRReadInputFFI(1, lean_io_mk_world());
    ok = lean_io_result_is_ok(kir_read_result);
    lean_dec_ref(kir_read_result);
    if (!ok) {
        return 0;
    }
    lean_object *nullassert_result = initialize_ParserProofs_Runtime_NullAssertPlanFFI(1, lean_io_mk_world());
    ok = lean_io_result_is_ok(nullassert_result);
    lean_dec_ref(nullassert_result);
    if (!ok) {
        return 0;
    }

    lean_object *projection_composition_result = initialize_ParserProofs_Runtime_ProjectionCompositionFFI(1, lean_io_mk_world());
    ok = lean_io_result_is_ok(projection_composition_result);
    lean_dec_ref(projection_composition_result);
    if (!ok) {
        return 0;
    }

    lean_object *override_visibility_result = initialize_ParserProofs_Runtime_OverrideVisibilityFFI(1, lean_io_mk_world());
    ok = lean_io_result_is_ok(override_visibility_result);
    lean_dec_ref(override_visibility_result);
    if (!ok) {
        return 0;
    }

    lean_object *resume_plan_result = initialize_ParserProofs_Runtime_CoroutineResumePlanFFI(1, lean_io_mk_world());
    ok = lean_io_result_is_ok(resume_plan_result);
    lean_dec_ref(resume_plan_result);
    if (!ok) {
        return 0;
    }
    lean_object *closure_capture_result = initialize_ParserProofs_Runtime_ClosureCapturePlanFFI(1, lean_io_mk_world());
    ok = lean_io_result_is_ok(closure_capture_result);
    lean_dec_ref(closure_capture_result);
    if (!ok) {
        return 0;
    }
    lean_object *finally_cleanup_result = initialize_ParserProofs_Runtime_FinallyCleanupPlanFFI(1, lean_io_mk_world());
    ok = lean_io_result_is_ok(finally_cleanup_result);
    lean_dec_ref(finally_cleanup_result);
    if (!ok) {
        return 0;
    }
    lean_object *inline_labels_result = initialize_ParserProofs_Runtime_InlineLabelRelocationFFI(1, lean_io_mk_world());
    ok = lean_io_result_is_ok(inline_labels_result);
    lean_dec_ref(inline_labels_result);
    if (!ok) {
        return 0;
    }
    lean_object *suspend_argument_reshape_result = initialize_ParserProofs_Runtime_SuspendArgumentReshapeFFI(1, lean_io_mk_world());
    ok = lean_io_result_is_ok(suspend_argument_reshape_result);
    lean_dec_ref(suspend_argument_reshape_result);
    if (!ok) {
        return 0;
    }
    lean_object *verification_type_tag_result = initialize_ParserProofs_Runtime_VerificationTypeTagFFI(1, lean_io_mk_world());
    ok = lean_io_result_is_ok(verification_type_tag_result);
    lean_dec_ref(verification_type_tag_result);
    if (!ok) {
        return 0;
    }
    lean_object *numeric_conversion_result = initialize_ParserProofs_Runtime_JVMNumericConversionFFI(1, lean_io_mk_world());
    ok = lean_io_result_is_ok(numeric_conversion_result);
    lean_dec_ref(numeric_conversion_result);
    if (!ok) {
        return 0;
    }
    lean_object *value_class_carrier_result = initialize_ParserProofs_Runtime_ValueClassCarrierFFI(1, lean_io_mk_world());
    ok = lean_io_result_is_ok(value_class_carrier_result);
    lean_dec_ref(value_class_carrier_result);
    if (!ok) {
        return 0;
    }
    lean_object *default_mask_layout_result = initialize_ParserProofs_Runtime_DefaultMaskLayoutFFI(1, lean_io_mk_world());
    ok = lean_io_result_is_ok(default_mask_layout_result);
    lean_dec_ref(default_mask_layout_result);
    if (!ok) {
        return 0;
    }
    lean_object *compose_mask_plan_result = initialize_ParserProofs_Runtime_ComposeMaskPlanFFI(1, lean_io_mk_world());
    ok = lean_io_result_is_ok(compose_mask_plan_result);
    lean_dec_ref(compose_mask_plan_result);
    if (!ok) {
        return 0;
    }
    lean_object *gcroot_clearance_result = initialize_ParserProofs_Runtime_GCRootClearanceFFI(1, lean_io_mk_world());
    ok = lean_io_result_is_ok(gcroot_clearance_result);
    lean_dec_ref(gcroot_clearance_result);
    if (!ok) {
        return 0;
    }
    lean_object *adapted_reference_routing_result = initialize_ParserProofs_Runtime_AdaptedReferenceRoutingFFI(1, lean_io_mk_world());
    ok = lean_io_result_is_ok(adapted_reference_routing_result);
    lean_dec_ref(adapted_reference_routing_result);
    if (!ok) {
        return 0;
    }
    lean_object *constraint_bounds_result = initialize_ParserProofs_Runtime_ConstraintBoundPropagationFFI(1, lean_io_mk_world());
    ok = lean_io_result_is_ok(constraint_bounds_result);
    lean_dec_ref(constraint_bounds_result);
    if (!ok) {
        return 0;
    }
    lean_object *overload_selection_result = initialize_ParserProofs_Runtime_OverloadSelectionFFI(1, lean_io_mk_world());
    ok = lean_io_result_is_ok(overload_selection_result);
    lean_dec_ref(overload_selection_result);
    if (!ok) {
        return 0;
    }
    lean_object *annotation_use_site_result = initialize_ParserProofs_Runtime_AnnotationUseSiteTargetFFI(1, lean_io_mk_world());
    ok = lean_io_result_is_ok(annotation_use_site_result);
    lean_dec_ref(annotation_use_site_result);
    if (!ok) {
        return 0;
    }
    lean_object *override_default_provider_result = initialize_ParserProofs_Runtime_OverrideDefaultProviderFFI(1, lean_io_mk_world());
    ok = lean_io_result_is_ok(override_default_provider_result);
    lean_dec_ref(override_default_provider_result);
    if (!ok) {
        return 0;
    }
    lean_object *interface_method_selection_result = initialize_ParserProofs_Runtime_InterfaceMethodSelectionFFI(1, lean_io_mk_world());
    ok = lean_io_result_is_ok(interface_method_selection_result);
    lean_dec_ref(interface_method_selection_result);
    if (!ok) {
        return 0;
    }
    lean_object *signature_variance_prefix_result = initialize_ParserProofs_Runtime_SignatureVariancePrefixFFI(1, lean_io_mk_world());
    ok = lean_io_result_is_ok(signature_variance_prefix_result);
    lean_dec_ref(signature_variance_prefix_result);
    if (!ok) {
        return 0;
    }
    lean_object *descriptor_result = initialize_ParserProofs_MethodDescriptor(1, lean_io_mk_world());
    ok = lean_io_result_is_ok(descriptor_result);
    lean_dec_ref(descriptor_result);
    if (!ok) return 0;
    lean_object *deflate_huffman_result = initialize_ParserProofs_Runtime_DeflateHuffmanFFI(1, lean_io_mk_world());
    ok = lean_io_result_is_ok(deflate_huffman_result);
    lean_dec_ref(deflate_huffman_result);
    if (!ok) {
        return 0;
    }
    lean_object *wasm_intervals_result = initialize_ParserProofs_Runtime_WasmControlFlowIntervalsFFI(1, lean_io_mk_world());
    ok = lean_io_result_is_ok(wasm_intervals_result);
    lean_dec_ref(wasm_intervals_result);
    if (!ok) {
        return 0;
    }
    lean_object *signature_class_refs_result = initialize_ParserProofs_Runtime_SignatureClassRefsFFI(1, lean_io_mk_world());
    ok = lean_io_result_is_ok(signature_class_refs_result);
    lean_dec_ref(signature_class_refs_result);
    if (!ok) {
        return 0;
    }
    lean_object *maven_version_result = initialize_ParserProofs_Runtime_MavenVersionFFI(1, lean_io_mk_world());
    ok = lean_io_result_is_ok(maven_version_result);
    lean_dec_ref(maven_version_result);
    if (!ok) {
        return 0;
    }
    lean_object *propaccessor_slots_result = initialize_ParserProofs_Runtime_PropertyAccessorSlotsFFI(1, lean_io_mk_world());
    ok = lean_io_result_is_ok(propaccessor_slots_result);
    lean_dec_ref(propaccessor_slots_result);
    if (!ok) {
        return 0;
    }
    lean_object *kotlin_metadata_result = initialize_ParserProofs_Runtime_KotlinMetadataFFI(1, lean_io_mk_world());
    ok = lean_io_result_is_ok(kotlin_metadata_result);
    lean_dec_ref(kotlin_metadata_result);
    if (!ok) {
        return 0;
    }
    lean_object *local_destructuring_result = initialize_ParserProofs_Runtime_LocalDestructuringFFI(1, lean_io_mk_world());
    ok = lean_io_result_is_ok(local_destructuring_result);
    lean_dec_ref(local_destructuring_result);
    if (!ok) {
        return 0;
    }
    lean_object *inline_budget_result = initialize_ParserProofs_Runtime_InlineExpansionBudgetFFI(1, lean_io_mk_world());
    ok = lean_io_result_is_ok(inline_budget_result);
    lean_dec_ref(inline_budget_result);
    if (!ok) {
        return 0;
    }
    lean_object *callee_names_result = initialize_ParserProofs_Runtime_ExternalCalleeNamesFFI(1, lean_io_mk_world());
    ok = lean_io_result_is_ok(callee_names_result);
    lean_dec_ref(callee_names_result);

    if (!ok) {
        return 0;
    }

    lean_object *externsig_result = initialize_ParserProofs_Runtime_ExternalPhysicalSignatureFFI(1, lean_io_mk_world());
    ok = lean_io_result_is_ok(externsig_result);
    lean_dec_ref(externsig_result);
    if (!ok) {
        return 0;
    }
    lean_object *physical_lowering_result = initialize_ParserProofs_Runtime_PhysicalTypeLoweringFFI(1, lean_io_mk_world());
    ok = lean_io_result_is_ok(physical_lowering_result);
    lean_dec_ref(physical_lowering_result);
    if (!ok) {
        return 0;
    }
    lean_object *gcframe_exit_result = initialize_ParserProofs_Runtime_GCFrameExitPlanFFI(1, lean_io_mk_world());
    ok = lean_io_result_is_ok(gcframe_exit_result);
    lean_dec_ref(gcframe_exit_result);
    if (!ok) {
        return 0;
    }
    lean_object *source_positions_result = initialize_ParserProofs_Runtime_SourcePositionsFFI(1, lean_io_mk_world());
    ok = lean_io_result_is_ok(source_positions_result);
    lean_dec_ref(source_positions_result);
    if (!ok) {
        return 0;
    }
    lean_object *valueclass_read_result = initialize_ParserProofs_Runtime_ValueClassReadPlanFFI(1, lean_io_mk_world());
    ok = lean_io_result_is_ok(valueclass_read_result);
    lean_dec_ref(valueclass_read_result);
    if (!ok) {
        return 0;
    }
    lean_object *integer_arithmetic_result = initialize_ParserProofs_Runtime_ConstantIntegerArithmeticFFI(1, lean_io_mk_world());
    ok = lean_io_result_is_ok(integer_arithmetic_result);
    lean_dec_ref(integer_arithmetic_result);
    if (!ok) {
        return 0;
    }
    lean_object *integer_narrowing_result = initialize_ParserProofs_Runtime_IntegerNarrowingFFI(1, lean_io_mk_world());
    ok = lean_io_result_is_ok(integer_narrowing_result);
    lean_dec_ref(integer_narrowing_result);
    lean_io_mark_end_initialization();
    return ok;
}

uint32_t kswiftk_lean_parser_jvm_numeric_conversion(uint8_t source, uint8_t target) {
    return prepare_thread() ? kswiftk_lean_jvm_numeric_conversion(source, target) : UINT32_MAX;
}

uint8_t kswiftk_lean_parser_jvm_narrowing_opcode(uint8_t kind) {
    return prepare_thread() ? kswiftk_lean_jvm_narrowing_opcode(kind) : UINT8_MAX;
}

// Status: 0 = no value, 1 = value written, 2 = Lean thread unavailable.
uint8_t kswiftk_lean_parser_constant_integer(uint8_t width, uint8_t op, uint64_t lhs, uint64_t rhs,
                                             uint64_t *output) {
    if (!prepare_thread()) {
        return 2;
    }
    lean_object *result = kswiftk_lean_constant_integer_evaluate(width, op, lhs, rhs);
    if (lean_is_scalar(result)) {
        return 0;
    }
    *output = lean_unbox_uint64(lean_ctor_get(result, 0));
    lean_dec(result);
    return 1;
}

uint32_t kswiftk_lean_read_wasm_branch_label(size_t context, size_t index) {
    const int32_t *labels = (const int32_t *)context;
    return (uint32_t)labels[index];
}

int32_t kswiftk_lean_parser_wasm_branch_depth(const int32_t *labels, size_t count, uint32_t target,
                                             uint64_t *encoded_depth) {
    if (!prepare_thread() || encoded_depth == NULL) {
        return -1;
    }
    uint64_t result = kswiftk_lean_wasm_branch_depth((size_t)labels, count, target);
    if (result == 0) {
        return 0;
    }
    *encoded_depth = result;
    return 1;
}

uint32_t kswiftk_lean_parser_jvm_constant_pool_place(uint16_t occupied, uint16_t existing, uint8_t tag) {
    if (!prepare_thread()) {
        return UINT32_MAX;
    }
    return kswiftk_lean_jvm_constant_pool_place(occupied, existing, tag);
}

size_t kswiftk_lean_liveness_successor_count(size_t context, size_t instruction) {
    liveness_callbacks *callbacks = (liveness_callbacks *)context;
    if (instruction >= callbacks->instruction_count) return 0;
    return callbacks->successor_offsets[instruction + 1] - callbacks->successor_offsets[instruction];
}

size_t kswiftk_lean_liveness_successor_at(size_t context, size_t instruction, size_t ordinal) {
    liveness_callbacks *callbacks = (liveness_callbacks *)context;
    if (instruction >= callbacks->instruction_count ||
        ordinal >= kswiftk_lean_liveness_successor_count(context, instruction)) return callbacks->instruction_count;
    return callbacks->successor_values[callbacks->successor_offsets[instruction] + ordinal];
}

size_t kswiftk_lean_liveness_use_count(size_t context, size_t instruction) {
    liveness_callbacks *callbacks = (liveness_callbacks *)context;
    if (instruction >= callbacks->instruction_count) return 0;
    return callbacks->use_offsets[instruction + 1] - callbacks->use_offsets[instruction];
}

size_t kswiftk_lean_liveness_use_at(size_t context, size_t instruction, size_t ordinal) {
    liveness_callbacks *callbacks = (liveness_callbacks *)context;
    if (instruction >= callbacks->instruction_count ||
        ordinal >= kswiftk_lean_liveness_use_count(context, instruction)) return SIZE_MAX;
    return callbacks->use_values[callbacks->use_offsets[instruction] + ordinal];
}

size_t kswiftk_lean_liveness_def_count(size_t context, size_t instruction) {
    liveness_callbacks *callbacks = (liveness_callbacks *)context;
    if (instruction >= callbacks->instruction_count) return 0;
    return callbacks->def_offsets[instruction + 1] - callbacks->def_offsets[instruction];
}

size_t kswiftk_lean_liveness_def_at(size_t context, size_t instruction, size_t ordinal) {
    liveness_callbacks *callbacks = (liveness_callbacks *)context;
    if (instruction >= callbacks->instruction_count ||
        ordinal >= kswiftk_lean_liveness_def_count(context, instruction)) return SIZE_MAX;
    return callbacks->def_values[callbacks->def_offsets[instruction] + ordinal];
}

lean_object *kswiftk_lean_liveness_write_word(size_t context, size_t instruction, size_t word_index,
                                              uint64_t word, size_t is_out, lean_object *world) {
    (void)world;
    liveness_callbacks *callbacks = (liveness_callbacks *)context;
    if (instruction < callbacks->instruction_count && word_index < (callbacks->variable_count + 63) / 64) {
        uint64_t *output = is_out == 0 ? callbacks->live_in_words : callbacks->live_out_words;
        output[instruction * callbacks->word_count + word_index] = word;
    }
    return lean_io_result_mk_ok(lean_box(0));
}

static uint64_t unpack_liveness_result(lean_object *result) {
    uint64_t iterations = lean_io_result_is_ok(result)
        ? lean_unbox_uint64(lean_io_result_get_value(result))
        : UINT64_MAX;
    lean_dec_ref(result);
    return iterations == 0 ? UINT64_MAX : iterations;
}

uint64_t kswiftk_lean_coroutine_liveness(
    const size_t *successor_offsets, const size_t *successor_values,
    const size_t *use_offsets, const size_t *use_values,
    const size_t *def_offsets, const size_t *def_values,
    uint64_t *live_in_words, uint64_t *live_out_words,
    size_t instruction_count, size_t variable_count) {
    if (!prepare_thread()) return UINT64_MAX;
    liveness_callbacks callbacks = {
        .successor_offsets = successor_offsets,
        .successor_values = successor_values,
        .use_offsets = use_offsets,
        .use_values = use_values,
        .def_offsets = def_offsets,
        .def_values = def_values,
        .live_in_words = live_in_words,
        .live_out_words = live_out_words,
        .instruction_count = instruction_count,
        .variable_count = variable_count,
        .word_count = (variable_count + 63) / 64
    };
    return unpack_liveness_result(kswiftk_lean_coroutine_liveness_compute(
        (size_t)&callbacks, instruction_count, variable_count, lean_io_mk_world()));
}

uint64_t kswiftk_lean_parser_declaration_visibility(uint8_t modifiers) {
    if (!prepare_thread()) return UINT64_MAX;
    return kswiftk_lean_declaration_visibility(modifiers);
}

uint8_t kswiftk_lean_parser_accessor_visibility(uint8_t property, uint8_t getter, uint8_t setter) {
    if (!prepare_thread()) return UINT8_MAX;
    return kswiftk_lean_accessor_visibility(property, getter, setter);
}

uint64_t kswiftk_lean_parser_symbol_recognition(uint8_t first, uint8_t second,
                                               uint8_t third, uint8_t fourth,
                                               uint8_t fifth, uint8_t count) {
    if (!prepare_thread()) {
        return UINT64_MAX;
    }
    return kswiftk_lean_symbol_recognition_from_bytes(first, second, third, fourth, fifth, count);
}

uint8_t kswiftk_lean_identifier_byte_at(size_t source, size_t index) {
    return ((const uint8_t *)source)[index];
}

lean_object *kswiftk_lean_identifier_spelling(size_t source, size_t width) {
    return lean_mk_string_from_bytes((const char *)source, width);
}

uint64_t kswiftk_lean_parser_identifier_recognition(const uint8_t *source, size_t count) {
    if (source == NULL || count > (UINT64_MAX >> 8) || !prepare_thread()) {
        return 0;
    }
    return kswiftk_lean_identifier_recognition_from_bytes((size_t)source, count);
}

uint8_t kswiftk_lean_lexer_trivia_byte(size_t base, size_t count, size_t index) {
    return index < count ? ((const uint8_t *)base)[index] : 0;
}

uint64_t kswiftk_lean_parser_lexer_trivia(const uint8_t *bytes, size_t count, size_t start) {
    if (bytes == NULL || start >= count || count > (UINT64_MAX >> 3) || !prepare_thread()) {
        return UINT64_MAX;
    }
    return kswiftk_lean_lexer_trivia_scan((size_t)bytes, count, start);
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


typedef struct {
    const uint8_t *input;
    size_t input_count;
    uint64_t *output;
    size_t capacity;
    size_t written;
    int invalid;
} blocknorm_io;

uint8_t kswiftk_lean_blocknorm_read_kind(size_t context, uint64_t index) {
    blocknorm_io *io = (blocknorm_io *)context;
    if (index >= io->input_count) {
        io->invalid = 1;
        return 255;
    }
    return io->input[index];
}

lean_object *kswiftk_lean_blocknorm_write_entry(size_t context, uint64_t entry, lean_object *world) {
    (void)world;
    blocknorm_io *io = (blocknorm_io *)context;
    if (io->written < io->capacity) {
        io->output[io->written] = entry;
    }
    io->written += 1;
    return lean_io_result_mk_ok(lean_box(0));
}

uint64_t kswiftk_lean_parser_blocknorm(const uint8_t *kinds, size_t count,
                                       uint64_t *output, size_t capacity) {
    if (!prepare_thread()) {
        return UINT64_MAX;
    }
    blocknorm_io io = {.input = kinds, .input_count = count, .output = output,
                       .capacity = capacity, .written = 0, .invalid = 0};
    lean_object *result = kswiftk_lean_blocknorm_compute((size_t)&io, count, lean_io_mk_world());
    uint64_t encoded = unpack_scan_result(result);
    if (encoded == UINT64_MAX || io.invalid || io.written != encoded || encoded > capacity) {
        return UINT64_MAX;
    }
    return encoded;
}

typedef struct {
    const uint8_t *kinds;
    uint8_t *diagnostics;
    size_t count;
    size_t written;
} constructor_delegation_io;

uint8_t kswiftk_lean_constructor_delegation_read_kind(size_t context, uint64_t index) {
    const constructor_delegation_io *io = (const constructor_delegation_io *)context;
    return index < io->count ? io->kinds[index] : 0;
}

lean_object *kswiftk_lean_constructor_delegation_write_diagnostic(
    size_t context, uint8_t diagnostic, lean_object *world) {
    (void)world;
    constructor_delegation_io *io = (constructor_delegation_io *)context;
    if (io->written < io->count) {
        io->diagnostics[io->written] = diagnostic;
    }
    io->written += 1;
    return lean_io_result_mk_ok(lean_box(0));
}

int kswiftk_lean_parser_constructor_delegation(const uint8_t *kinds, size_t count,
                                               uint8_t has_primary_syntax, uint8_t has_superclass,
                                               uint8_t *diagnostics) {
    if (!prepare_thread() || (count != 0 && (!kinds || !diagnostics))) {
        return 0;
    }
    constructor_delegation_io io = {.kinds = kinds, .diagnostics = diagnostics, .count = count, .written = 0};
    uint64_t reported = unpack_scan_result(kswiftk_lean_constructor_delegation_compute(
        (size_t)&io, count, has_primary_syntax, has_superclass, lean_io_mk_world()));
    return reported != UINT64_MAX && reported == count && io.written == count;
}

uint64_t kswiftk_lean_stackmap_read_pc(size_t context, uint64_t index) {
    stackmap_frames_io *io = (stackmap_frames_io *)context;
    if (index >= io->input_count) {
        io->invalid = 1;
        return UINT64_MAX;
    }
    return io->input[index];
}

lean_object *kswiftk_lean_stackmap_write_frame(size_t context, uint64_t pc, uint64_t delta,
                                               lean_object *world) {
    (void)world;
    stackmap_frames_io *io = (stackmap_frames_io *)context;
    if (io->written < io->capacity) {
        io->output[io->written * 2] = pc;
        io->output[io->written * 2 + 1] = delta;
    }
    io->written += 1;
    return lean_io_result_mk_ok(lean_box(0));
}

size_t kswiftk_lean_parser_stackmap_frames(const uint64_t *pcs, size_t count,
                                           uint64_t *output, size_t capacity) {
    if (!prepare_thread()) {
        return 0;
    }
    stackmap_frames_io io = {.input = pcs, .output = output, .input_count = count, .capacity = capacity, .written = 0, .invalid = 0};
    lean_object *result = kswiftk_lean_stackmap_frames_compute((size_t)&io, count, lean_io_mk_world());
    uint64_t encoded = unpack_scan_result(result);
    if (encoded == UINT64_MAX || encoded != count || io.invalid || io.written != encoded || encoded > capacity) {
        return 0;
    }
    return (size_t)encoded;
}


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

uint64_t kswiftk_lean_parser_control_flow_blocks(const uint64_t *input, size_t input_count,
                                                 uint64_t *output, size_t capacity) {
    return run_word_plan(input, input_count, output, capacity, kswiftk_lean_control_flow_blocks_compute);
}

uint64_t kswiftk_lean_parser_coroutine_reachability(const uint64_t *input, size_t input_count,
                                                   uint64_t *output, size_t capacity) {
    return run_word_plan(input, input_count, output, capacity, kswiftk_lean_coroutine_reachability_compute);
}

uint64_t kswiftk_lean_parser_kir_read_plan(const uint64_t *input, size_t input_count,
                                          uint64_t *output, size_t capacity) {
    return run_word_plan(input, input_count, output, capacity, kswiftk_lean_kir_read_plan_compute);
}

uint64_t kswiftk_lean_parser_wasm_control_flow_intervals(const uint64_t *input, size_t input_count,
                                                       uint64_t *output, size_t capacity) {
    return run_word_plan(input, input_count, output, capacity, kswiftk_lean_wasm_control_flow_intervals_compute);
}

typedef struct {
    const uint64_t *input;
    size_t input_count;
    uint64_t *output;
    size_t capacity;
    size_t written;
    int invalid;
} gcroot_clearance_io;

uint64_t kswiftk_lean_gcroot_clearance_read_input(size_t context, uint64_t index) {
    gcroot_clearance_io *io = (gcroot_clearance_io *)context;
    if (index >= io->input_count) {
        io->invalid = 1;
        return UINT64_MAX;
    }
    return io->input[index];
}

lean_object *kswiftk_lean_gcroot_clearance_write_output(size_t context, uint64_t index, uint64_t value,
                                                        lean_object *world) {
    (void)world;
    gcroot_clearance_io *io = (gcroot_clearance_io *)context;
    if (index >= io->capacity) {
        io->invalid = 1;
    } else {
        io->output[index] = value;
    }
    io->written += 1;
    return lean_io_result_mk_ok(lean_box(0));
}

uint64_t kswiftk_lean_parser_gcroot_clearance(const uint64_t *input, size_t input_count,
                                              uint64_t *output, size_t capacity) {
    if (!prepare_thread()) {
        return UINT64_MAX;
    }
    gcroot_clearance_io io = {.input = input, .input_count = input_count, .output = output,
                              .capacity = capacity, .written = 0, .invalid = 0};
    lean_object *result = kswiftk_lean_gcroot_clearance_compute((size_t)&io, input_count, lean_io_mk_world());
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
} propaccessor_slots_io;

uint64_t kswiftk_lean_propaccessor_read_input(size_t context, uint64_t index) {
    propaccessor_slots_io *io = (propaccessor_slots_io *)context;
    if (index >= io->input_count) {
        io->invalid = 1;
        return UINT64_MAX;
    }
    return io->input[index];
}

lean_object *kswiftk_lean_propaccessor_write_output(size_t context, uint64_t index, uint64_t value,
                                                    lean_object *world) {
    (void)world;
    propaccessor_slots_io *io = (propaccessor_slots_io *)context;
    if (index >= io->capacity) {
        io->invalid = 1;
    } else {
        io->output[index] = value;
    }
    io->written += 1;
    return lean_io_result_mk_ok(lean_box(0));
}

uint64_t kswiftk_lean_parser_propaccessor_slots(const uint64_t *input, size_t input_count,
                                                uint64_t *output, size_t capacity) {
    if (!prepare_thread()) {
        return UINT64_MAX;
    }
    propaccessor_slots_io io = {.input = input, .input_count = input_count, .output = output,
                                .capacity = capacity, .written = 0, .invalid = 0};
    lean_object *result = kswiftk_lean_propaccessor_slots_compute((size_t)&io, input_count, lean_io_mk_world());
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

uint64_t kswiftk_lean_maven_version_read_word(size_t buffer, size_t index) {
    return ((const uint64_t *)buffer)[index];
}

uint64_t kswiftk_lean_parser_compare_maven_versions(
    const uint64_t *left, size_t left_size, const uint64_t *right, size_t right_size
) {
    if (!prepare_thread()) {
        return UINT64_MAX;
    }
    return unpack_scan_result(kswiftk_lean_maven_version_compute(
        (size_t)left, left_size, (size_t)right, right_size, lean_io_mk_world()));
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
    const uint64_t *input;
    size_t input_count;
    uint64_t *output;
    size_t capacity;
    size_t written;
    int invalid;
} gcframe_exit_io;

uint64_t kswiftk_lean_gcframe_exit_read_input(size_t context, uint64_t index) {
    gcframe_exit_io *io = (gcframe_exit_io *)context;
    if (index >= io->input_count) {
        io->invalid = 1;
        return UINT64_MAX;
    }
    return io->input[index];
}

lean_object *kswiftk_lean_gcframe_exit_write_output(size_t context, uint64_t index, uint64_t value,
                                                    lean_object *world) {
    (void)world;
    gcframe_exit_io *io = (gcframe_exit_io *)context;
    if (index >= io->capacity) {
        io->invalid = 1;
    } else {
        io->output[index] = value;
    }
    io->written += 1;
    return lean_io_result_mk_ok(lean_box(0));
}

uint64_t kswiftk_lean_parser_gcframe_exit(const uint64_t *input, size_t input_count,
                                          uint64_t *output, size_t capacity) {
    if (!prepare_thread()) {
        return UINT64_MAX;
    }
    gcframe_exit_io io = {.input = input, .input_count = input_count, .output = output,
                          .capacity = capacity, .written = 0, .invalid = 0};
    lean_object *result = kswiftk_lean_gcframe_exit_compute((size_t)&io, input_count, lean_io_mk_world());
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
} adapted_reference_routing_io;

uint64_t kswiftk_lean_adapted_reference_routing_read_input(size_t context, uint64_t index) {
    adapted_reference_routing_io *io = (adapted_reference_routing_io *)context;
    if (index >= io->input_count) {
        io->invalid = 1;
        return 0;
    }
    return io->input[index];
}

lean_object *kswiftk_lean_adapted_reference_routing_write_output(size_t context, uint64_t index,
                                                                 uint64_t value, lean_object *world) {
    (void)world;
    adapted_reference_routing_io *io = (adapted_reference_routing_io *)context;
    if (index >= io->capacity) {
        io->invalid = 1;
        return lean_io_result_mk_ok(lean_box(0));
    }
    io->output[index] = value;
    io->written += 1;
    return lean_io_result_mk_ok(lean_box(0));
}

uint64_t kswiftk_lean_parser_adapted_reference_routing(const uint64_t *input, size_t input_count,
                                                       uint64_t *output, size_t capacity) {
    if (!prepare_thread()) {
        return UINT64_MAX;
    }
    adapted_reference_routing_io io = {.input = input, .input_count = input_count, .output = output,
                                       .capacity = capacity, .written = 0, .invalid = 0};
    lean_object *result = kswiftk_lean_adapted_reference_routing_compute((size_t)&io, input_count, lean_io_mk_world());
    uint64_t encoded = unpack_scan_result(result);
    if (encoded == UINT64_MAX || io.invalid || io.written != encoded || encoded > capacity) {
        return UINT64_MAX;
    }
    return encoded;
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
} suspend_argument_reshape_io;

uint64_t kswiftk_lean_suspend_argument_reshape_read_input(size_t context, uint64_t index) {
    suspend_argument_reshape_io *io = (suspend_argument_reshape_io *)context;
    if (index >= io->input_count) {
        io->invalid = 1;
        return 0;
    }
    return io->input[index];
}

lean_object *kswiftk_lean_suspend_argument_reshape_write_output(size_t context, uint64_t index,
                                                                uint64_t value, lean_object *world) {
    (void)world;
    suspend_argument_reshape_io *io = (suspend_argument_reshape_io *)context;
    if (index >= io->capacity) {
        io->invalid = 1;
        return lean_io_result_mk_ok(lean_box(0));
    }
    io->output[index] = value;
    io->written += 1;
    return lean_io_result_mk_ok(lean_box(0));
}

uint64_t kswiftk_lean_parser_suspend_argument_reshape(const uint64_t *input, size_t input_count,
                                                      uint64_t *output, size_t capacity) {
    if (!prepare_thread()) {
        return UINT64_MAX;
    }
    suspend_argument_reshape_io io = {.input = input, .input_count = input_count, .output = output,
                                      .capacity = capacity, .written = 0, .invalid = 0};
    lean_object *result = kswiftk_lean_suspend_argument_reshape_compute((size_t)&io, input_count, lean_io_mk_world());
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
} verification_type_tag_io;

uint64_t kswiftk_lean_verification_type_tag_read_input(size_t context, uint64_t index) {
    verification_type_tag_io *io = (verification_type_tag_io *)context;
    if (index >= io->input_count) {
        io->invalid = 1;
        return 0;
    }
    return io->input[index];
}

lean_object *kswiftk_lean_verification_type_tag_write_output(size_t context, uint64_t index,
                                                             uint64_t value, lean_object *world) {
    (void)world;
    verification_type_tag_io *io = (verification_type_tag_io *)context;
    if (index >= io->capacity) {
        io->invalid = 1;
        return lean_io_result_mk_ok(lean_box(0));
    }
    io->output[index] = value;
    io->written += 1;
    return lean_io_result_mk_ok(lean_box(0));
}

uint64_t kswiftk_lean_parser_verification_type_tag(const uint64_t *input, size_t input_count,
                                                   uint64_t *output, size_t capacity) {
    if (!prepare_thread()) {
        return UINT64_MAX;
    }
    verification_type_tag_io io = {.input = input, .input_count = input_count, .output = output,
                                   .capacity = capacity, .written = 0, .invalid = 0};
    lean_object *result = kswiftk_lean_verification_type_tag_compute((size_t)&io, input_count, lean_io_mk_world());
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
} value_class_carrier_io;

uint64_t kswiftk_lean_value_class_carrier_read_input(size_t context, uint64_t index) {
    value_class_carrier_io *io = (value_class_carrier_io *)context;
    if (index >= io->input_count) {
        io->invalid = 1;
        return 0;
    }
    return io->input[index];
}

lean_object *kswiftk_lean_value_class_carrier_write_output(size_t context, uint64_t index,
                                                           uint64_t value, lean_object *world) {
    (void)world;
    value_class_carrier_io *io = (value_class_carrier_io *)context;
    if (index >= io->capacity) {
        io->invalid = 1;
        return lean_io_result_mk_ok(lean_box(0));
    }
    io->output[index] = value;
    io->written += 1;
    return lean_io_result_mk_ok(lean_box(0));
}

uint64_t kswiftk_lean_parser_value_class_carrier(const uint64_t *input, size_t input_count,
                                                 uint64_t *output, size_t capacity) {
    if (!prepare_thread()) {
        return UINT64_MAX;
    }
    value_class_carrier_io io = {.input = input, .input_count = input_count, .output = output,
                                 .capacity = capacity, .written = 0, .invalid = 0};
    lean_object *result = kswiftk_lean_value_class_carrier_compute((size_t)&io, input_count, lean_io_mk_world());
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

typedef struct {
    const uint64_t *input;
    size_t input_count;
    uint64_t *output;
    size_t capacity;
    size_t written;
    int invalid;
} default_mask_layout_io;

uint64_t kswiftk_lean_default_mask_layout_read_input(size_t context, uint64_t index) {
    default_mask_layout_io *io = (default_mask_layout_io *)context;
    if (index >= io->input_count) {
        io->invalid = 1;
        return 0;
    }
    return io->input[index];
}

lean_object *kswiftk_lean_default_mask_layout_write_output(size_t context, uint64_t index,
                                                           uint64_t value, lean_object *world) {
    (void)world;
    default_mask_layout_io *io = (default_mask_layout_io *)context;
    if (index >= io->capacity) {
        io->invalid = 1;
        return lean_io_result_mk_ok(lean_box(0));
    }
    io->output[index] = value;
    io->written += 1;
    return lean_io_result_mk_ok(lean_box(0));
}

uint64_t kswiftk_lean_parser_default_mask_layout(const uint64_t *input, size_t input_count,
                                                 uint64_t *output, size_t capacity) {
    if (!prepare_thread()) {
        return UINT64_MAX;
    }
    default_mask_layout_io io = {.input = input, .input_count = input_count, .output = output,
                                 .capacity = capacity, .written = 0, .invalid = 0};
    lean_object *result = kswiftk_lean_default_mask_layout_compute((size_t)&io, input_count, lean_io_mk_world());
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
} compose_mask_plan_io;

uint64_t kswiftk_lean_compose_mask_plan_read_input(size_t context, uint64_t index) {
    compose_mask_plan_io *io = (compose_mask_plan_io *)context;
    if (index >= io->input_count) {
        io->invalid = 1;
        return 0;
    }
    return io->input[index];
}

lean_object *kswiftk_lean_compose_mask_plan_write_output(size_t context, uint64_t index,
                                                         uint64_t value, lean_object *world) {
    (void)world;
    compose_mask_plan_io *io = (compose_mask_plan_io *)context;
    if (index >= io->capacity) {
        io->invalid = 1;
        return lean_io_result_mk_ok(lean_box(0));
    }
    io->output[index] = value;
    io->written += 1;
    return lean_io_result_mk_ok(lean_box(0));
}

uint64_t kswiftk_lean_parser_compose_mask_plan(const uint64_t *input, size_t input_count,
                                               uint64_t *output, size_t capacity) {
    if (!prepare_thread()) {
        return UINT64_MAX;
    }
    compose_mask_plan_io io = {.input = input, .input_count = input_count, .output = output,
                               .capacity = capacity, .written = 0, .invalid = 0};
    lean_object *result = kswiftk_lean_compose_mask_plan_compute((size_t)&io, input_count, lean_io_mk_world());
    uint64_t encoded = unpack_scan_result(result);
    if (encoded == UINT64_MAX || io.invalid || io.written != encoded || encoded > capacity) {
        return UINT64_MAX;
    }
    return encoded;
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

size_t *kswiftk_lean_source_line_starts(const uint8_t *bytes, size_t count, size_t *line_count) {
    if (!prepare_thread()) return NULL;
    lean_object *input = lean_alloc_sarray(1, count, count);
    if (count != 0) memcpy(lean_sarray_cptr(input), bytes, count);
    lean_object *starts = kswiftk_lean_source_compute_line_starts(input);

    size_t size = lean_array_size(starts);
    size_t *output = calloc(size, sizeof(size_t));
    if (output != NULL) {
        for (size_t i = 0; i < size; ++i) {
            output[i] = lean_usize_of_nat(lean_array_get_core(starts, i));
        }
        *line_count = size;
    }
    lean_dec(starts);
    return output;
}

typedef struct {
    const size_t *starts;
    size_t count;
} source_line_index;

size_t kswiftk_lean_source_read_line_start(size_t context, size_t index) {
    const source_line_index *input = (const source_line_index *)context;
    return index < input->count ? input->starts[index] : 0;
}

int32_t kswiftk_lean_source_window(const size_t *starts, size_t count, size_t file_size,
                                  intptr_t coordinate, intptr_t character, uint8_t by_line,
                                  size_t *line, size_t *start, size_t *stop) {
    if (!prepare_thread()) return 0;
    source_line_index index = {.starts = starts, .count = count};
    lean_object *position = lean_int64_to_int(coordinate);
    lean_object *window = kswiftk_lean_source_compute_window((size_t)&index, count, file_size, position,
                                                            lean_int64_to_int(character), by_line);
    *line = lean_usize_of_nat(lean_ctor_get(window, 0));
    *start = lean_usize_of_nat(lean_ctor_get(window, 1));
    *stop = lean_usize_of_nat(lean_ctor_get(window, 2));
    lean_dec_ref(window);
    return 1;
}

size_t kswiftk_lean_source_column(const uint8_t *bytes, size_t count, intptr_t character, uint8_t to_utf8) {
    if (!prepare_thread()) return SIZE_MAX;
    const char *utf8 = count == 0 ? "" : (const char *)bytes;
    lean_object *text = lean_mk_string_from_bytes_unchecked(utf8, count);
    lean_object *column = lean_int64_to_int(character);
    lean_object *result = kswiftk_lean_source_compute_column(text, column, to_utf8);
    return lean_usize_of_nat_mk(result);
}
