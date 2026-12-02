#include "../BridgeSupport.h"

typedef uint32_t (*classify_template_scalar_fn)(const uint8_t *, size_t);

extern size_t kswiftk_lean_template_identifier_scan(size_t context, size_t count);
extern size_t kswiftk_lean_template_identifier_scalar_width(uint32_t scalar, uint8_t is_start);

typedef struct {
    const uint8_t *bytes;
    size_t count;
    classify_template_scalar_fn classify;
} template_identifier_input;

uint32_t kswiftk_lean_template_scalar_at(size_t context, size_t index) {
    const template_identifier_input *input = (const template_identifier_input *)context;
    if (index >= input->count) return 0;
    uint8_t byte = input->bytes[index];
    if (byte < 0x80) return byte;
    return input->classify(input->bytes + index, input->count - index);
}

size_t kswiftk_lean_parser_template_identifier(const uint8_t *bytes, size_t count,
                                               uint8_t mode, classify_template_scalar_fn classify) {
    if (count == 0) return 0;
    if (!kswiftk_lean_bridge_prepare_thread()) return SIZE_MAX;
    template_identifier_input input = { .bytes = bytes, .count = count, .classify = classify };
    if (mode == 0) return kswiftk_lean_template_identifier_scan((size_t)&input, count);
    return kswiftk_lean_template_identifier_scalar_width(
        kswiftk_lean_template_scalar_at((size_t)&input, 0), mode == 1);
}
