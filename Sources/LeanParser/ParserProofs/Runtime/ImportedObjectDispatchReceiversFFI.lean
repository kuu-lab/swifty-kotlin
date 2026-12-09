import ParserProofs.ImportedObjectDispatchReceivers

namespace ParserProofs.Runtime.ImportedObjectDispatchReceiversFFI

open ImportedObjectDispatchReceivers

@[extern "kswiftk_lean_imported_object_dispatch_read_word"]
private opaque readWord (context index : USize) : UInt64

@[extern "kswiftk_lean_imported_object_dispatch_query"]
private opaque query (context : USize) (operation : UInt8) (first second : UInt64) : IO UInt64

private def optional (word : UInt64) : Option UInt64 :=
  if word == 0 then none else some word

@[export kswiftk_lean_imported_object_dispatch_resolve]
def resolve (context : USize) (name : UInt64) (importCount candidateCount : USize) : IO UInt64 := do
  let mut imports := #[]
  for i in [:importCount.toNat] do
    let word := fun field => readWord context (USize.ofNat (3 * i + field))
    let decl : Import := ⟨i, word 0 != 0, optional (word 1), optional (word 2)⟩
    if decl.isVisibleAs name then
      imports := imports.push decl
  if imports.isEmpty then
    return 1

  let readOptional := fun operation symbol => optional <$> query context operation symbol 0
  let readFlag := fun operation symbol => (· != 0) <$> query context operation symbol 0
  let lookup : Lookup IO := {
    functionName := readOptional 0
    accessorProperty := readOptional 1
    parent := readOptional 2
    isProperty := readFlag 3
    symbolName := readOptional 4
    extensionOwner := readOptional 5
    isDispatchOwner := readFlag 6
    lookupImport := fun decl => UInt64.toNat <$> query context 7 (UInt64.ofNat decl.index)
      (if decl.wildcard then 0 else 1)
    isJavaMethod := readFlag 8
    companion := fun i => readOptional 9 (UInt64.ofNat i)
    derivedObject := fun i owner => optional <$> query context 10 (UInt64.ofNat i) owner
  }
  for i in [:candidateCount.toNat] do
    let candidate := readWord context (USize.ofNat (3 * importCount.toNat + i))
    if let some owner ← resolveCandidate lookup imports candidate then
      discard <| query context 11 candidate owner
  return 1

end ParserProofs.Runtime.ImportedObjectDispatchReceiversFFI
