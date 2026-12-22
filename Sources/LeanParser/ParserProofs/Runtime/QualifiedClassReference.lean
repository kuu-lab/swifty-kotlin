import ParserProofs.QualifiedTypePathPlanning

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

-- @describe word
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
