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

theorem malformed_input_has_no_plan
    (bytes : List UInt8) (paramCount superCount propertyCount : Nat)
    (hInvalid : validInputLength bytes paramCount superCount propertyCount = false) :
    diagnostics bytes paramCount superCount propertyCount = [] := by
  simp [diagnostics, hInvalid]

theorem early_exit_not_record_class_header
    (bytes : List UInt8) (paramCount superCount propertyCount : Nat)
    (hValid : validInputLength bytes paramCount superCount propertyCount = true)
    (h0 : flagAt bytes 0 = false) :
    diagnostics bytes paramCount superCount propertyCount = [diagNotRecordClass, 0] := by
  simp [diagnostics, hValid, h0]

theorem early_exit_target_too_old
    (bytes : List UInt8) (paramCount superCount propertyCount : Nat)
    (hValid : validInputLength bytes paramCount superCount propertyCount = true)
    (h0 : flagAt bytes 0 = true)
    (h1 : flagAt bytes 1 = true) :
    diagnostics bytes paramCount superCount propertyCount = [diagTargetTooOld, 0] := by
  simp [diagnostics, hValid, h0, h1]

theorem early_exit_local_class
    (bytes : List UInt8) (paramCount superCount propertyCount : Nat)
    (hValid : validInputLength bytes paramCount superCount propertyCount = true)
    (h0 : flagAt bytes 0 = true)
    (h1 : flagAt bytes 1 = false)
    (h2 : flagAt bytes 2 = true) :
    diagnostics bytes paramCount superCount propertyCount = [diagLocalClass, 0] := by
  simp [diagnostics, hValid, h0, h1, h2]

theorem early_exit_invalid_shape
    (bytes : List UInt8) (paramCount superCount propertyCount : Nat)
    (hValid : validInputLength bytes paramCount superCount propertyCount = true)
    (h0 : flagAt bytes 0 = true)
    (h1 : flagAt bytes 1 = false)
    (h2 : flagAt bytes 2 = false)
    (h3 : flagAt bytes 3 = true) :
    diagnostics bytes paramCount superCount propertyCount = [diagInvalidShape, 0] := by
  simp [diagnostics, hValid, h0, h1, h2, h3]

theorem early_exit_not_record_class_tail
    (bytes : List UInt8) (paramCount superCount propertyCount : Nat)
    (hValid : validInputLength bytes paramCount superCount propertyCount = true)
    (h0 : flagAt bytes 0 = true)
    (h1 : flagAt bytes 1 = false)
    (h2 : flagAt bytes 2 = false)
    (h3 : flagAt bytes 3 = false)
    (h4 : flagAt bytes 4 = false) :
    diagnostics bytes paramCount superCount propertyCount = [diagNotRecordClass, 0] := by
  simp [diagnostics, hValid, h0, h1, h2, h3, h4]

theorem post_gate_order_is_parameters_then_supertypes_then_properties
    (bytes : List UInt8) (paramCount superCount propertyCount : Nat)
    (hValid : validInputLength bytes paramCount superCount propertyCount = true)
    (h0 : flagAt bytes 0 = true)
    (h1 : flagAt bytes 1 = false)
    (h2 : flagAt bytes 2 = false)
    (h3 : flagAt bytes 3 = false)
    (h4 : flagAt bytes 4 = true) :
    diagnostics bytes paramCount superCount propertyCount =
      (if paramCount == 0 then [diagNoConstructorParams, 0] else []) ++
        parameterDiagnostics bytes paramCount ++
        supertypeDiagnostics bytes paramCount superCount ++
        propertyDiagnostics bytes paramCount superCount propertyCount := by
  simp [diagnostics, hValid, h0, h1, h2, h3, h4]

private def parameterStep (bytes : List UInt8) (paramCount : Nat) (acc : List Nat) (index : Nat) : List Nat :=
  let offset := paramOffset index
  let mutable := flagAt bytes offset
  let vararg := flagAt bytes (offset + 1)
  let afterMutable := if mutable then appendDiag acc diagMutableConstructorProperty 0 else acc
  if vararg && index + 1 != paramCount then appendDiag afterMutable diagNonFinalVararg 0 else afterMutable

theorem final_parameter_vararg_is_allowed
    (bytes : List UInt8) (n : Nat) (acc : List Nat) :
    parameterStep bytes (n + 1) acc n =
      if flagAt bytes (paramOffset n) then appendDiag acc diagMutableConstructorProperty 0 else acc := by
  simp [parameterStep]

theorem non_final_mutable_vararg_reports_mutable_before_vararg
    (bytes : List UInt8) (paramCount index : Nat) (acc : List Nat)
    (hMutable : flagAt bytes (paramOffset index) = true)
    (hVararg : flagAt bytes (paramOffset index + 1) = true)
    (hNonFinal : index + 1 ≠ paramCount) :
    parameterStep bytes paramCount acc index =
      acc ++ [diagMutableConstructorProperty, 0, diagNonFinalVararg, 0] := by
  simp [parameterStep, appendDiag, hMutable, hVararg, hNonFinal, List.append_assoc]

theorem parameterDiagnostics_step_last (bytes : List UInt8) (n : Nat) :
    parameterDiagnostics bytes (n + 1) =
      parameterStep bytes (n + 1) ((List.range n).foldl (parameterStep bytes (n + 1)) []) n := by
  change (List.range (n + 1)).foldl (parameterStep bytes (n + 1)) [] = _
  rw [List.range_succ, List.foldl_append]
  rfl

end ParserProofs.JvmRecordValidation
