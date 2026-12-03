#include "../BridgeSupport.h"

extern uint64_t kswiftk_lean_jvm_branch_patch_compute(uint64_t code_size, uint64_t opcode_pc,
                                                     uint64_t target_pc, uint8_t wide);

uint64_t kswiftk_lean_parser_jvm_branch_patch(uint64_t code_size, uint64_t opcode_pc,
                                            uint64_t target_pc, uint8_t wide) {
    if (!kswiftk_lean_bridge_prepare_thread()) {
        return UINT64_MAX;
    }
    return kswiftk_lean_jvm_branch_patch_compute(code_size, opcode_pc, target_pc, wide);
}

