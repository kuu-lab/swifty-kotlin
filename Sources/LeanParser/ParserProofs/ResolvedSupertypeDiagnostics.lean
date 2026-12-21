set_option warningAsError true

namespace ParserProofs.ResolvedSupertypeDiagnostics

def enumDeclaration : Nat := 0
def interfaceDeclaration : Nat := 1

def classSupertype : Nat := 0
def interfaceSupertype : Nat := 1
def objectSupertype : Nat := 2
def enumSupertype : Nat := 3
def otherSupertype : Nat := 4

def noDiagnostic : Nat := 0
def enumExtendsClass : Nat := 1
def interfaceExtendsClass : Nat := 2

def rowWidth : Nat := 17

def byteAt (bytes : List UInt8) (index : Nat) : Nat :=
  (bytes.getD index 0).toNat

def readUInt64 (bytes : List UInt8) (start : Nat) : Nat :=
  (List.range 8).foldl (fun value offset =>
    value + byteAt bytes (start + offset) * 256 ^ offset) 0

def supertypeAt (bytes : List UInt8) (row : Nat) : Nat :=
  byteAt bytes (row * rowWidth)

def rangeStartAt (bytes : List UInt8) (row : Nat) : Nat :=
  readUInt64 bytes (row * rowWidth + 1)

def rangeEndAt (bytes : List UInt8) (row : Nat) : Nat :=
  readUInt64 bytes (row * rowWidth + 9)

def diagnosticFor (declaration supertype : Nat) : Nat :=
  if declaration == enumDeclaration && (supertype == classSupertype || supertype == enumSupertype) then
    enumExtendsClass
  else if declaration == interfaceDeclaration &&
      (supertype == classSupertype || supertype == objectSupertype || supertype == enumSupertype) then
    interfaceExtendsClass
  else
    noDiagnostic

def rowsWellFormed (bytes : List UInt8) (count row : Nat) : Bool :=
  if row >= count then true
  else
    let supertype := supertypeAt bytes row
    let rangeStart := rangeStartAt bytes row
    let rangeEnd := rangeEndAt bytes row
    supertype <= otherSupertype && rangeStart <= rangeEnd && rowsWellFormed bytes count (row + 1)
termination_by count - row

def wellFormed (bytes : List UInt8) (declaration count : Nat) : Bool :=
  declaration <= interfaceDeclaration &&
    bytes.length == count * rowWidth && rowsWellFormed bytes count 0

def chooseStep (bytes : List UInt8) (declaration row : Nat) (out : List Nat) : List Nat :=
  let supertype := supertypeAt bytes row
  let diagnostic := diagnosticFor declaration supertype
  if diagnostic == noDiagnostic then out
  else out ++ [row, diagnostic, rangeStartAt bytes row, rangeEndAt bytes row]

def chooseLoop (bytes : List UInt8) (declaration count row : Nat) (out : List Nat) : List Nat :=
  if row >= count then out
  else chooseLoop bytes declaration count (row + 1) (chooseStep bytes declaration row out)
termination_by count - row

def choose (bytes : List UInt8) (declaration count : Nat) : List Nat :=
  if wellFormed bytes declaration count then chooseLoop bytes declaration count 0 [] else []

theorem enum_classes_reject_only_class_and_enum_supertypes_instance :
    choose [0, 5, 0, 0, 0, 0, 0, 0, 0, 10, 0, 0, 0, 0, 0, 0, 0,
            1, 20, 0, 0, 0, 0, 0, 0, 0, 25, 0, 0, 0, 0, 0, 0, 0,
            3, 30, 0, 0, 0, 0, 0, 0, 0, 35, 0, 0, 0, 0, 0, 0, 0,
            2, 40, 0, 0, 0, 0, 0, 0, 0, 45, 0, 0, 0, 0, 0, 0, 0]
      enumDeclaration 4 = [0, enumExtendsClass, 5, 10, 2, enumExtendsClass, 30, 35] := by
  decide +kernel

theorem interfaces_reject_class_object_and_enum_supertypes_in_source_order_instance :
    choose [0, 4, 0, 0, 0, 0, 0, 0, 0, 8, 0, 0, 0, 0, 0, 0, 0,
            1, 10, 0, 0, 0, 0, 0, 0, 0, 14, 0, 0, 0, 0, 0, 0, 0,
            2, 20, 0, 0, 0, 0, 0, 0, 0, 24, 0, 0, 0, 0, 0, 0, 0,
            3, 30, 0, 0, 0, 0, 0, 0, 0, 34, 0, 0, 0, 0, 0, 0, 0,
            4, 40, 0, 0, 0, 0, 0, 0, 0, 44, 0, 0, 0, 0, 0, 0, 0]
      interfaceDeclaration 5 =
        [0, interfaceExtendsClass, 4, 8, 2, interfaceExtendsClass, 20, 24,
         3, interfaceExtendsClass, 30, 34] := by
  decide +kernel

theorem unresolved_supertypes_and_invalid_ranges_do_not_create_diagnostics_instance :
    choose [4, 4, 0, 0, 0, 0, 0, 0, 0, 8, 0, 0, 0, 0, 0, 0, 0]
      interfaceDeclaration 1 = [] ∧
    wellFormed [0, 9, 0, 0, 0, 0, 0, 0, 0, 8, 0, 0, 0, 0, 0, 0, 0]
      interfaceDeclaration 1 = false := by
  decide +kernel

end ParserProofs.ResolvedSupertypeDiagnostics
