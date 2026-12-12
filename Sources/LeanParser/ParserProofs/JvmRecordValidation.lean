set_option warningAsError true

namespace ParserProofs.JvmRecordValidation

def headerWidth : Nat := 5
def paramWidth : Nat := 2
def superWidth : Nat := 3

def byteAt (bytes : List UInt8) (index : Nat) : Nat :=
  (bytes.getD index 0).toNat

def flagAt (bytes : List UInt8) (index : Nat) : Bool :=
  byteAt bytes index != 0

def diagTargetTooOld : Nat := 0
def diagLocalClass : Nat := 1
def diagInvalidShape : Nat := 2
def diagNotRecordClass : Nat := 3
def diagNoConstructorParams : Nat := 4
def diagMutableConstructorProperty : Nat := 5
def diagNonFinalVararg : Nat := 6
def diagDelegatedInterface : Nat := 7
def diagClassSupertype : Nat := 8
def diagAdditionalField : Nat := 9

def appendDiag (acc : List Nat) (kind target : Nat) : List Nat :=
  acc ++ [kind, target]

def validInputLength (bytes : List UInt8) (paramCount superCount propertyCount : Nat) : Bool :=
  bytes.length == headerWidth + paramCount * paramWidth + superCount * superWidth + propertyCount

def paramOffset (index : Nat) : Nat := headerWidth + index * paramWidth

def superOffset (paramCount index : Nat) : Nat :=
  headerWidth + paramCount * paramWidth + index * superWidth

def propertyOffset (paramCount superCount index : Nat) : Nat :=
  headerWidth + paramCount * paramWidth + superCount * superWidth + index

def parameterDiagnostics (bytes : List UInt8) (paramCount : Nat) : List Nat :=
  (List.range paramCount).foldl (fun acc index =>
    let offset := paramOffset index
    let mutable := flagAt bytes offset
    let vararg := flagAt bytes (offset + 1)
    let afterMutable := if mutable then appendDiag acc diagMutableConstructorProperty 0 else acc
    if vararg && index + 1 != paramCount then appendDiag afterMutable diagNonFinalVararg 0 else afterMutable) []

def supertypeDiagnostics (bytes : List UInt8) (paramCount superCount : Nat) : List Nat :=
  (List.range superCount).foldl (fun acc index =>
    let offset := superOffset paramCount index
    if flagAt bytes offset then
      appendDiag acc diagDelegatedInterface index
    else if flagAt bytes (offset + 1) || flagAt bytes (offset + 2) then
      appendDiag acc diagClassSupertype index
    else
      acc) []

def propertyDiagnostics (bytes : List UInt8) (paramCount superCount propertyCount : Nat) : List Nat :=
  (List.range propertyCount).foldl (fun acc index =>
    if flagAt bytes (propertyOffset paramCount superCount index) then
      appendDiag acc diagAdditionalField index
    else
      acc) []

def diagnostics (bytes : List UInt8) (paramCount superCount propertyCount : Nat) : List Nat :=
  if !validInputLength bytes paramCount superCount propertyCount then []
  else if !flagAt bytes 0 then [diagNotRecordClass, 0]
  else if flagAt bytes 1 then [diagTargetTooOld, 0]
  else if flagAt bytes 2 then [diagLocalClass, 0]
  else if flagAt bytes 3 then [diagInvalidShape, 0]
  else if !flagAt bytes 4 then [diagNotRecordClass, 0]
  else
    let initial := if paramCount == 0 then [diagNoConstructorParams, 0] else []
    initial ++ parameterDiagnostics bytes paramCount ++
      supertypeDiagnostics bytes paramCount superCount ++
      propertyDiagnostics bytes paramCount superCount propertyCount

theorem early_exit_diagnostics_instance :
    diagnostics [1,1,0,0,1] 0 0 0 = [diagTargetTooOld, 0] ∧
    diagnostics [1,0,1,0,1] 0 0 0 = [diagLocalClass, 0] ∧
    diagnostics [1,0,0,1,1] 0 0 0 = [diagInvalidShape, 0] ∧
    diagnostics [1,0,0,0,0] 0 0 0 = [diagNotRecordClass, 0] ∧
    diagnostics [0,0,0,0,0] 0 0 0 = [diagNotRecordClass, 0] := by native_decide

theorem constructor_diagnostic_order_and_vararg_position_instance :
    diagnostics [1,0,0,0,1, 1,1, 0,1, 1,0] 3 0 0 =
      [diagMutableConstructorProperty, 0, diagNonFinalVararg, 0,
       diagNonFinalVararg, 0, diagMutableConstructorProperty, 0] := by native_decide

theorem post_gate_order_is_parameters_then_supertypes_then_properties_instance :
    diagnostics [1,0,0,0,1, 1,0, 1,0,0, 0,1,0, 0,0,1, 1, 1] 1 3 2 =
      [diagMutableConstructorProperty, 0,
       diagDelegatedInterface, 0,
       diagClassSupertype, 1,
       diagClassSupertype, 2,
       diagAdditionalField, 0,
       diagAdditionalField, 1] := by native_decide

theorem malformed_input_has_no_plan_instance :
    diagnostics [1,0,0,0,1] 1 0 0 = [] := by native_decide

end ParserProofs.JvmRecordValidation
