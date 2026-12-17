import ParserProofs.Runtime.JVMInnerClasses

namespace ParserProofs.Runtime.JVMInnerClasses

#guard run ⟨#[2, 2, 1, 1, 4, 2, 2, 2, 7, 1, 3, 0], 1, 1, 1, 0, 2⟩ ==
  ⟨.selected, #[3, 4, 7]⟩
#guard run ⟨#[1, 1, 0, 2], 0, 0, 1, 0, 2⟩ == ⟨.needsRows, #[2]⟩
#guard run ⟨#[1, 1, 0, 2], 0, 0, 1, 0, 1⟩ == ⟨.selected, #[]⟩
#guard run ⟨#[1, 1, 0, 2, 2, 0], 0, 0, 1, 2, 1⟩ == ⟨.selected, #[0]⟩
#guard run ⟨#[1, 2, 0], 0, 1, 2, 0, 1⟩ == ⟨.selected, #[]⟩
#guard run ⟨#[1, 1, 0], 0, 0, 1, 0, 1⟩ == ⟨.malformed, #[]⟩
#guard run ⟨#[1, 0, 1, 0], 0, 0, 1, 0, 1⟩ == ⟨.malformed, #[]⟩

end ParserProofs.Runtime.JVMInnerClasses
