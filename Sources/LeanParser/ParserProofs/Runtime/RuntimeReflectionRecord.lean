import ParserProofs.RuntimeReflectionRecord

namespace ParserProofs.Runtime.RuntimeReflectionRecord

open ParserProofs.RuntimeReflectionRecord

structure ScanInput where
  kindCount : UInt64

structure ScanResult where
  words : Array UInt64

private def encodeInputs : RecordInputs → UInt64
  | .none => 0
  | .nominal => 1
  | .function => 2
  | .constructor => 3

private def encodeLookup : SignatureLookup → UInt64
  | .materialize => 0
  | .knownOnly => 1

private def encodeProjection (projection : CallableProjection) : UInt64 :=
  let source : UInt64 := match projection.aritySource with
    | .zero => 0
    | .signature => 1
    | .index => 2
  source ||| (if projection.isSuspend then 4 else 0) ||| (if projection.isInline then 8 else 0)

-- @describe word
def run (input : ScanInput) : ScanResult :=
  let kinds := (Array.range input.kindCount.toNat).map (fun kind => encodeInputs (recordInputs kind))
  let lookups := #[encodeLookup (signatureLookup false), encodeLookup (signatureLookup true)]
  let projections := (Array.range 32).map fun row =>
    encodeProjection (projectCallable
      (row.testBit 0) (row.testBit 1) (row.testBit 2) (row.testBit 3) (row.testBit 4))
  ⟨kinds ++ lookups ++ projections⟩

end ParserProofs.Runtime.RuntimeReflectionRecord
