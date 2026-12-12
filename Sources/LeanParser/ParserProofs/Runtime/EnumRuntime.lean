import ParserProofs.Enum
import ParserProofs.Runtime.LeanBatch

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

def packBytesLoop (bytes : List UInt8) (offset : Nat) (acc : Array UInt64) : Nat → Array UInt64
  | 0 => acc
  | fuel + 1 =>
    if offset < bytes.length then
      let chunk := (bytes.drop offset).take 8
      packBytesLoop bytes (offset + 8) (acc.push (packChunk chunk)) fuel
    else
      acc

def packBytes (bytes : List UInt8) : Array UInt64 :=
  packBytesLoop bytes 0 #[] (bytes.length / 8 + 1)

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
  isProperty : UInt8
  hasEntriesName : UInt8
  isSynthetic : UInt8

structure Result where
  eligible : UInt8

-- @describe scalar ParserProofs.Runtime.EnumEntriesRewrite.run
def run (input : Input) : Result :=
  ⟨if input.isProperty != 0 && input.hasEntriesName != 0 && input.isSynthetic != 0
    then 1 else 0⟩

theorem eligible_iff (input : Input) :
    (run input).eligible = 1 ↔
      input.isProperty ≠ 0 ∧ input.hasEntriesName ≠ 0 ∧ input.isSynthetic ≠ 0 := by
  simp [run, Bool.and_eq_true, and_assoc]

theorem user_declared_is_preserved (input : Input) (userDeclared : input.isSynthetic = 0) :
    (run input).eligible = 0 := by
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
open ParserProofs.Runtime.LeanBatch

private def optionalSymbol (value : UInt64) : Option UInt64 :=
  if value == UInt64.ofNat (2 ^ 64 - 1) then none else some value

-- Input: function symbol, enum initializer flag, then (index, kind, enum, companion, block) rows.
-- Output: (index, initializer symbol) pairs, ordered by instruction and call order.
@[export kswiftk_lean_enum_lazy_init_triggers_compute]
def compute (context inputCount : USize) : IO Unit := do
  if inputCount < 2 || (inputCount - 2) % 5 != 0 then
    throw (IO.userError "Invalid enum lazy initializer input")
  let function ← read context 0
  let isEnumInitializer ← read context 1
  for row in [:((inputCount.toNat - 2) / 5)] do
    let offset := USize.ofNat (2 + 5 * row)
    let index ← read context offset
    let kind ← read context (offset + 1)
    let enumInit := optionalSymbol (← read context (offset + 2))
    let trigger ← match kind with
      | 0 =>
        let companionInit := optionalSymbol (← read context (offset + 3))
        let blockInit := optionalSymbol (← read context (offset + 4))
        pure (.entry enumInit companionInit blockInit)
      | 1 => pure (.companionCall enumInit)
      | _ => throw (IO.userError "Invalid enum lazy initializer trigger")
    for initializer in plan function (isEnumInitializer != 0) trigger do
      append context index
      append context initializer

end ParserProofs.Runtime.EnumLazyInitTriggers
