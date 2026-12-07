#include "../BridgeSupport.h"

typedef uint64_t (*read_instruction_word_fn)(const void *, size_t, uint8_t);

typedef struct {
    const void *instructions;
    read_instruction_word_fn read_word;
} list_view_continuation_context;

extern size_t kswiftk_lean_list_view_check_continuation_compute(size_t, size_t, uint32_t);

uint64_t kswiftk_lean_list_view_instruction_word(size_t context, size_t index, uint8_t field) {
    const list_view_continuation_context *scan = (const list_view_continuation_context *)context;
    return scan->read_word(scan->instructions, index, field);
}

size_t kswiftk_lean_parser_list_view_check_continuation(
    const void *instructions, read_instruction_word_fn read_word, size_t count, uint32_t thrown
) {
    if (!kswiftk_lean_bridge_prepare_thread()) {
        return SIZE_MAX;
    }
    list_view_continuation_context context = {instructions, read_word};
    return kswiftk_lean_list_view_check_continuation_compute((size_t)&context, count, thrown);
}
