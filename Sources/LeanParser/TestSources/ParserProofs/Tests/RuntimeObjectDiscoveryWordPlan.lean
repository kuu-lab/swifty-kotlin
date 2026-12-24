import ParserProofs.Runtime.StdlibRuntimeSupportRuntime

set_option warningAsError true

namespace ParserProofs.Tests.RuntimeObjectDiscoveryWordPlan

open ParserProofs.Runtime.RuntimeObjectDiscoveryFFI

private def path (value : String) : Array UInt64 :=
  #[value.utf8ByteSize.toUInt64] ++ value.toUTF8.data.map (fun byte => UInt64.ofNat byte.toNat)

#guard (run ⟨#[0, 0]⟩).valid && (run ⟨#[0, 0]⟩).paths == #[0]
#guard (run ⟨#[1, 1] ++ path "fixture.o" ++ #[1] ++ path "fixture-abi.o" ++ #[0, 0, 0, 0]⟩).paths ==
  #[2] ++ path "fixture.o" ++ path "fixture-abi.o"
#guard (run ⟨#[0, 1, 1] ++ path "Runtime.o" ++ path "fixture-whole.o" ++ #[0, 0, 0]⟩).paths ==
  #[1] ++ path "fixture-whole.o"
#guard (run ⟨#[1, 1, 1, 255, 0, 0, 0, 0, 0]⟩).paths == #[1, 1, 255]
#guard !(run ⟨#[0]⟩).valid
#guard !(run ⟨#[0, 2]⟩).valid
#guard !(run ⟨#[0, 0, 0]⟩).valid
#guard !(run ⟨#[1, 1, 1, 256, 0, 0, 0, 0, 0]⟩).valid

end ParserProofs.Tests.RuntimeObjectDiscoveryWordPlan
