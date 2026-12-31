import ParserProofs.ArchivePackagingPlans

-- Each source is wrapped in `section` so a top-level `open` stays inside that source.

section
namespace ParserProofs.Runtime.ManifestResolutionFFI

open ParserProofs.ManifestResolution

@[extern "kswiftk_lean_word_plan_read_input"]
opaque readInput (context : USize) (index : UInt64) : UInt64

@[extern "kswiftk_lean_word_plan_write_output"]
opaque writeOutput (context : USize) (index value : UInt64) : IO Unit

private def readWord (read : UInt64 → UInt64) (limit index : Nat) : Except String UInt64 := do
  if index >= limit then
    throw "Incomplete manifest resolution input"
  return read index.toUInt64

private def readString (read : UInt64 → UInt64) (limit start : Nat) : Except String (String × Nat) := do
  let length := (← readWord read limit start).toNat
  let endIndex := start + 1 + length
  if endIndex > limit then
    throw "Incomplete manifest resolution string"
  let mut bytes := ByteArray.empty
  for index in [start + 1:endIndex] do
    let word := read index.toUInt64
    if word > 255 then
      throw "Invalid manifest resolution byte"
    bytes := bytes.push word.toUInt8
  let some value := String.fromUTF8? bytes
    | throw "Invalid manifest resolution UTF-8"
  return (value, endIndex)

private def readSubstitution (read : UInt64 → UInt64) (limit start : Nat) (applicationID : String) :
    Except String (String × Nat) := do
  let count := (← readWord read limit start).toNat
  if count == 0 || count > limit - (start + 1) then
    throw "Invalid manifest resolution piece count"
  let mut pieces := []
  let mut index := start + 1
  for _ in [:count] do
    let (piece, next) ← readString read limit index
    pieces := piece :: pieces
    index := next
  return (substituteApplicationID applicationID pieces.reverse, index)

private def readQualification (read : UInt64 → UInt64) (limit start : Nat) (packageName : String) :
    Except String (String × Nat) := do
  let (element, attributeIndex) ← readString read limit start
  let (attributeName, valueIndex) ← readString read limit attributeIndex
  let (value, flagsIndex) ← readString read limit valueIndex
  let leadingDot ← readWord read limit flagsIndex
  let anyDot ← readWord read limit (flagsIndex + 1)
  if leadingDot > 1 || anyDot > 1 then
    throw "Invalid manifest resolution dot flags"
  return (qualify packageName element attributeName value (leadingDot == 1) (anyDot == 1), flagsIndex + 2)

private def liftResult (result : Except String α) : IO α :=
  match result with
  | .ok value => pure value
  | .error message => throw (IO.userError message)

/- Inputs start with [operation, rowCount, commonString]. Strings are byte count
   followed by UTF-8 bytes, one per word. Operation 0 uses the application ID
   and rows of [pieceCount, pieces...]. Operation 1 uses the package name and
   rows of [element, attributeName, value, leadingDot, anyDot]. Each row returns one
   length-prefixed UTF-8 string. -/
@[specialize] private def resolveWords [Monad m] (read : UInt64 → UInt64) (limit : Nat)
    (emit : σ → UInt64 → m σ) (initial : σ) : ExceptT String m σ := do
  let operation ← ExceptT.mk (pure (readWord read limit 0))
  let count := (← ExceptT.mk (pure (readWord read limit 1))).toNat
  let (commonString, start) ← ExceptT.mk (pure (readString read limit 2))
  if operation > 1 || count > limit - start then
    throw "Invalid manifest resolution header"
  let readRow := if operation == 0 then readSubstitution else readQualification
  let mut inputIndex := start
  let mut output := initial
  for _ in [:count] do
    let (value, next) ← ExceptT.mk (pure (readRow read limit inputIndex commonString))
    inputIndex := next
    let bytes := value.toUTF8
    output ← liftM (emit output bytes.size.toUInt64)
    for byte in bytes do
      output ← liftM (emit output byte.toNat.toUInt64)
  if inputIndex != limit then
    throw "Trailing manifest resolution input"
  return output

@[export kswiftk_lean_manifest_resolution_compute]
def compute (context : USize) (inputCount : UInt64) : IO UInt64 := do
  let result ← (resolveWords (readInput context) inputCount.toNat (fun index word => do
    writeOutput context index word
    pure (index + 1)) (0 : UInt64)).run
  liftResult result

structure ManifestResolutionInput where
  words : Array UInt64

structure ManifestResolutionResult where
  valid : Bool
  words : Array UInt64

-- @describe word ParserProofs.Runtime.ManifestResolutionFFI.run
def run (input : ManifestResolutionInput) : ManifestResolutionResult :=
  match (resolveWords (m := Id) (fun index => input.words[index.toNat]?.getD 0)
      input.words.size (fun words word => pure (words.push word)) (#[] : Array UInt64)).run with
  | .ok words => ⟨true, words⟩
  | .error _ => ⟨false, #[]⟩

end ParserProofs.Runtime.ManifestResolutionFFI
end

section
/-
Record-shaped manifest wrapping for the generated scan binding.
-/

namespace ParserProofs.Runtime.ManifestWrap

open ParserProofs

structure Input where
  bytes : Array UInt64
  hasMain : UInt64

structure Result where
  manifest : Array UInt64

private def buildManifestFast (bytes : Array Nat) (hasMain : Bool) : Array Nat := Id.run do
  let mut out : Array Nat := mwVersionHeader.toArray
  if hasMain && !bytes.isEmpty then
    let total := bytes.size
    let mut offset : Nat := 0
    while offset < total do
      let isFirst := offset == 0
      let take := if isFirst then 70 else 69
      let chunkEnd := min total (offset + take)
      if !isFirst then
        out := out.push 32
      for i in [offset:chunkEnd] do
        out := out.push bytes[i]!
      out := out.push 13
      out := out.push 10
      offset := chunkEnd
  out := out.push 13
  out := out.push 10
  return out

-- @describe word ParserProofs.Runtime.ManifestWrap.run
def run (input : Input) : Result :=
  let bytes := input.bytes.map UInt64.toNat
  let manifest := buildManifestFast bytes (input.hasMain != 0)
  ⟨manifest.foldl (fun acc b => acc.push (UInt64.ofNat b)) #[]⟩

end ParserProofs.Runtime.ManifestWrap
end
