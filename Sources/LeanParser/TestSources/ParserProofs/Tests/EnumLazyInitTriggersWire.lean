import ParserProofs.Runtime.EnumRuntime

namespace ParserProofs.Tests.EnumLazyInitTriggersWire

open ParserProofs.Runtime.EnumLazyInitTriggers

private def noSymbol : UInt64 := 18446744073709551615

-- The companion wins over the block; a later explicit companion call
-- initializes its enum unless the current function is that initializer.
#guard (run ⟨#[4, 0, 7, 0, 5, 6, 8, 9, 1, 4, noSymbol, noSymbol]⟩).words == #[7, 5, 7, 6]
#guard (run ⟨#[4, 0, 7, 0, noSymbol, noSymbol, 8]⟩).words == #[7, 8]
#guard (run ⟨#[4, 2, 7, 0, 5, 6, 8]⟩).words.isEmpty

-- Empty result can be valid. Invalid lengths and opcodes are not.
#guard (run ⟨#[4, 0]⟩).valid
#guard !(run ⟨#[4, 0, 7]⟩).valid
#guard !(run ⟨#[4, 0, 7, 2, 5, 6, 8]⟩).valid

end ParserProofs.Tests.EnumLazyInitTriggersWire
