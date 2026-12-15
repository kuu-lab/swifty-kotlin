import ParserProofs.AnnotationFactoryStages

namespace ParserProofs.Runtime.AnnotationFactoryStages

open ParserProofs.AnnotationFactoryStages

structure ScanInput where
  names : ByteArray
  argumentCount : UInt64
  phase : UInt8
  factoryAlreadyExists : UInt8
  annotationClassExists : UInt8
  constructionTokensExist : UInt8
  availableConstructorExists : UInt8
  typeCheckSucceeded : UInt8
  runtimeRetention : UInt8

structure ScanResult where
  words : Array UInt64

private def bool (value : UInt8) : Bool := value == 1

private def decodePhase : UInt8 → Option Phase
  | 0 => some .record
  | 1 => some .typeCheck
  | 2 => some .runtimeFactory
  | _ => none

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

private def encodeDecision : Decision → UInt64
  | .skip => 0
  | .metadata => 1
  | .dedicatedJSValidation => 2
  | .resolveConstruction => 3
  | .continueTypeChecking => 4
  | .createRuntimeFactory => 5

-- @describe word
def run (input : ScanInput) : ScanResult :=
  let decision := match decodeNames input.names.toList, decodePhase input.phase with
    | some (recordFQName, resolvedFQName, useSiteTarget), some phase => decide {
        phase := phase
        recordFQName := recordFQName
        resolvedFQName := resolvedFQName
        argumentCount := input.argumentCount.toNat
        useSiteTarget := useSiteTarget
        factoryAlreadyExists := bool input.factoryAlreadyExists
        annotationClassExists := bool input.annotationClassExists
        constructionTokensExist := bool input.constructionTokensExist
        availableConstructorExists := bool input.availableConstructorExists
        typeCheckSucceeded := bool input.typeCheckSucceeded
        runtimeRetention := bool input.runtimeRetention
      }
    | _, _ => .skip
  ⟨#[encodeDecision decision]⟩

end ParserProofs.Runtime.AnnotationFactoryStages
