import Std.Data.HashSet
import ParserProofs.CompilerPluginsCore

set_option warningAsError true


namespace ParserProofs.Runtime.AllOpenSelection

open ParserProofs.AllOpenSelection

structure ScanInput where
  bytes : ByteArray

structure ScanResult where
  words : Array UInt64

private def readU64LE (bytes : ByteArray) (pos : Nat) : Option (Nat × Nat) :=
  if pos + 8 <= bytes.size then
    let v : Nat :=
      (bytes.get! pos).toNat +
      (bytes.get! (pos + 1)).toNat * 256 +
      (bytes.get! (pos + 2)).toNat * 65536 +
      (bytes.get! (pos + 3)).toNat * 16777216 +
      (bytes.get! (pos + 4)).toNat * 4294967296 +
      (bytes.get! (pos + 5)).toNat * 1099511627776 +
      (bytes.get! (pos + 6)).toNat * 281474976710656 +
      (bytes.get! (pos + 7)).toNat * 72057594037927936
    some (v, pos + 8)
  else
    none

private def readString (bytes : ByteArray) (pos : Nat) : Option (String × Nat) := do
  let (count, afterLength) ← readU64LE bytes pos
  if afterLength + count <= bytes.size then
    let text ← String.fromUTF8? (bytes.extract afterLength (afterLength + count))
    return (text, afterLength + count)
  else
    none

private structure ParsedEntity where
  kind : Nat
  parentPlusOne : Nat
  isPrivate : Bool
  flags : Nat
  hasTriggerAnnotation : Bool
  deriving Inhabited

private def selectFast (bytes : ByteArray) : Option (Array UInt64) := Id.run do
  let some (triggerCount, pos0) := readU64LE bytes 0 | return none
  let mut pos := pos0
  let mut triggerSet : Std.HashSet String := {}
  for _ in [0:triggerCount] do
    let some (text, nextPos) := readString bytes pos | return none
    triggerSet := triggerSet.insert text
    pos := nextPos

  let some (entityCount, pos1) := readU64LE bytes pos | return none
  pos := pos1
  let mut entities : Array ParsedEntity := Array.mkEmpty entityCount
  for _ in [0:entityCount] do
    let some (kind, p1) := readU64LE bytes pos | return none
    let some (parent, p2) := readU64LE bytes p1 | return none
    let some (privateFlag, p3) := readU64LE bytes p2 | return none
    let some (flags, p4) := readU64LE bytes p3 | return none
    let some (annotationCount, p5) := readU64LE bytes p4 | return none
    pos := p5
    let mut matched := false
    for _ in [0:annotationCount] do
      let some (ann, nextPos) := readString bytes pos | return none
      if !matched && triggerSet.contains ann then
        matched := true
      pos := nextPos
    entities := entities.push {
      kind := kind
      parentPlusOne := parent
      isPrivate := privateFlag != 0
      flags := flags
      hasTriggerAnnotation := matched
    }

  if pos != bytes.size then
    return none

  let mut classes : Array Nat := #[]
  let mut classSet : Std.HashSet Nat := {}
  for idx in [0:entities.size] do
    let e := entities[idx]!
    if e.kind == kindClass &&
       !hasFlag e.flags flagSynthetic &&
       !hasFlag e.flags flagImported &&
       !hasFlag e.flags flagPrecomputed &&
       e.hasTriggerAnnotation then
      classes := classes.push idx
      classSet := classSet.insert idx

  let mut members : Array Nat := #[]
  for idx in [0:entities.size] do
    let e := entities[idx]!
    if e.parentPlusOne != 0 &&
       classSet.contains (e.parentPlusOne - 1) &&
       openableMemberKind e.kind &&
       !e.isPrivate &&
       !hasFlag e.flags flagFinal &&
       !hasFlag e.flags flagSynthetic &&
       !hasFlag e.flags flagImported then
      members := members.push idx

  let mut words : Array UInt64 := Array.mkEmpty (1 + classes.size + members.size)
  words := words.push (UInt64.ofNat (classes.size + members.size))
  for idx in classes do
    words := words.push (UInt64.ofNat idx)
  for idx in members do
    words := words.push (UInt64.ofNat idx)
  return some words

-- @describe word ParserProofs.Runtime.AllOpenSelection.run
def run (input : ScanInput) : ScanResult :=
  match selectFast input.bytes with
  | none => ⟨#[0]⟩
  | some words => ⟨words⟩

end ParserProofs.Runtime.AllOpenSelection

namespace ParserProofs.Runtime.NoArgOverlap

open ParserProofs.NoArgOverlap

structure ScanInput where
  bytes : ByteArray

structure ScanResult where
  words : Array UInt64

def readU64 (bytes : List UInt8) (pos : Nat) : Option (Nat × Nat) :=
  if pos + 8 <= bytes.length then
    some ((((bytes.drop pos).take 8).zipIdx.foldl (fun acc pair => acc + pair.1.toNat * 256 ^ pair.2) 0), pos + 8)
  else none

def readBool (bytes : List UInt8) (pos : Nat) : Option (Bool × Nat) :=
  if pos < bytes.length then some (bytes.getD pos 0 != 0, pos + 1) else none

def readFlags (bytes : List UInt8) (pos : Nat) : Nat → Option (List Bool × Nat)
  | 0 => some ([], pos)
  | count + 1 =>
    match readBool bytes pos with
    | none => none
    | some (flag, next) =>
      match readFlags bytes next count with
      | none => none
      | some (flags, finish) => some (flag :: flags, finish)

def readCtor (bytes : List UInt8) (pos : Nat) : Option (ConstructorInput × Nat) :=
  match readU64 bytes pos with
  | none => none
  | some (parameterCount, afterCount) =>
    match readU64 bytes afterCount with
    | none => none
    | some (flagCount, afterFlagCount) =>
      match readFlags bytes afterFlagCount flagCount with
      | none => none
      | some (flags, afterFlags) =>
        match readBool bytes afterFlags with
        | none => none
        | some (isPrimary, finish) => some (⟨parameterCount, flags, isPrimary⟩, finish)

def readCtors (bytes : List UInt8) (pos : Nat) : Nat → Option (List ConstructorInput × Nat)
  | 0 => some ([], pos)
  | count + 1 =>
    match readCtor bytes pos with
    | none => none
    | some (ctor, next) =>
      match readCtors bytes next count with
      | none => none
      | some (ctors, finish) => some (ctor :: ctors, finish)

def parseInput (bytes : List UInt8) : Option (List ConstructorInput) :=
  match readU64 bytes 0 with
  | none => none
  | some (count, afterCount) =>
    match readCtors bytes afterCount count with
    | none => none
    | some (ctors, finish) => if finish == bytes.length then some ctors else none

-- @describe word ParserProofs.Runtime.NoArgOverlap.run
def run (input : ScanInput) : ScanResult :=
  match parseInput input.bytes.toList with
  | none => ⟨#[2]⟩
  | some ctors => ⟨#[if shouldSkip ctors then 1 else 0]⟩

end ParserProofs.Runtime.NoArgOverlap

/-
Record-shaped power-assert capture collection for the generated word binding.
-/

namespace ParserProofs.Runtime.PowerAssertCaptures

open ParserProofs.PowerAssertCaptures

structure PowerAssertCapturesInput where
  words : Array UInt64
  rootIndex : UInt64
  baseOffset : UInt64

structure PowerAssertCapturesResult where
  valid : UInt8
  captures : Array UInt64

-- @describe word ParserProofs.Runtime.PowerAssertCaptures.run
def run (input : PowerAssertCapturesInput) : PowerAssertCapturesResult :=
  let words := input.words.map UInt64.toNat
  match collectWire words input.rootIndex.toNat input.baseOffset.toNat with
  | none => ⟨0, #[]⟩
  | some captures => ⟨1, encodeCaptures captures⟩

end ParserProofs.Runtime.PowerAssertCaptures

/- Length-prefixed plugin option extraction for the generated scan binding.
The output word array is a byte count followed by little-endian packed output bytes. -/


namespace ParserProofs.Runtime.PluginOptions

open ParserProofs.PluginOptions

structure ScanInput where
  bytes : ByteArray

structure ScanResult where
  words : Array UInt64

private def readU64LE (bytes : ByteArray) (pos : Nat) : Option (Nat × Nat) :=
  if pos + 8 <= bytes.size then
    let v : Nat :=
      (bytes.get! pos).toNat +
      (bytes.get! (pos + 1)).toNat * 256 +
      (bytes.get! (pos + 2)).toNat * 65536 +
      (bytes.get! (pos + 3)).toNat * 16777216 +
      (bytes.get! (pos + 4)).toNat * 4294967296 +
      (bytes.get! (pos + 5)).toNat * 1099511627776 +
      (bytes.get! (pos + 6)).toNat * 281474976710656 +
      (bytes.get! (pos + 7)).toNat * 72057594037927936
    some (v, pos + 8)
  else
    none

private def pushU64LE (out : ByteArray) (value : Nat) : ByteArray := Id.run do
  let mut acc := out
  let mut v := value
  for _ in [0:8] do
    acc := acc.push (UInt8.ofNat (v &&& 0xFF))
    v := v >>> 8
  return acc

private def pushSlice (out src : ByteArray) (start stop : Nat) : ByteArray := Id.run do
  let mut acc := pushU64LE out (stop - start)
  for i in [start:stop] do
    acc := acc.push (src.get! i)
  return acc

private def hasPluginPrefix (bytes : ByteArray) (start stop : Nat) : Bool :=
  stop - start >= 7 &&
  bytes.get! start == 0x70 &&
  bytes.get! (start + 1) == 0x6c &&
  bytes.get! (start + 2) == 0x75 &&
  bytes.get! (start + 3) == 0x67 &&
  bytes.get! (start + 4) == 0x69 &&
  bytes.get! (start + 5) == 0x6e &&
  bytes.get! (start + 6) == 0x3a

private def findByteInSlice (bytes : ByteArray) (start stop : Nat) (needle : UInt8) : Option Nat := Id.run do
  for i in [start:stop] do
    if bytes.get! i == needle then
      return some i
  return none

private structure OptionSlice where
  idStart : Nat
  idStop : Nat
  keyStart : Nat
  keyStop : Nat
  valStart : Nat
  valStop : Nat

private def planFast (bytes : ByteArray) : ByteArray := Id.run do
  let some (flagCount, pos0) := readU64LE bytes 0 | return ByteArray.empty
  let mut pos := pos0
  let total := bytes.size
  let mut options : Array OptionSlice := #[]
  let mut payloadBytes : Nat := 0
  for _ in [0:flagCount] do
    let some (len, start) := readU64LE bytes pos | return ByteArray.empty
    if len > total - start then
      return ByteArray.empty
    let stop := start + len
    pos := stop
    if hasPluginPrefix bytes start stop then
      if let some colon := findByteInSlice bytes (start + 7) stop colonByte then
        if let some equals := findByteInSlice bytes (colon + 1) stop equalsByte then
          let idStart := start + 7
          let keyStart := colon + 1
          let valStart := equals + 1
          options := options.push {
            idStart := idStart
            idStop := colon
            keyStart := keyStart
            keyStop := equals
            valStart := valStart
            valStop := stop
          }
          payloadBytes := payloadBytes + 24 + (colon - idStart) + (equals - keyStart) + (stop - valStart)
  if pos != total then
    return ByteArray.empty

  let mut out := ByteArray.emptyWithCapacity (8 + payloadBytes)
  out := pushU64LE out options.size
  for opt in options do
    out := pushSlice out bytes opt.idStart opt.idStop
    out := pushSlice out bytes opt.keyStart opt.keyStop
    out := pushSlice out bytes opt.valStart opt.valStop
  return out

def packOutput (bytes : ByteArray) : Array UInt64 := Id.run do
  let total := bytes.size
  let wordCount := (total + 7) / 8
  let mut words : Array UInt64 := Array.mkEmpty (wordCount + 1)
  words := words.push (UInt64.ofNat total)
  for w in [0:wordCount] do
    let base := w * 8
    let mut word : UInt64 := 0
    for b in [0:8] do
      let idx := base + b
      if idx < total then
        word := word ||| ((bytes.get! idx).toUInt64 <<< (UInt64.ofNat (b * 8)))
    words := words.push word
  return words

-- @describe word ParserProofs.Runtime.PluginOptions.run
def run (input : ScanInput) : ScanResult :=
  ⟨packOutput (planFast input.bytes)⟩

end ParserProofs.Runtime.PluginOptions

/-
Record-shaped serializer mask plan for the generated scan binding.
-/

namespace ParserProofs.Runtime.SerializerMask

open ParserProofs

structure Input where
  flags : Array UInt64

structure Result where
  allMask : UInt64
  optionalMask : UInt64
  requiredMask : UInt64

-- @describe word ParserProofs.Runtime.SerializerMask.run
def run (input : Input) : Result :=
  let count := input.flags.size
  let hasDefault := fun i => input.flags[i]! != 0
  let (all, optional, required) := smPlan count hasDefault
  ⟨UInt64.ofNat all, UInt64.ofNat optional, UInt64.ofNat required⟩

end ParserProofs.Runtime.SerializerMask

/-
Record-shaped serialization property selection for the generated scan binding.
Input layout: [childCount, per child: eligible, nameId, argCount,
per arg: byteCount, bytes...]. The trailing output reproduces the legacy
encoding: [selCount, per selected: nameId, hasBytes, bytesLen, bytes...].
-/

namespace ParserProofs.Runtime.SerializerProperties

open ParserProofs

structure Input where
  words : Array UInt64

structure Result where
  words : Array UInt64

private def readArgs (words : Array UInt64) (start : Nat) : Nat → List (List Nat) × Nat
  | 0 => ([], start)
  | n + 1 =>
    let byteCount := (words[start]!).toNat
    let bytes := (List.range byteCount).map (fun i => (words[start + 1 + i]!).toNat)
    let (rest, next) := readArgs words (start + 1 + byteCount) n
    (bytes :: rest, next)

private def readChildren (words : Array UInt64) : Nat → Nat → List SPChild
  | 0, _ => []
  | n + 1, pos =>
    let eligible := words[pos]! != 0
    let nameId := (words[pos + 1]!).toNat
    let argCount := (words[pos + 2]!).toNat
    let (args, next) := readArgs words (pos + 3) argCount
    ⟨eligible, nameId, args⟩ :: readChildren words n next

private def encodeSelection (sel : SPSelection) : List UInt64 :=
  match sel.serialBytes with
  | none => [UInt64.ofNat sel.nameId, 0, 0]
  | some bytes =>
    [UInt64.ofNat sel.nameId, 1, UInt64.ofNat bytes.length] ++ bytes.map UInt64.ofNat

-- @describe word ParserProofs.Runtime.SerializerProperties.run
def run (input : Input) : Result :=
  let childCount := (input.words[0]!).toNat
  let children := readChildren input.words childCount 1
  let selected := spScan children
  ⟨(UInt64.ofNat selected.length :: selected.flatMap encodeSelection).toArray⟩

end ParserProofs.Runtime.SerializerProperties
