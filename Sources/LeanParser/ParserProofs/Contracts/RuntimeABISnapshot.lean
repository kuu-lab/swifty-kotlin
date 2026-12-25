import Lean.Data.Json
import Std.Data.HashSet.Basic

set_option warningAsError true

namespace ParserProofs.Contracts.RuntimeABISnapshot

open Lean

inductive TargetLayout where
  | pointer32 | pointer64
  deriving BEq, DecidableEq, Repr

def TargetLayout.bitWidth : TargetLayout → Nat
  | .pointer32 => 32
  | .pointer64 => 64

instance : FromJson TargetLayout where
  fromJson? json := do
    match ← json.getNat? with
    | 32 => pure .pointer32
    | 64 => pure .pointer64
    | _ => throw "unsupported pointer width"

inductive CType where
  | void | noreturn | int32 | uint32 | int64 | uint64 | intptr | float | double
  | opaquePointer | nullableOpaquePointer | constUInt8Pointer | nullableConstUInt8Pointer
  | nullableUInt8Pointer | constTypeInfoPointer | nullableRawPointerPointer
  | constRawPointer | nullableConstRawPointer | nullableIntptrPointer
  deriving BEq, DecidableEq, Repr

def CType.spelling : CType → String
  | .void => "void"
  | .noreturn => "_Noreturn void"
  | .int32 => "int32_t"
  | .uint32 => "uint32_t"
  | .int64 => "int64_t"
  | .uint64 => "uint64_t"
  | .intptr => "intptr_t"
  | .float => "float"
  | .double => "double"
  | .opaquePointer => "void *"
  | .nullableOpaquePointer => "void * _Nullable"
  | .constUInt8Pointer => "const uint8_t *"
  | .nullableConstUInt8Pointer => "const uint8_t * _Nullable"
  | .nullableUInt8Pointer => "uint8_t * _Nullable"
  | .constTypeInfoPointer => "const KTypeInfo *"
  | .nullableRawPointerPointer => "void ** _Nullable"
  | .constRawPointer => "const void *"
  | .nullableConstRawPointer => "const void * _Nullable"
  | .nullableIntptrPointer => "intptr_t * _Nullable"

instance : ToJson CType where
  toJson type := toJson type.spelling

instance : FromJson CType where
  fromJson? json := do
    let spelling ← json.getStr?
    let types := #[
      CType.void, .noreturn, .int32, .uint32, .int64, .uint64, .intptr, .float, .double,
      .opaquePointer, .nullableOpaquePointer, .constUInt8Pointer, .nullableConstUInt8Pointer,
      .nullableUInt8Pointer, .constTypeInfoPointer, .nullableRawPointerPointer,
      .constRawPointer, .nullableConstRawPointer, .nullableIntptrPointer
    ]
    match types.find? (fun type => type.spelling == spelling) with
    | some type => pure type
    | none => throw s!"unknown Runtime ABI type: {spelling}"

structure Parameter where
  name : String
  type : CType
  deriving FromJson, ToJson, BEq, Repr

structure Declaration where
  name : String
  parameters : Array Parameter
  returnType : CType
  «section» : String
  isThrowing : Bool
  returnsRawBoolean : Bool
  deriving FromJson, ToJson, BEq, Repr

inductive LLVMKind where
  | void | integer | float | double | pointer
  deriving ToJson, BEq, Repr

structure LLVMType where
  kind : LLVMKind
  bitWidth : Nat
  nullablePointer : Bool := false
  deriving ToJson, BEq, Repr

def CType.llvmType (layout : TargetLayout) : CType → LLVMType
  | .void | .noreturn => ⟨.void, 0, false⟩
  | .int32 | .uint32 => ⟨.integer, 32, false⟩
  | .int64 | .uint64 => ⟨.integer, 64, false⟩
  | .intptr => ⟨.integer, layout.bitWidth, false⟩
  | .float => ⟨.float, 32, false⟩
  | .double => ⟨.double, 64, false⟩
  | .opaquePointer | .constUInt8Pointer | .constTypeInfoPointer | .constRawPointer =>
      ⟨.pointer, layout.bitWidth, false⟩
  | .nullableOpaquePointer | .nullableConstUInt8Pointer | .nullableUInt8Pointer |
    .nullableRawPointerPointer | .nullableConstRawPointer | .nullableIntptrPointer =>
      ⟨.pointer, layout.bitWidth, true⟩

inductive Role where
  | receiver | value | output | thrown
  deriving ToJson, BEq, Repr

structure LLVMParameter where
  name : String
  role : Role
  type : LLVMType
  deriving ToJson, BEq, Repr

structure CallType where
  returnType : LLVMType
  parameters : Array LLVMParameter
  deriving ToJson, BEq, Repr

def parameterRole (name : String) (isReceiver : Bool) : Role :=
  match name with
  | "outThrown" => .thrown
  | "outLength" | "outByteCount" | "outHash" | "outValue" => .output
  | _ => if isReceiver then .receiver else .value

def validParameter (parameter : Parameter) (type : LLVMType)
    (role : Role) (isReceiver isLast : Bool) : Bool :=
  match role with
  | .thrown => decide (parameter.type = .nullableIntptrPointer) && isLast && !isReceiver
  | .output => type.kind == .pointer && !isReceiver
  | .receiver | .value => type.kind != .void

def Declaration.validateParameters (declaration : Declaration) (layout : TargetLayout)
    (receiverParameterCount : Nat) : Except String Unit := do
  let mut names : Std.HashSet String := {}
  for (parameter, index) in declaration.parameters.zipIdx do
    if parameter.name.isEmpty then
      throw s!"empty Runtime ABI parameter name: {declaration.name}"
    if names.contains parameter.name then
      throw s!"duplicate Runtime ABI parameter: {declaration.name}.{parameter.name}"
    names := names.insert parameter.name
    let type := parameter.type.llvmType layout
    let isReceiver := index < receiverParameterCount
    let role := parameterRole parameter.name isReceiver
    if !validParameter parameter type role isReceiver (index + 1 == declaration.parameters.size) then
      throw s!"invalid parameter {declaration.name}.{parameter.name}"

def Declaration.callType (declaration : Declaration) (layout : TargetLayout)
    (receiverParameterCount : Nat) : Except String CallType := do
  if receiverParameterCount > declaration.parameters.size then
    throw "receiver slots exceed parameter count"
  declaration.validateParameters layout receiverParameterCount
  pure {
    returnType := declaration.returnType.llvmType layout
    parameters := declaration.parameters.mapIdx fun index parameter => {
      name := parameter.name
      role := parameterRole parameter.name (index < receiverParameterCount)
      type := parameter.type.llvmType layout
    }
  }

structure Snapshot where
  schemaVersion : Nat
  specVersion : String
  targetLayout : TargetLayout
  declarations : Array Declaration
  deriving FromJson, Repr

instance : ToJson Snapshot where
  toJson snapshot := Json.mkObj [
    ("schemaVersion", toJson snapshot.schemaVersion),
    ("specVersion", toJson snapshot.specVersion),
    ("targetLayout", toJson snapshot.targetLayout.bitWidth),
    ("declarations", toJson snapshot.declarations)
  ]

def schemaVersion : Nat := 1

def readCurrent (json : Json) (expectedSpecVersion : String) (layout : TargetLayout) :
    Except String Snapshot := do
  if (← json.getObjValAs? Nat "schemaVersion") != schemaVersion then
    throw "unsupported Runtime ABI schema version"
  if (← json.getObjValAs? String "specVersion") != expectedSpecVersion then
    throw "Runtime ABI spec version mismatch"
  let snapshot : Snapshot ← fromJson? json
  if snapshot.targetLayout != layout then
    throw "Runtime ABI target layout mismatch"
  if snapshot.declarations.isEmpty then
    throw "empty Runtime ABI snapshot"
  let mut symbols : Std.HashSet String := {}
  for declaration in snapshot.declarations do
    if symbols.contains declaration.name then
      throw s!"duplicate Runtime ABI symbol: {declaration.name}"
    symbols := symbols.insert declaration.name
    declaration.validateParameters layout 0
  pure snapshot

theorem intptr_width (layout : TargetLayout) :
    (CType.intptr.llvmType layout).bitWidth = layout.bitWidth := rfl

theorem fixed_integer_width (layout : TargetLayout) :
    (CType.int32.llvmType layout).bitWidth = 32 ∧
    (CType.int64.llvmType layout).bitWidth = 64 := ⟨rfl, rfl⟩

theorem nullable_pointer_width (layout : TargetLayout) :
    CType.nullableIntptrPointer.llvmType layout = ⟨.pointer, layout.bitWidth, true⟩ := rfl

theorem thrown_role_is_distinct (isReceiver : Bool) :
    parameterRole "outThrown" isReceiver = .thrown := rfl

theorem accepted_thrown_is_final_nullable_intptr_pointer
    (parameter : Parameter) (type : LLVMType) (isReceiver isLast : Bool)
    (accepted : validParameter parameter type .thrown isReceiver isLast = true) :
    parameter.type = .nullableIntptrPointer ∧ isLast = true ∧ isReceiver = false := by
  simpa [validParameter, Bool.and_eq_true, and_assoc] using accepted

theorem accepted_parameter_order (declaration : Declaration) (layout : TargetLayout)
    (receiverParameterCount : Nat) (call : CallType)
    (accepted : declaration.callType layout receiverParameterCount = .ok call) :
    call.parameters.size = declaration.parameters.size ∧
    ∀ index : Nat, (call.parameters[index]?).map LLVMParameter.name =
      (declaration.parameters[index]?).map Parameter.name := by
  unfold Declaration.callType at accepted
  split at accepted
  · change Except.error _ = Except.ok call at accepted
    contradiction
  · cases validated : declaration.validateParameters layout receiverParameterCount with
    | error reason =>
      rw [validated] at accepted
      change Except.error _ = Except.ok call at accepted
      contradiction
    | ok result =>
      rw [validated] at accepted
      change Except.ok _ = Except.ok call at accepted
      cases accepted
      simp [Array.getElem?_mapIdx, Option.map_map, Function.comp_def]

end ParserProofs.Contracts.RuntimeABISnapshot
