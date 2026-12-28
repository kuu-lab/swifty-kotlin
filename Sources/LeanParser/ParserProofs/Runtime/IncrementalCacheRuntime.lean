import Init.Data.SInt.Basic
import ParserProofs.IncrementalCache
import ParserProofs.Runtime.WordReader
import ParserProofs.CoroutineGC

namespace ParserProofs.Runtime.DeclarationHashRangesFFI

open ParserProofs.DeclarationHashRanges

@[extern "kswiftk_lean_word_plan_read_input"]
opaque readInput (context : USize) (index : UInt64) : UInt64

@[extern "kswiftk_lean_word_plan_write_output"]
opaque writeOutput (context : USize) (index value : UInt64) : IO Unit

structure Input where
  words : Array UInt64

structure Result where
  valid : Bool
  ranges : Array UInt64

/- One source length followed by nine words per declaration: signed declaration and body
   endpoints, then has-body, expression-body, script-entry, inline and explicit-return-type flags.
   Outputs four pairs of byte offsets and the append-body flag for each declaration. -/
private def planRanges (total : Nat) (wordAt : Nat → UInt64) : Option (Array Plan) := do
  guard (total != 0 && (total - 1) % 9 == 0)
  let length := (wordAt 0).toNat
  let mut declarations := #[]
  for row in [:(total - 1) / 9] do
    let read (field : Nat) := wordAt (1 + 9 * row + field)
    let body : Option Body :=
      if read 4 == 0 then none
      else some ⟨(read 2).toInt64.toInt, (read 3).toInt64.toInt, read 5 != 0⟩
    declarations := declarations.push {
      start := (read 0).toInt64.toInt
      stop := (read 1).toInt64.toInt
      body
      isScriptEntryPoint := read 6 != 0
      isInline := read 7 != 0
      hasReturnType := read 8 != 0
    }
  return plans length declarations

private def encodePlan (p : Plan) : Array UInt64 :=
  #[p.whole.start.toUInt64, p.whole.stop.toUInt64,
    p.body.start.toUInt64, p.body.stop.toUInt64,
    p.signaturePrefix.start.toUInt64, p.signaturePrefix.stop.toUInt64,
    p.signatureSuffix.start.toUInt64, p.signatureSuffix.stop.toUInt64,
    if p.appendBodyToSignature then 1 else 0]

-- @describe word ParserProofs.Runtime.DeclarationHashRangesFFI.run
def run (input : Input) : Result :=
  match planRanges input.words.size (fun index => input.words.getD index 0) with
  | none => ⟨false, #[]⟩
  | some result => ⟨true, result.flatMap encodePlan⟩

@[export kswiftk_lean_declaration_hash_ranges_compute]
def compute (context : USize) (inputCount : UInt64) : IO UInt64 := do
  let some result := planRanges inputCount.toNat (fun index => readInput context index.toUInt64)
    | throw (IO.userError "Invalid declaration hash range input length")
  let mut written : UInt64 := 0
  for p in result do
    for word in encodePlan p do
      writeOutput context written word
      written := written + 1
  return written

end ParserProofs.Runtime.DeclarationHashRangesFFI

/-
Record-shaped declaration invalidation scan for the generated binding.
Input is `[idCount, hashCount, currentCount, previousCount, units...]` where each
unit is `[id, signatureHash, bodyHash, referenceCount, references...]` and the
two sections are back to back. The invalidated ids are emitted in the trailing
array. Malformed input reports valid = 0.
-/

namespace ParserProofs.Runtime.DeclarationInvalidation

open ParserProofs.DeclarationInvalidation

structure Input where
  words : Array UInt64

structure Result where
  valid : UInt64
  invalidated : Array UInt64

private def readUnits (vals : Array UInt64) (cursor count idCount hashCount : Nat) :
    Option (Array DIUnit × Nat) :=
  let inputCount := vals.size
  let wordAt := fun index => (vals.getD index 0).toNat
  let rec go (next : Nat) (remaining : Nat) (units : Array DIUnit) : Option (Array DIUnit × Nat) :=
    match remaining with
    | 0 => some (units, next)
    | n + 1 =>
      if next + 4 > inputCount then none
      else
        let id := wordAt next
        let signatureHash := wordAt (next + 1)
        let bodyHash := wordAt (next + 2)
        let referenceCount := wordAt (next + 3)
        if id >= idCount || signatureHash >= hashCount || bodyHash >= hashCount then none
        else
          let afterHeader := next + 4
          if referenceCount > inputCount - afterHeader then none
          else
            let references := (List.range referenceCount).map fun offset => wordAt (afterHeader + offset)
            if references.any (· >= idCount) then none
            else
              go (afterHeader + referenceCount) n
                (units.setIfInBounds id ({ present := true, signatureHash := signatureHash, bodyHash := bodyHash, references := references } : DIUnit))
  termination_by remaining
  go cursor count (Array.replicate idCount diAbsent)

-- @describe word ParserProofs.Runtime.DeclarationInvalidation.run
def run (input : Input) : Result :=
  let vals := input.words
  let count := vals.size
  if count < 4 then ⟨0, #[]⟩
  else
    let wordAt := fun index => (vals.getD index 0).toNat
    let idCount := wordAt 0
    let hashCount := wordAt 1
    let currentCount := wordAt 2
    let previousCount := wordAt 3
    match readUnits vals 4 currentCount idCount hashCount with
    | none => ⟨0, #[]⟩
    | some (current, afterCurrent) =>
      match readUnits vals afterCurrent previousCount idCount hashCount with
      | none => ⟨0, #[]⟩
      | some (previous, afterPrevious) =>
        if afterPrevious != count || current.size != previous.size then ⟨0, #[]⟩
        else
          ⟨1, ((diInvalidated current previous).map Nat.toUInt64).toArray⟩

end ParserProofs.Runtime.DeclarationInvalidation

/-
Record-shaped declaration reference-edge scan for the generated binding.
Input is `[declCount, (id, name, identCount, idents...)..., convCount, convs...]`;
the trailing array reproduces the original flat `(len, targets...)` encoding.
Malformed input reports valid = 0.
-/

namespace ParserProofs.Runtime.DeclarationReferenceEdges

open ParserProofs.DeclarationReferenceEdges

structure Input where
  words : Array UInt64

structure Result where
  valid : UInt64
  output : Array UInt64

open ParserProofs.Runtime.WordReader (Reader nat counted decodeAll)

private def readDeclaration : Reader DGDecl := do
  let id ← nat
  let name ← nat
  let identifiers ← counted nat
  return { id := id, name := name, identifiers := identifiers }

private def readInput : Reader (List DGDecl × List Nat) := do
  let declarations ← counted readDeclaration
  let conventions ← counted nat
  return (declarations, conventions)

-- @describe word ParserProofs.Runtime.DeclarationReferenceEdges.run
def run (input : Input) : Result :=
  match decodeAll readInput input.words with
  | none => ⟨0, #[]⟩
  | some (declarations, conventions) =>
    let references := dgBuild declarations conventions
    let encoded := references.flatMap fun targetIDs =>
      UInt64.ofNat targetIDs.length :: targetIDs.map UInt64.ofNat
    ⟨1, encoded.toArray⟩

end ParserProofs.Runtime.DeclarationReferenceEdges

/-
Record-shaped dependency recompilation scan for the generated binding.
Input is `[fileCount, symbolCount, packageCount, changedCount, allCount,
changed..., allFiles..., fileRecords...]` where each record is
`[providedCount, provided..., dependedCount, depended..., hasPackage, package?,
wildcardCount, wildcards...]`. Affected positions index the allFiles order and
are emitted in the trailing array. Malformed input reports valid = 0.
-/

namespace ParserProofs.Runtime.DependencyRecompilation

open ParserProofs.DependencyRecompilation

structure Input where
  words : Array UInt64

structure Result where
  valid : UInt64
  positions : Array UInt64

open ParserProofs.Runtime.WordReader (Reader word nat index counted times decodeAll)

private def readFile (symbolCount packageCount : Nat) : Reader DGFile := do
  let provided ← counted (index symbolCount)
  let depended ← counted (index symbolCount)
  let package ← match ← word with
    | 0 => pure none
    | 1 => some <$> index packageCount
    | _ => failure
  let wildcards ← counted (index packageCount)
  return { provided := provided, depended := depended, package := package, wildcards := wildcards }

private def readInput : Reader (Array DGFile × Nat × Nat × List Nat × Array Nat) := do
  let fileCount ← nat
  let symbolCount ← nat
  let packageCount ← nat
  let changedCount ← nat
  let allCount ← nat
  if packageCount == 0 then failure
  let changed ← times changedCount (index fileCount)
  let allFiles ← times allCount (index fileCount)
  let files ← times fileCount (readFile symbolCount packageCount)
  return (files.toArray, symbolCount, packageCount, changed, allFiles.toArray)

-- @describe word ParserProofs.Runtime.DependencyRecompilation.run
def run (input : Input) : Result :=
  match decodeAll readInput input.words with
  | none => ⟨0, #[]⟩
  | some (files, symbolCount, packageCount, changed, allFiles) =>
    ⟨1, ((dgAffectedPositions files symbolCount packageCount changed allFiles).map Nat.toUInt64).toArray⟩

end ParserProofs.Runtime.DependencyRecompilation

namespace ParserProofs.Runtime.WatchIncremental

structure ScanInput where
  bytes : ByteArray
  isJVM : Bool

structure ScanResult where
  valid : Bool
  shouldAppend : Bool

-- @describe word ParserProofs.Runtime.WatchIncremental.run
def run (input : ScanInput) : ScanResult :=
  match CLIArguments.parseInput input.bytes.toList with
  | none => ⟨false, false⟩
  | some args => ⟨true, ParserProofs.WatchIncremental.shouldAppend input.isJVM args⟩

end ParserProofs.Runtime.WatchIncremental
