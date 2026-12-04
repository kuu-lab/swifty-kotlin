import ParserProofs.FlatStringArgument

namespace ParserProofs.RuntimeFactorySignature

inductive AbiKind where
  | other | intptr | nullableConstUInt8Pointer
  deriving BEq

structure AbiParameter where
  kind : AbiKind
  name : String

private def FlatStringField.abiName (field : FlatStringField) (namePrefix : Option String) : String :=
  match namePrefix, field with
  | none, .data => "data"
  | none, .length => "length"
  | none, .byteCount => "byteCount"
  | none, .hash => "hash"
  | some p, .data => p ++ "Data"
  | some p, .length => p ++ "Length"
  | some p, .byteCount => p ++ "ByteCount"
  | some p, .hash => p ++ "Hash"

private def flatStringGroup (parameters : List AbiParameter) : Bool :=
  match parameters with
  | [] => false
  | data :: _ =>
    let namePrefix := (data.name.dropSuffix? "Data").map Substring.toString
    parameters.length == flatStringFields.length &&
      (flatStringFields.zip parameters).all fun (field, parameter) =>
        let kind := if field == .data then AbiKind.nullableConstUInt8Pointer else .intptr
        parameter.kind == kind && parameter.name == FlatStringField.abiName field namePrefix

def matchesSignature : List Bool → List AbiParameter → Bool
  | [], abi => abi.isEmpty
  | true :: logical, first :: second :: abi =>
    first.kind == .intptr && second.kind == .intptr && matchesSignature logical abi
  | false :: logical, first :: abi =>
    let (group, rest) := (first :: abi).splitAt flatStringFields.length
    if flatStringGroup group then matchesSignature logical rest else matchesSignature logical abi
  | _, _ => false

theorem matchesSignature_empty_signature (abi : List AbiParameter) :
    matchesSignature [] abi = true ↔ abi = [] := by
  cases abi <;> simp [matchesSignature]

theorem matchesSignature_missing_abi (isFunction : Bool) (logical : List Bool) :
    matchesSignature (isFunction :: logical) [] = false := by
  cases isFunction <;> rfl

theorem matchesSignature_function_pair (logical : List Bool) (abi : List AbiParameter)
    (firstName secondName : String) :
    matchesSignature (true :: logical) (⟨.intptr, firstName⟩ :: ⟨.intptr, secondName⟩ :: abi) =
      matchesSignature logical abi := rfl

end ParserProofs.RuntimeFactorySignature
