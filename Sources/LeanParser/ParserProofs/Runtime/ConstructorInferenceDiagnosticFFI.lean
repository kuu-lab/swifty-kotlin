import ParserProofs.ConstructorInferenceDiagnostic

set_option warningAsError true

namespace ParserProofs.Runtime.ConstructorInferenceDiagnosticFFI

open ParserProofs.ConstructorInferenceDiagnostic

@[extern "kswiftk_lean_constructor_inference_read"]
opaque read (context index : USize) (readEvidence : UInt8) : UInt8

@[export kswiftk_lean_constructor_inference_first_diagnostic]
def firstDiagnosticFrom (context count : USize) : UInt64 :=
  let facts := fun index =>
    let bits := read context (USize.ofNat index) 0
    ⟨bits &&& 1 != 0, bits &&& 2 != 0, bits &&& 4 != 0, bits &&& 8 != 0⟩
  let evidence := fun index =>
    let bits := read context (USize.ofNat index) 1
    ⟨bits &&& 1 != 0, bits &&& 2 != 0, bits &&& 4 != 0⟩
  match firstDiagnostic facts evidence 0 count.toNat with
  | none => 0
  | some index => UInt64.ofNat (index + 1)

end ParserProofs.Runtime.ConstructorInferenceDiagnosticFFI
