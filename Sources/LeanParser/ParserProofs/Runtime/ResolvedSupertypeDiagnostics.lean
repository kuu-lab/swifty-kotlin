import ParserProofs.ResolvedSupertypeDiagnostics

namespace ParserProofs.Runtime.ResolvedSupertypeDiagnostics

structure ScanInput where
  bytes : ByteArray
  declarationKind : UInt64
  candidateCount : UInt64

structure ScanResult where
  valid : Bool
  diagnosticCount : UInt64
  words : Array UInt64

-- @describe word
def run (input : ScanInput) : ScanResult :=
  let bytes := input.bytes.toList
  let declaration := input.declarationKind.toNat
  let count := input.candidateCount.toNat
  let valid := ParserProofs.ResolvedSupertypeDiagnostics.wellFormed bytes declaration count
  let plan := if valid then ParserProofs.ResolvedSupertypeDiagnostics.chooseLoop bytes declaration count 0 [] else []
  ⟨valid, UInt64.ofNat (plan.length / 4), plan.map UInt64.ofNat |>.toArray⟩

end ParserProofs.Runtime.ResolvedSupertypeDiagnostics
