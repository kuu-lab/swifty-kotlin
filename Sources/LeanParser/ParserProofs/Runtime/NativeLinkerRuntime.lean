import ParserProofs.NativeLinker
import ParserProofs.NominalLayoutOrder

set_option warningAsError true

section
/-
Record-shaped default mask layout scan for the generated word binding.
-/

namespace ParserProofs.Runtime.DefaultMaskLayout

structure Input where
  paramCount : UInt64
  layoutCount : UInt64

structure Result where
  output : Array UInt64

-- @describe word ParserProofs.Runtime.DefaultMaskLayout.run
def run (input : Input) : Result :=
  let maskWords := ParserProofs.maskWordCount input.paramCount.toNat
  let pairs := (List.range input.layoutCount.toNat).flatMap fun index =>
    let bit := ParserProofs.maskBitOf index
    [UInt64.ofNat bit.1, UInt64.ofNat bit.2]
  ⟨([UInt64.ofNat maskWords] ++ pairs).toArray⟩

end ParserProofs.Runtime.DefaultMaskLayout

end

section
/-
Record-shaped layout key slots parse for the generated scan binding.
The trailing array is `[pairCount, warningCount, pairs..., warnings...]` with
4 words per pair (keyStart, keyEnd, negative, magnitude) and 3 words per
warning (entryStart, entryEnd, reasonCode).
-/

namespace ParserProofs.Runtime.LayoutKeySlots

open ParserProofs.LayoutKeySlots ParserProofs.JSONRPCFrame

structure Input where
  bytes : ByteArray
  separator : UInt64

structure Result where
  words : Array UInt64

private def reasonCode : SlotWarningReason → Nat
  | .missingAt => 1
  | .trailingAt => 2
  | .integerConversion => 3
  | .emptyKey => 4

private def encodePair (pair : KeySlotPair) : Array UInt64 :=
  #[UInt64.ofNat pair.keyStart, UInt64.ofNat pair.keyEnd, if pair.negative then 1 else 0, UInt64.ofNat pair.magnitude]

private def encodeWarning (warning : KeySlotWarning) : Array UInt64 :=
  #[UInt64.ofNat warning.entryStart, UInt64.ofNat warning.entryEnd, UInt64.ofNat (reasonCode warning.reason)]

-- @describe word ParserProofs.Runtime.LayoutKeySlots.run
def run (input : Input) : Result :=
  let plan := parseKeySlots (ByteInput.ofArray input.bytes) (UInt8.ofNat input.separator.toNat)
  let words := Id.run do
    let mut words := #[UInt64.ofNat plan.pairs.length, UInt64.ofNat plan.warnings.length]
    for pair in plan.pairs do
      for word in encodePair pair do
        words := words.push word
    for warning in plan.warnings do
      for word in encodeWarning warning do
        words := words.push word
    return words
  ⟨words⟩

end ParserProofs.Runtime.LayoutKeySlots

end

section

set_option warningAsError true

namespace ParserProofs.Runtime.LinkPhaseObjectSelectionFFI

open ParserProofs.LinkPhaseObjectSelection

@[extern "kswiftk_lean_word_plan_read_input"]
opaque readInput (context : USize) (index : UInt64) : UInt64

@[extern "kswiftk_lean_word_plan_write_output"]
opaque writeOutput (context : USize) (index value : UInt64) : IO Unit

private def readOptionalNat (context : USize) (inputCount start : Nat) :
    IO (Option (Option Nat × Nat)) := do
  if start > inputCount || inputCount - start < 2 then
    return none
  let present := readInput context (UInt64.ofNat start)
  let value := readInput context (UInt64.ofNat (start + 1))
  if present > 1 then return none
  return some (if present == 1 then some value.toNat else none, start + 2)

private def readBool (context : USize) (inputCount index : Nat) : IO (Option Bool) := do
  if index >= inputCount then return none
  let value := readInput context (UInt64.ofNat index)
  if value > 1 then return none
  return some (value == 1)

private def readUnits (context : USize) (inputCount start count : Nat) :
    IO (Option (List Nat)) := do
  if start > inputCount || count > inputCount - start then return none
  let mut units : List Nat := []
  for index in List.range count do
    let value := readInput context (UInt64.ofNat (start + index))
    if value > 65535 then return none
    units := value.toNat :: units
  return some units.reverse

private def readOptionalUnits (context : USize) (inputCount start : Nat) :
    IO (Option (Option (List Nat) × Nat)) := do
  if start > inputCount || inputCount - start < 2 then return none
  let present := readInput context (UInt64.ofNat start)
  let count := (readInput context (UInt64.ofNat (start + 1))).toNat
  if present > 1 || count > inputCount - start - 2 then return none
  let units ← readUnits context inputCount (start + 2) count
  match units with
  | none => return none
  | some value => return some ((if present == 1 then some value else none), start + 2 + count)

private def parseInput (context : USize) (inputCount : Nat) : IO (Option Input) := do
  let some hasManifestObjects ← readBool context inputCount 0 | return none
  let some includesRuntime ← readBool context inputCount 1 | return none
  let some prelinkedObjectIsUsable ← readBool context inputCount 2 | return none
  let some (manifestFormatVersion, afterManifestVersion) ← readOptionalNat context inputCount 3 | return none
  let some (prelinkedFormatVersion, afterPrelinkedVersion) ←
    readOptionalNat context inputCount afterManifestVersion | return none
  let some (libraryKind, afterLibraryKind) ← readOptionalUnits context inputCount afterPrelinkedVersion | return none
  let some (stdlibManifestHash, afterStdlibHash) ← readOptionalUnits context inputCount afterLibraryKind | return none
  let some (expectedStdlibManifestHash, afterExpectedStdlibHash) ← readOptionalUnits context inputCount afterStdlibHash | return none
  let some (compilerVersion, afterCompilerVersion) ← readOptionalUnits context inputCount afterExpectedStdlibHash | return none
  let some (expectedCompilerVersion, afterExpectedCompilerVersion) ← readOptionalUnits context inputCount afterCompilerVersion | return none
  let some (prelinkedCompilerVersion, afterPrelinkedCompilerVersion) ← readOptionalUnits context inputCount afterExpectedCompilerVersion | return none
  let some (prelinkedRuntimeFingerprint, afterRuntimeFingerprint) ← readOptionalUnits context inputCount afterPrelinkedCompilerVersion | return none
  let some (expectedRuntimeFingerprint, afterExpectedRuntimeFingerprint) ← readOptionalUnits context inputCount afterRuntimeFingerprint | return none
  let some (prelinkedLinkPlanKey, afterLinkPlanKey) ← readOptionalUnits context inputCount afterExpectedRuntimeFingerprint | return none
  let some (expectedLinkPlanKey, afterExpectedLinkPlanKey) ← readOptionalUnits context inputCount afterLinkPlanKey | return none
  let some (manifestTarget, afterManifestTarget) ← readOptionalUnits context inputCount afterExpectedLinkPlanKey | return none
  let some (expectedTarget, afterExpectedTarget) ← readOptionalUnits context inputCount afterManifestTarget | return none
  if inputCount - afterExpectedTarget != 2 then return none
  let manifestObjectCount := (readInput context (UInt64.ofNat afterExpectedTarget)).toNat
  let directoryObjectCount := (readInput context (UInt64.ofNat (afterExpectedTarget + 1))).toNat
  return some {
    manifestObjectsPresent := hasManifestObjects
    manifestFormatVersion := manifestFormatVersion
    libraryKind := libraryKind
    stdlibManifestHash := stdlibManifestHash
    expectedStdlibManifestHash := expectedStdlibManifestHash
    compilerVersion := compilerVersion
    expectedCompilerVersion := expectedCompilerVersion
    prelinkedCompilerVersion := prelinkedCompilerVersion
    prelinkedFormatVersion := prelinkedFormatVersion
    prelinkedObjectIncludesRuntime := includesRuntime
    prelinkedObjectIsUsable := prelinkedObjectIsUsable
    prelinkedRuntimeFingerprint := prelinkedRuntimeFingerprint
    expectedRuntimeFingerprint := expectedRuntimeFingerprint
    prelinkedLinkPlanKey := prelinkedLinkPlanKey
    expectedLinkPlanKey := expectedLinkPlanKey
    manifestTarget := manifestTarget
    expectedTarget := expectedTarget
    manifestObjectCount := manifestObjectCount
    directoryObjectCount := directoryObjectCount
  }

private def sourceCode : Source → Nat
  | .none => 0
  | .prelinkedRuntime => 1
  | .manifestObjects => 2
  | .directoryObjects => 3

@[export kswiftk_lean_link_phase_object_selection_compute]
def compute (context : USize) (inputCount : UInt64) : IO UInt64 := do
  let failure : UInt64 := 18446744073709551615
  let parsed ← parseInput context inputCount.toNat
  match parsed with
  | none => return failure
  | some input =>
    writeOutput context 0 (UInt64.ofNat (sourceCode (selectSource input)))
    return 1

end ParserProofs.Runtime.LinkPhaseObjectSelectionFFI

end

section
/-
Record-shaped linker argument-shape validation for the generated scan binding.
Input is `[fromDriver, executableInitial]`, then the shared length-prefixed
encoding for the path component, output marker, argument initials, and arguments.
-/

namespace ParserProofs.Runtime.LinkerArgumentShape

open ParserProofs.LinkerForceLoadPlan

structure Input where
  words : Array UInt64

structure Result where
  valid : UInt64
  accepted : UInt64

private def bytesAreValid (words : List UInt64) : Bool :=
  words.all fun word => word.toNat <= 255

private def parseArguments : Nat → List UInt64 → Nat → List LFArgument → Option (List LFArgument)
  | 0, words, _, reversed =>
    if words.isEmpty then some reversed.reverse else none
  | count + 1, lengthWord :: rest, wordCount, reversed =>
    let byteCount := lengthWord.toNat
    let restCount := wordCount - 1
    if restCount < byteCount then
      none
    else
      let byteWords := rest.take byteCount
      if bytesAreValid byteWords then
        let bytes := byteWords.map fun word => word.toUInt8
        parseArguments count (rest.drop byteCount) (restCount - byteCount) (bytes :: reversed)
      else
        none
  | _ + 1, [], _, _ => none

private def parseInput (words : List UInt64) : Option (List LFArgument) :=
  match words with
  | [] => none
  | countWord :: rest => parseArguments countWord.toNat rest rest.length []

-- @describe word ParserProofs.Runtime.LinkerArgumentShape.run
def run (input : Input) : Result :=
  let words := input.words.toList
  match words with
  | fromDriver :: executableInitial :: rest =>
    match parseInput rest with
    | some (pathComponent :: marker :: argumentInitials :: arguments) =>
      if fromDriver > 1 || executableInitial > 127 || argumentInitials.length != arguments.length then
        ⟨0, 0⟩
      else
        let accepted := ParserProofs.LinkerArgumentShape.accepts executableInitial.toUInt8 pathComponent marker
          argumentInitials (fromDriver == 1) arguments
        ⟨1, if accepted then 1 else 0⟩
    | _ => ⟨0, 0⟩
  | _ => ⟨0, 0⟩

end ParserProofs.Runtime.LinkerArgumentShape

end

section
/-
Byte-array linker argument tokenizer for the generated word binding.
-/

namespace ParserProofs.Runtime.LinkerArgumentTokenize

open ParserProofs.LinkerArgumentTokenize

structure ScanInput where
  bytes : ByteArray

structure ScanResult where
  words : Array UInt64

def packOutput (bytes : List UInt8) : Array UInt64 := Id.run do
  let arr := bytes.toArray
  let total := arr.size
  let wordCount := (total + 7) / 8
  let mut words : Array UInt64 := Array.mkEmpty (wordCount + 1)
  words := words.push (UInt64.ofNat total)
  for w in [0:wordCount] do
    let base := w * 8
    let mut word : UInt64 := 0
    for b in [0:8] do
      let idx := base + b
      if idx < total then
        word := word ||| (arr[idx]!.toUInt64 <<< (UInt64.ofNat (b * 8)))
    words := words.push word
  return words

-- @describe word ParserProofs.Runtime.LinkerArgumentTokenize.run
def run (input : ScanInput) : ScanResult :=
  ⟨packOutput (ltEncodeResult (ltTokenize input.bytes.toList))⟩

end ParserProofs.Runtime.LinkerArgumentTokenize

end

section
/-
Record-shaped macOS linker force-load planning for the generated scan binding.
Input is the counted length-prefixed argument byte strings; the output
trailing array reproduces the original plan encoding exactly. Malformed input
reports valid = 0 in the fixed output.
-/

namespace ParserProofs.Runtime.LinkerForceLoadPlan

open ParserProofs.LinkerForceLoadPlan

structure Input where
  words : Array UInt64

structure Result where
  valid : UInt64
  output : Array UInt64

private def lfEncodeArgument (bytes : LFArgument) : List UInt64 :=
  UInt64.ofNat bytes.length :: bytes.map fun byte => UInt64.ofNat byte.toNat

private def lfEncodeArguments (arguments : List LFArgument) : List UInt64 :=
  arguments.flatMap lfEncodeArgument

private def lfEncodePlan (plan : LFPlan) : List UInt64 :=
  [(if plan.valid then 1 else 0 : UInt64),
   UInt64.ofNat plan.forceLoadedPaths.length,
   UInt64.ofNat plan.keptArguments.length] ++
  lfEncodeArguments plan.forceLoadedPaths ++
  lfEncodeArguments plan.keptArguments

private def lfBytesAreValid (words : List UInt64) : Bool :=
  words.all fun word => word.toNat <= 255

private def lfParseArguments : Nat → List UInt64 → Nat → List LFArgument → Option (List LFArgument)
  | 0, words, _, reversed =>
    if words.isEmpty then some reversed.reverse else none
  | count + 1, lengthWord :: rest, wordCount, reversed =>
    let byteCount := lengthWord.toNat
    let restCount := wordCount - 1
    if restCount < byteCount then
      none
    else
      let byteWords := rest.take byteCount
      if lfBytesAreValid byteWords then
        let bytes := byteWords.map fun word => word.toUInt8
        lfParseArguments count (rest.drop byteCount) (restCount - byteCount) (bytes :: reversed)
      else
        none
  | _ + 1, [], _, _ => none

private def lfParseInput (words : List UInt64) : Option (List LFArgument) :=
  match words with
  | [] => none
  | countWord :: rest => lfParseArguments countWord.toNat rest rest.length []

-- @describe word ParserProofs.Runtime.LinkerForceLoadPlan.run
def run (input : Input) : Result :=
  match lfParseInput input.words.toList with
  | none => ⟨0, #[]⟩
  | some arguments =>
    ⟨1, (lfEncodePlan (lfPlan arguments)).toArray⟩

end ParserProofs.Runtime.LinkerForceLoadPlan

end

section

set_option warningAsError true

namespace ParserProofs.Runtime.NativeAssignmentTargetsFFI

open ParserProofs.NativeAssignmentTargets

@[extern "kswiftk_lean_word_plan_read_input"]
opaque readInput (context : USize) (index : UInt64) : UInt64

@[extern "kswiftk_lean_word_plan_write_output"]
opaque writeOutput (context : USize) (index value : UInt64) : IO Unit

private def sentinel : UInt64 := 18446744073709551615

private def readTarget (value : UInt64) : Except String (Option UInt32) := do
  if value == sentinel then
    return none
  if value > 4294967295 then
    throw "native assignment targets contains an invalid expression ID"
  return some (UInt32.ofNat value.toNat)

private def readInstructions (wordAt : Nat → UInt64) (count : Nat) : Except String (List Instruction) := do
  let mut reversed := []
  for index in [:count] do
    let offset := 1 + index * 3
    let tag := wordAt offset
    let first ← readTarget (wordAt (offset + 1))
    let second ← readTarget (wordAt (offset + 2))
    let instruction ← match tag with
      | 0 =>
        if first.isSome || second.isSome then
          throw "non-defining native instruction has assignment targets"
        pure .other
      | 1 =>
        match first, second with
        | some target, none => pure (.result target)
        | _, _ => throw "result-defining native instruction has an invalid shape"
      | 2 => pure (.call first second)
      | 3 =>
        match first, second with
        | some target, none => pure (.copy target)
        | _, _ => throw "copy instruction has an invalid target"
      | 4 => pure (.virtualCall first second)
      | _ => throw "unknown native assignment-target instruction tag"
    reversed := instruction :: reversed
  return reversed.reverse

private def assignmentWords (total : Nat) (wordAt : Nat → UInt64) : Except String (Array UInt64) := do
  if total == 0 then
    throw "native assignment targets input is missing its instruction count"
  let instructionCount := (wordAt 0).toNat
  if total != 1 + instructionCount * 3 then
    throw "native assignment targets input has an invalid record count"
  let instructions ← readInstructions wordAt instructionCount
  let assignments := instructions.map assignedTargets
  let firstSeenTargets := plan instructions
  let mut output := #[UInt64.ofNat instructionCount]
  for targets in assignments do
    output := output.push (UInt64.ofNat targets.length)
    for target in targets do
      output := output.push (UInt64.ofNat target.toNat)
  output := output.push (UInt64.ofNat firstSeenTargets.length)
  for target in firstSeenTargets do
    output := output.push (UInt64.ofNat target.toNat)
  return output

structure Input where
  words : Array UInt64

structure Result where
  valid : Bool
  targets : Array UInt64

-- @describe word ParserProofs.Runtime.NativeAssignmentTargetsFFI.run
def run (input : Input) : Result :=
  match assignmentWords input.words.size (fun index => input.words.getD index 0) with
  | .error _ => ⟨false, #[]⟩
  | .ok output => ⟨true, output⟩

@[export kswiftk_lean_native_assignment_targets_compute]
def compute (context : USize) (inputCount : UInt64) : IO UInt64 := do
  match assignmentWords inputCount.toNat (fun index => readInput context index.toUInt64) with
  | .error message => throw (IO.userError message)
  | .ok output =>
    let mut index : UInt64 := 0
    for word in output do
      writeOutput context index word
      index := index + 1
    return UInt64.ofNat output.size

end ParserProofs.Runtime.NativeAssignmentTargetsFFI

end

section

set_option warningAsError true

namespace ParserProofs.Runtime.NativeCFunctionSymbolFFI

open ParserProofs.NativeCFunctionSymbol

@[extern "kswiftk_lean_word_plan_read_input"]
opaque readInput (context : USize) (index : UInt64) : UInt64

@[extern "kswiftk_lean_word_plan_write_output"]
opaque writeOutput (context : USize) (index value : UInt64) : IO Unit

private def readSegment (wordAt : Nat → UInt64) (size start : Nat) (decode : UInt64 → α) :
    Except String (List α × Nat) := do
  if start >= size then
    throw "Missing native C symbol segment length"
  let count := (wordAt start).toNat
  let first := start + 1
  if count > size - first then
    throw "Truncated native C symbol segment"
  let mut reversed := []
  for i in [:count] do
    reversed := decode (wordAt (first + i)) :: reversed
  return (reversed.reverse, first + count)

private def readByteSegments (wordAt : Nat → UInt64) (size start : Nat) : Except String (List (List UInt8)) := do
  let mut index := start
  let mut reversed := []
  while index < size do
    let (bytes, next) ← readSegment wordAt size index UInt64.toUInt8
    reversed := bytes :: reversed
    index := next
  return reversed.reverse

private def decodeScalar (word : UInt64) : NameScalar :=
  ⟨Char.ofNat word.toUInt32.toNat, word.toNat.testBit 32, word.toNat.testBit 33⟩

private def writeBytes (context : USize) (bytes : List UInt8) : IO UInt64 := do
  for (byte, i) in bytes.zipIdx do
    writeOutput context (UInt64.ofNat i) byte.toUInt64
  return UInt64.ofNat bytes.length

private def jvmNameBytes (size : Nat) (wordAt : Nat → UInt64) : Except String (List UInt8) := do
  let arguments ← readByteSegments wordAt size 0
  return (selectJvmName arguments).getD []

private def functionSymbolBytes (size : Nat) (wordAt : Nat → UInt64) : Except String (List UInt8) := do
  if size == 0 then
    throw "Missing native C symbol ID"
  let id := (wordAt 0).toUInt32.toInt32
  let (declaredName, jvmStart) ← readSegment wordAt size 1 decodeScalar
  let (jvmName, facadeStart) ← readSegment wordAt size jvmStart decodeScalar
  let (facade, namespaceStart) ← readSegment wordAt size facadeStart decodeScalar
  let namespaceComponents ← readByteSegments wordAt size namespaceStart
  let symbol := cFunctionSymbol id declaredName jvmName facade namespaceComponents
  return symbol.toUTF8.toList

structure Input where
  words : Array UInt64

structure Result where
  valid : Bool
  bytes : Array UInt64

private def bindingResult (value : Except String (List UInt8)) : Result :=
  match value with
  | .error _ => ⟨false, #[]⟩
  | .ok bytes => ⟨true, (bytes.map UInt8.toUInt64).toArray⟩

@[export kswiftk_lean_native_jvm_name_compute]
def computeJvmName (context : USize) (size : UInt64) : IO UInt64 := do
  match jvmNameBytes size.toNat (fun index => readInput context index.toUInt64) with
  | .error message => throw (IO.userError message)
  | .ok bytes => writeBytes context bytes

@[export kswiftk_lean_native_c_function_symbol_compute]
def computeFunctionSymbol (context : USize) (size : UInt64) : IO UInt64 := do
  match functionSymbolBytes size.toNat (fun index => readInput context index.toUInt64) with
  | .error message => throw (IO.userError message)
  | .ok bytes => writeBytes context bytes

end ParserProofs.Runtime.NativeCFunctionSymbolFFI

namespace ParserProofs.Runtime.NativeJvmName

open ParserProofs.Runtime.NativeCFunctionSymbolFFI

-- @describe word ParserProofs.Runtime.NativeJvmName.run
def run (input : Input) : Result :=
  bindingResult (jvmNameBytes input.words.size fun index => input.words.getD index 0)

end ParserProofs.Runtime.NativeJvmName

namespace ParserProofs.Runtime.NativeCFunctionSymbol

open ParserProofs.Runtime.NativeCFunctionSymbolFFI

-- @describe word ParserProofs.Runtime.NativeCFunctionSymbol.run
def run (input : Input) : Result :=
  bindingResult (functionSymbolBytes input.words.size fun index => input.words.getD index 0)

end ParserProofs.Runtime.NativeCFunctionSymbol

end

section
/-
Record-shaped native link-name mangling for the generated scan binding. The
input layout matches the original word stream (length-prefixed strings,
counted components, kind tags); the mangled UTF-8 bytes are emitted in the
trailing array. Malformed input reports valid = 0.
-/

namespace ParserProofs.Runtime.NativeNameMangling

open ParserProofs.NativeNameMangling

structure Input where
  words : Array UInt64

structure Result where
  valid : UInt64
  bytes : Array UInt64

private def readNatV (vals : Array UInt64) (total index : Nat) : Option Nat :=
  if index >= total then none else some (vals.getD index 0).toNat

private def readBytesV (vals : Array UInt64) (total start length : Nat) : Option (NMBytes × Nat) :=
  if start > total || length > total - start then none
  else
    let bytes := (List.range length).map fun offset =>
      (vals.getD (start + offset) 0)
    if bytes.any (· > 255) then none
    else some ((bytes.map (·.toUInt8)), start + length)

private def readStringV (vals : Array UInt64) (total index : Nat) : Option (NMBytes × Nat) := do
  let length ← readNatV vals total index
  readBytesV vals total (index + 1) length

private def readComponentV (vals : Array UInt64) (total index : Nat) : Option (NMComponent × Nat) :=
  match readNatV vals total index, readNatV vals total (index + 1) with
  | some characterCount, some byteCount => do
    let (bytes, next) ← readBytesV vals total (index + 2) byteCount
    some (⟨bytes, characterCount⟩, next)
  | _, _ => none

-- @describe word ParserProofs.Runtime.NativeNameMangling.run
def run (input : Input) : Result :=
  let vals := input.words
  let total := vals.size
  match readStringV vals total 0 with
  | none => ⟨0, #[]⟩
  | some (moduleName, componentCountIndex) =>
    match readNatV vals total componentCountIndex with
    | none => ⟨0, #[]⟩
    | some componentCount =>
      let rec readComponents (index : Nat) (remaining : Nat) (acc : List NMComponent) : Option (List NMComponent × Nat) :=
        match remaining with
        | 0 => some (acc.reverse, index)
        | n + 1 => do
          let (component, next) ← readComponentV vals total index
          readComponents next n (component :: acc)
      termination_by remaining
      match readComponents (componentCountIndex + 1) componentCount [] with
      | none => ⟨0, #[]⟩
      | some (components, index) =>
        match readNatV vals total index, readNatV vals total (index + 1) with
        | some symbolKind, some declKind =>
          match readStringV vals total (index + 2) with
          | none => ⟨0, #[]⟩
          | some (signature, finalIndex) =>
            if finalIndex != total then ⟨0, #[]⟩ else
            let mangled := nmMangle {
              moduleName := moduleName
              fqComponents := components
              symbolKind := symbolKind
              declKind := declKind
              signature := signature
            }
            ⟨1, (mangled.map fun byte => UInt64.ofNat byte.toNat).toArray⟩
        | _, _ => ⟨0, #[]⟩

end ParserProofs.Runtime.NativeNameMangling

end

section

namespace ParserProofs.Runtime.NativeSymbolRefResolution

structure Input where
  hasParameter : Bool
  hasInternalFunction : Bool
  hasGlobal : Bool
  hasExternalFunction : Bool

structure Result where
  candidate : ParserProofs.NativeSymbolRefResolution.Candidate
  failureAction : ParserProofs.NativeSymbolRefResolution.FailureAction

-- @describe scalar ParserProofs.Runtime.NativeSymbolRefResolution.run
def run (input : Input) : Result :=
  let candidate := ParserProofs.NativeSymbolRefResolution.select
    input.hasParameter
    input.hasInternalFunction
    input.hasGlobal
    input.hasExternalFunction
  ⟨candidate, ParserProofs.NativeSymbolRefResolution.failureAction candidate⟩

end ParserProofs.Runtime.NativeSymbolRefResolution

end

section

set_option warningAsError true

namespace ParserProofs.Runtime.NativeVTableRootABIFFI

open ParserProofs.NativeVTableRootABI

@[extern "kswiftk_lean_word_plan_read_input"]
opaque readInput (context : USize) (index : UInt64) : UInt64

@[extern "kswiftk_lean_word_plan_write_output"]
opaque writeOutput (context : USize) (index value : UInt64) : IO Unit

structure Input where
  words : Array UInt64

structure Result where
  valid : Bool
  selection : UInt64

private def readNat (wordAt : Nat → UInt64) (total index : Nat) : Except String Nat := do
  if index >= total then
    throw "native vtable root ABI input ended before its declared length"
  return (wordAt index).toNat

private def selectEncoded (total : Nat) (wordAt : Nat → UInt64) : Except String UInt64 := do
  if total < 2 then
    throw "native vtable root ABI input is missing its header"
  let slot ← readNat wordAt total 0
  let candidateCount ← readNat wordAt total 1
  if candidateCount * 4 + 2 != total then
    throw "native vtable root ABI input length does not match its candidate count"
  let mut reversedCandidates : List Candidate := []
  for index in [:candidateCount] do
    let base := 2 + index * 4
    let candidateSlot ← readNat wordAt total base
    let distanceCode ← readNat wordAt total (base + 1)
    let symbolID ← readNat wordAt total (base + 2)
    let hasABI ← readNat wordAt total (base + 3)
    if hasABI > 1 then
      throw "native vtable root ABI candidate has an invalid ABI flag"
    let nominalDistance := if distanceCode == 0 then none else some (distanceCode - 1)
    reversedCandidates :=
      ⟨candidateSlot, nominalDistance, symbolID, hasABI == 1⟩ :: reversedCandidates
  let selected := selectRootCandidateIndex slot reversedCandidates.reverse
  return selected.map (fun index => UInt64.ofNat (index + 1)) |>.getD 0

-- @describe word ParserProofs.Runtime.NativeVTableRootABIFFI.run
def run (input : Input) : Result :=
  match selectEncoded input.words.size (fun index => input.words.getD index 0) with
  | .error _ => ⟨false, 0⟩
  | .ok encoded => ⟨true, encoded⟩

@[export kswiftk_lean_native_vtable_root_abi_compute]
def compute (context : USize) (inputCount : UInt64) : IO UInt64 := do
  match selectEncoded inputCount.toNat (fun index => readInput context index.toUInt64) with
  | .error message => throw (IO.userError message)
  | .ok encoded =>
    writeOutput context 0 encoded
    return 1

end ParserProofs.Runtime.NativeVTableRootABIFFI

end

section
/-
Record-shaped NominalAlignment decision for the generated scalar binding.
-/

namespace ParserProofs.Runtime.NominalAlignment

structure DecisionInput where
  nullabilityOk : Bool
  sameSymbol : Bool
  reachable : Bool

structure DecisionResult where
  alignment : ParserProofs.Alignment

-- @describe scalar ParserProofs.Runtime.NominalAlignment.run
def run (input : DecisionInput) : DecisionResult :=
  ⟨ParserProofs.alignNominal input.nullabilityOk input.sameSymbol input.reachable⟩

end ParserProofs.Runtime.NominalAlignment

end

section

namespace ParserProofs.Runtime.NominalLayoutOrderFFI

@[extern "kswiftk_lean_nominal_layout_read_root"]
opaque readRoot (context : USize) (index : USize) : UInt32

@[extern "kswiftk_lean_nominal_layout_load_parents"]
opaque loadParents (context : USize) (node : UInt32) : IO USize

@[extern "kswiftk_lean_nominal_layout_read_parent"]
opaque readParent (context : USize) (index : USize) : IO UInt32

@[extern "kswiftk_lean_nominal_layout_emit"]
opaque emit (context : USize) (kind : UInt8) (node : UInt32) : IO Unit

private def parents (context : USize) (node : Nat) : IO (List Nat) := do
  let count ← loadParents context (UInt32.ofNat node)
  let mut supers := []
  for i in [:count.toNat] do
    let parent ← readParent context (USize.ofNat i)
    supers := parent.toNat :: supers
  return supers.reverse

private def emitIssue (context : USize) (kind : NominalLayoutOrder.IssueKind) (node : Nat) : IO Unit :=
  let code : UInt8 := match kind with
    | .cycle => 1
    | .depth => 2
    | .count => 3
  emit context code (UInt32.ofNat node)

@[export kswiftk_lean_nominal_layout_compute]
def compute (context rootCount : USize) (maxDepth maxTypes : UInt64) : IO Unit := do
  let mut roots := []
  for i in [:rootCount.toNat] do
    roots := (readRoot context (USize.ofNat i)).toNat :: roots
  let plan ← NominalLayoutOrder.planWith (parents context) (emitIssue context)
    roots.reverse maxDepth.toNat maxTypes.toNat
  for node in plan.order do
    emit context 0 (UInt32.ofNat node)

end ParserProofs.Runtime.NominalLayoutOrderFFI

end
