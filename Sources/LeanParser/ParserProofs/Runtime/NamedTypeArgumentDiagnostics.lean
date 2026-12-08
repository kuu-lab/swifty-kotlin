import ParserProofs.NamedTypeArgumentDiagnostics

namespace ParserProofs.Runtime.NamedTypeArgumentDiagnostics

open ParserProofs.NamedTypeArgumentDiagnostics

structure ScanInput where
  segments : Array UInt64

structure ScanResult where
  decisions : Array UInt64

def decodeSegments : List UInt64 → List Segment
  | actual :: enclosing :: expected :: tail =>
    ⟨actual.toNat, enclosing == 1, if expected == 0 then none else some (expected.toNat - 1)⟩ ::
      decodeSegments tail
  | _ => []

def encodeDecision : Decision → UInt64
  | .keep => 0
  | .rejectQualifier => 1
  | .arityExceeded => 2

-- @describe word
def run (input : ScanInput) : ScanResult :=
  ⟨((plan (decodeSegments input.segments.toList)).map encodeDecision).toArray⟩

end ParserProofs.Runtime.NamedTypeArgumentDiagnostics
