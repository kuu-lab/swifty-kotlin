import ParserProofs.Runtime.PlatformInteropRuntime

namespace ParserProofs.Tests.CollectionFallbackElementWire

open ParserProofs.Runtime.CollectionFallbackElementFFI

private def missing : UInt64 := 0xffffffffffffffff

#guard (run ⟨#[42, missing]⟩).count == 0
#guard (run ⟨#[42, missing, 1, 2]⟩).count == 0
#guard (run ⟨#[42, missing, 0]⟩).first == 42
#guard (run ⟨#[42, 5, 0]⟩).first == 5
#guard (run ⟨#[42, missing, 1, 2, 1, 2, 5, 9, missing]⟩).count == 2
#guard (run ⟨#[42, missing, 1, 2, 1, 2, 5, 9, missing]⟩).second == 9

end ParserProofs.Tests.CollectionFallbackElementWire
