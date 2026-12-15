import ParserProofs.Runtime.JVMBootstrapMethods

namespace ParserProofs.Runtime.JVMBootstrapMethods

#guard run ⟨#[], 0⟩ == ⟨.encoded, #[0, 0]⟩
#guard run ⟨#[0x1234, 0, 0xffff, 2, 0xabcd, 1], 2⟩ ==
  ⟨.encoded, #[0, 2, 18, 52, 0, 0, 255, 255, 0, 2, 171, 205, 0, 1]⟩
#guard run ⟨#[], 65536⟩ == ⟨.tooManyMethods, #[]⟩
#guard run ⟨#[1, 0, 2, 65536], 2⟩ == ⟨.tooManyArguments, #[]⟩
#guard run ⟨#[1, 1], 1⟩ == ⟨.malformed, #[]⟩
#guard run ⟨#[1, 0, 5], 1⟩ == ⟨.malformed, #[]⟩
#guard run ⟨#[65536, 0], 1⟩ == ⟨.malformed, #[]⟩
#guard run ⟨#[1, 1, 65536], 1⟩ == ⟨.malformed, #[]⟩

end ParserProofs.Runtime.JVMBootstrapMethods
