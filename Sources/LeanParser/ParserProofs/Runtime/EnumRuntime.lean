import ParserProofs.Enum
import Batteries.Data.List.Basic

set_option warningAsError true

/- Byte-array placeholder parser for the generated typed scan binding.
   Packed output bytes are little-endian, with property bytes followed by
   stable-helper bytes. The fixed output fields carry both byte counts. -/

namespace ParserProofs.Runtime.EnumConstructorPropertyParse

open ParserProofs.EnumConstructorPropertyCall

structure ScanInput where
  bytes : ByteArray
  argumentCount : UInt64
  symbolIsNil : Bool

structure ScanResult where
  valid : Bool
  access : UInt8
  classIDBits : UInt32
  propertyByteCount : UInt64
  helperByteCount : UInt64
  packedBytes : Array UInt64

def packChunk (chunk : List UInt8) : UInt64 :=
  UInt64.ofNat (chunk.zipIdx.foldl (fun acc pair => acc + pair.1.toNat * 256 ^ pair.2) 0)

def packBytes (bytes : List UInt8) : Array UInt64 :=
  ((bytes.toChunks 8).map packChunk).toArray

-- @describe word ParserProofs.Runtime.EnumConstructorPropertyParse.run
def run (input : ScanInput) : ScanResult :=
  match parsePlaceholder input.bytes.toList input.argumentCount.toNat input.symbolIsNil with
  | none => ⟨false, 0, 0, 0, 0, #[]⟩
  | some parsed =>
    let helper := stableHelperName parsed.access parsed.propertyBytes
    let packed := packBytes (parsed.propertyBytes ++ helper)
    ⟨true, accessCode parsed.access, UInt32.ofNat parsed.classIDBits,
      UInt64.ofNat parsed.propertyBytes.length, UInt64.ofNat helper.length, packed⟩

end ParserProofs.Runtime.EnumConstructorPropertyParse

/- Fixed-width rewrite decision for the generated typed word binding. -/

namespace ParserProofs.Runtime.EnumConstructorPropertyPlan

open ParserProofs.EnumConstructorPropertyCall

structure Input where
  access : UInt8
  classIsEnum : Bool
  helperFound : Bool
  resultExists : Bool
  propertyTypeAvailable : Bool
  propertyType : UInt32
  anyType : UInt32
  unitType : UInt32

structure Result where
  rewrite : Bool
  useExistingResult : Bool
  resultType : UInt32

-- @describe word ParserProofs.Runtime.EnumConstructorPropertyPlan.run
def run (input : Input) : Result :=
  let plan := planRewrite (accessFromCode input.access) input.classIsEnum input.helperFound
    input.resultExists input.propertyTypeAvailable input.propertyType.toNat input.anyType.toNat input.unitType.toNat
  ⟨plan.rewrite, plan.useExistingResult, UInt32.ofNat plan.resultType⟩

end ParserProofs.Runtime.EnumConstructorPropertyPlan

namespace ParserProofs.Runtime.EnumEntriesRewrite

structure Input where
  isProperty : Bool
  hasEntriesName : Bool
  isSynthetic : Bool

structure Result where
  eligible : Bool

-- @describe scalar ParserProofs.Runtime.EnumEntriesRewrite.run
def run (input : Input) : Result :=
  ⟨input.isProperty && input.hasEntriesName && input.isSynthetic⟩

theorem eligible_iff (input : Input) :
    (run input).eligible = true ↔
      input.isProperty = true ∧ input.hasEntriesName = true ∧ input.isSynthetic = true := by
  simp [run, Bool.and_eq_true, and_assoc]

theorem user_declared_is_preserved (input : Input) (userDeclared : input.isSynthetic = false) :
    (run input).eligible = false := by
  simp [run, userDeclared]

end ParserProofs.Runtime.EnumEntriesRewrite

namespace ParserProofs.Runtime.EnumEntryConstructorInitializationFFI

open ParserProofs

@[extern "kswiftk_lean_enum_entry_initialization_read"]
opaque readWord (context : USize) (index : UInt64) : UInt64

@[extern "kswiftk_lean_enum_entry_initialization_write"]
opaque writeWord (context : USize) (word : UInt64) : IO Unit

private def readParameters (context : USize) (count : Nat) : IO (List EnumEntryConstructorParameter) := do
  let mut parameters := []
  for index in [0:count] do
    let base := 1 + 3 * index
    parameters := {
      supplied := (readWord context (UInt64.ofNat base)).toNat != 0
      isVararg := (readWord context (UInt64.ofNat (base + 1))).toNat != 0
      hasDefault := (readWord context (UInt64.ofNat (base + 2))).toNat != 0
    } :: parameters
  return parameters.reverse

@[export kswiftk_lean_enum_entry_initialization_compute]
def compute (context : USize) (inputCount : UInt64) : IO UInt64 := do
  let failure : UInt64 := 18446744073709551615
  if inputCount == 0 then return failure
  let parameterCount := (readWord context 0).toNat
  if inputCount.toNat != 1 + 3 * parameterCount then return failure
  let parameters ← readParameters context parameterCount
  let evaluationOrder := enumEntryConstructorDefaultEvaluationOrder parameters
  writeWord context (UInt64.ofNat evaluationOrder.length)
  for index in evaluationOrder do
    writeWord context (UInt64.ofNat index)
  return UInt64.ofNat (evaluationOrder.length + 1)

end ParserProofs.Runtime.EnumEntryConstructorInitializationFFI

/-
Record-shaped enum header scan for the generated word binding.
-/

namespace ParserProofs.Runtime.EnumHeaderScan

open ParserProofs

structure Input where
  words : Array UInt64

structure Result where
  bodyFound : UInt8
  index : UInt64

-- @describe word ParserProofs.Runtime.EnumHeaderScan.run
def run (input : Input) : Result :=
  let outcome := ehScanHeader (input.words.toList.map UInt64.toNat)
  ⟨match outcome with
   | .bodyFound _ => 1
   | .noBody _ => 0,
   match outcome with
   | .bodyFound index => UInt64.ofNat index
   | .noBody index => UInt64.ofNat index⟩

end ParserProofs.Runtime.EnumHeaderScan

namespace ParserProofs.Runtime.EnumLazyInitTriggers

open ParserProofs.EnumLazyInitTriggers

structure Input where
  words : Array UInt64

structure Result where
  valid : Bool
  words : Array UInt64

private def optionalSymbol (value : UInt64) : Option UInt64 :=
  if value == UInt64.ofNat (2 ^ 64 - 1) then none else some value

-- Input: function symbol, enum initializer flag, then (index, kind, enum, companion, block) rows.
-- Output: (index, initializer symbol) pairs, ordered by instruction and call order.
-- @describe word ParserProofs.Runtime.EnumLazyInitTriggers.run
def run (input : Input) : Result := Id.run do
  let count := input.words.size
  if count < 2 || (count - 2) % 5 != 0 then return ⟨false, #[]⟩
  let word (index : Nat) := input.words.getD index 0
  let function := word 0
  let isEnumInitializer := word 1 != 0
  let mut words := #[]
  for row in [:((count - 2) / 5)] do
    let offset := 2 + 5 * row
    let index := word offset
    let kind := word (offset + 1)
    let enumInit := optionalSymbol (word (offset + 2))
    let trigger : Option Trigger := match kind with
      | 0 =>
        let companionInit := optionalSymbol (word (offset + 3))
        let blockInit := optionalSymbol (word (offset + 4))
        some (.entry enumInit companionInit blockInit)
      | 1 => some (.companionCall enumInit)
      | _ => none
    let some trigger := trigger | return ⟨false, #[]⟩
    for initializer in plan function isEnumInitializer trigger do
      words := (words.push index).push initializer
  return ⟨true, words⟩

end ParserProofs.Runtime.EnumLazyInitTriggers
