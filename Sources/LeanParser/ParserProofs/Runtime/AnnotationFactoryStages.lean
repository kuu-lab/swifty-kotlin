import ParserProofs.AnnotationApplicationAndPolicy

namespace ParserProofs.Runtime.AnnotationFactoryStages

open ParserProofs.AnnotationFactoryStages

structure ScanInput where
  names : ByteArray
  argumentCount : UInt64
  phase : Phase
  factoryAlreadyExists : Bool
  annotationClassExists : Bool
  constructionTokensExist : Bool
  availableConstructorExists : Bool
  typeCheckSucceeded : Bool
  runtimeRetention : Bool

structure ScanResult where
  decision : Decision

private def takeDelimited : List UInt8 → List UInt8 × List UInt8 × Bool
  | [] => ([], [], false)
  | 0 :: rest => ([], rest, true)
  | byte :: rest =>
    let (field, tail, found) := takeDelimited rest
    (byte :: field, tail, found)

private def decodeNames (bytes : List UInt8) : Option (List UInt8 × List UInt8 × List UInt8) :=
  let (recordFQName, afterRecord, recordSeparatorFound) := takeDelimited bytes
  let (resolvedFQName, afterResolved, resolvedSeparatorFound) := takeDelimited afterRecord
  let (useSiteTarget, trailing, _) := takeDelimited afterResolved
  if recordSeparatorFound && resolvedSeparatorFound && trailing.isEmpty then
    some (recordFQName, resolvedFQName, useSiteTarget)
  else none

-- @describe word
def run (input : ScanInput) : ScanResult :=
  let decision := match decodeNames input.names.toList with
    | some (recordFQName, resolvedFQName, useSiteTarget) => decide {
        phase := input.phase
        recordFQName := recordFQName
        resolvedFQName := resolvedFQName
        argumentCount := input.argumentCount.toNat
        useSiteTarget := useSiteTarget
        factoryAlreadyExists := input.factoryAlreadyExists
        annotationClassExists := input.annotationClassExists
        constructionTokensExist := input.constructionTokensExist
        availableConstructorExists := input.availableConstructorExists
        typeCheckSucceeded := input.typeCheckSucceeded
        runtimeRetention := input.runtimeRetention
      }
    | none => .skip
  ⟨decision⟩

end ParserProofs.Runtime.AnnotationFactoryStages
