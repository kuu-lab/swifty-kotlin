import ParserProofs.AnnotationApplicationAndPolicy

set_option warningAsError true

section

/- Original module: AnnotationApplicationRuntime. -/

section

/- Original module: AnnotationDuplicateToRepeatability. -/

-- Each source is wrapped in `section` so a top-level `open` stays inside that source.

section
open ParserProofs.AnnotationRepeatability

namespace ParserProofs.Runtime.AnnotationDuplicateUses

structure ScanInput where
  words : Array UInt64

structure ScanResult where
  duplicates : Array UInt64

/- Input words alternate between the resolved symbol ID and the normalized
   use-site ID. The output has one Boolean word for each input pair. -/
-- @describe word ParserProofs.Runtime.AnnotationDuplicateUses.run
def run (input : ScanInput) : ScanResult :=
  let uses := (Array.range (input.words.size / 2)).map fun index =>
    (input.words.getD (2 * index) 0, input.words.getD (2 * index + 1) 0)
  ⟨(duplicateMask uses).map fun duplicate => if duplicate then 1 else 0⟩

end ParserProofs.Runtime.AnnotationDuplicateUses
end

section
open ParserProofs.AnnotationRepeatability

namespace ParserProofs.Runtime.AnnotationRepeatability

structure Input where
  hasRepeatable : Bool
  hasJvmRepeatable : Bool

structure Result where
  reject : Bool

-- @describe scalar ParserProofs.Runtime.AnnotationRepeatability.run
def run (input : Input) : Result :=
  ⟨rejectDuplicate input.hasRepeatable input.hasJvmRepeatable⟩

end ParserProofs.Runtime.AnnotationRepeatability
end

end

section

/- Original module: AnnotationFactoryStages. -/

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

-- @describe word ParserProofs.Runtime.AnnotationFactoryStages.run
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

end

section

/- Original module: AnnotationOptInDiagnosticMarkers. -/

/-
Array-backed input for the generated annotation opt-in diagnostic binding.
-/

namespace ParserProofs.Runtime.AnnotationOptInDiagnosticMarkers

structure ScanInput where
  markerKeys : Array UInt64
  requiredMarkerCount : UInt64

structure ScanResult where
  markers : Array UInt64

-- @describe word ParserProofs.Runtime.AnnotationOptInDiagnosticMarkers.run
def run (input : ScanInput) : ScanResult :=
  ⟨ParserProofs.AnnotationOptInDiagnosticMarkers.choose input.markerKeys input.requiredMarkerCount.toNat⟩

end ParserProofs.Runtime.AnnotationOptInDiagnosticMarkers

end

section

/- Original module: RequiresOptInArguments. -/

namespace ParserProofs.Runtime.RequiresOptInArguments

open ParserProofs.RequiresOptInArguments

structure ScanInput where
  bytes : ByteArray

structure ScanResult where
  messageIndex : Option Nat
  level : Level

private def decodeArgument (row : String) : Argument :=
  match row.front.toNat with
  | 1 => .positional (row.drop 1).copy
  | 2 => .namedMessage
  | 3 => .namedLevel (row.drop 1).copy
  | _ => .ignored

-- @describe word ParserProofs.Runtime.RequiresOptInArguments.run
def run (input : ScanInput) : ScanResult :=
  let records := (String.fromUTF8? input.bytes).getD ""
  let arguments := (records.splitOn (String.singleton (Char.ofNat 0))).map decodeArgument
  let (messageIndex, level) := select arguments
  ⟨messageIndex, level⟩

end ParserProofs.Runtime.RequiresOptInArguments

end

end

section

/- Original module: SuppressionRange. -/

/-
Record-shaped suppression range verdict for the generated word binding.
Input layout: count, qfile, qstart, qend, qsev, then per entry file start end constraint.
-/

namespace ParserProofs.Runtime.SuppressionRange

structure ScanInput where
  words : Array UInt64

structure ScanResult where
  suppressed : Bool
  valid : Bool

private def wordAt (words : Array UInt64) (index : Nat) : UInt64 :=
  words.getD index 0

-- @describe word ParserProofs.Runtime.SuppressionRange.run
def run (input : ScanInput) : ScanResult :=
  let words := input.words
  let count := (wordAt words 0).toNat
  let valid := words.size == 5 + 4 * count
  let qfile := (wordAt words 1).toNat
  let qstart := (wordAt words 2).toNat
  let qend := (wordAt words 3).toNat
  let qsev := (wordAt words 4).toNat
  let entries := (List.range count).map fun index =>
    (⟨(wordAt words (5 + 4 * index)).toNat,
      (wordAt words (5 + 4 * index + 1)).toNat,
      (wordAt words (5 + 4 * index + 2)).toNat,
      (wordAt words (5 + 4 * index + 3)).toNat⟩ : SuppressionEntry)
  ⟨suppressionApplies entries qfile qstart qend qsev, valid⟩

end ParserProofs.Runtime.SuppressionRange

end
