import SemaProofs.QualifiedClassifierPlans

set_option warningAsError true

section

/- Original module: NestedClassifierCompanionInvoke. -/

namespace ParserProofs.Runtime.NestedClassifierCompanionInvoke

open ParserProofs.NestedClassifierCompanionInvoke

structure ScanInput where
  words : Array UInt64

structure ScanResult where
  words : Array UInt64

-- @describe word ParserProofs.Runtime.NestedClassifierCompanionInvoke.run
def run (input : ScanInput) : ScanResult :=
  ⟨planWords input.words⟩

end ParserProofs.Runtime.NestedClassifierCompanionInvoke

end

section

/- Original module: QualifiedClassReference. -/

namespace ParserProofs.Runtime.QualifiedClassReference

open ParserProofs.QualifiedClassReference

structure ScanInput where
  bytes : ByteArray
  lookup : UInt64
  shadowed : UInt64

structure ScanResult where
  words : Array UInt64

private def decodeLookup : UInt64 → Option Lookup
  | 0 => some .scope
  | 1 => some .packagePath
  | 2 => some .classifierPath
  | _ => none

private def decodeCandidate : UInt8 → Option Candidate
  | 0 => some .ignored
  | 1 => some .package
  | 2 => some .classifier
  | 3 => some .value
  | 4 => some .blocker
  | _ => none

-- @describe word ParserProofs.Runtime.QualifiedClassReference.run
def run (input : ScanInput) : ScanResult :=
  match decodeLookup input.lookup, input.bytes.toList.mapM decodeCandidate with
  | some lookup, some candidates =>
    match decide lookup candidates (input.shadowed != 0) with
    | .lookupPackagePath => ⟨#[0, 0]⟩
    | .appendPackage => ⟨#[1, 0]⟩
    | .bindClassifier index => ⟨#[2, UInt64.ofNat index]⟩
    | .useValue => ⟨#[3, 0]⟩
    | .reject => ⟨#[4, 0]⟩
  | _, _ => ⟨#[]⟩

end ParserProofs.Runtime.QualifiedClassReference

end

section

/- Original module: TypeQualifierCallPath. -/

namespace ParserProofs.Runtime.TypeQualifierCallPath

open ParserProofs.TypeQualifierCallPath

structure PathInput where
  steps : Array UInt64

structure PathResult where
  accepted : Bool
  isQualified : Bool
  segmentStarts : Array UInt64

private def decodeStep (word : UInt64) : Option Step :=
  let hasTypeArguments := word &&& 4 != 0
  let hasValueArguments := word &&& 8 != 0
  let marked := word &&& 16 != 0
  match word &&& 3 with
  | 0 => some .name
  | 1 => some (.member hasTypeArguments hasValueArguments marked)
  | 2 => some (.call hasTypeArguments hasValueArguments marked)
  | _ => none

-- @describe word ParserProofs.Runtime.TypeQualifierCallPath.run
def run (input : PathInput) : PathResult :=
  match input.steps.toList.mapM decodeStep >>= plan with
  | none => ⟨false, false, #[]⟩
  | some result => ⟨true, result.isQualified, result.segmentStarts.map Nat.toUInt64⟩

end ParserProofs.Runtime.TypeQualifierCallPath

end
