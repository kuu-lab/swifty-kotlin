import Std.Data.HashSet.Lemmas

namespace ParserProofs.WasmExportSelection

abbrev Name := List UInt64

structure FunctionExport where
  position : Nat
  name : Name

private def isExportToken (token : UInt64) : Bool :=
  if token < 128 then
    let character := Char.ofNat token.toNat
    character.isAlphanum || character == '_' || character == '$'
  else
    true

def sanitize (name : Name) : Name :=
  name.map fun token => if isExportToken token then token else '_'.toNat.toUInt64

inductive EntryKind where
  | none
  | js
  | wasi

def entryKind (isWasi hasEntry : Bool) : EntryKind :=
  if hasEntry then if isWasi then .wasi else .js else .none

private def asciiName (characters : List Char) : Name :=
  characters.map fun c => c.toNat.toUInt64

def EntryKind.name : EntryKind → Option Name
  | .none => Option.none
  | .js => some (asciiName ['m', 'a', 'i', 'n'])
  | .wasi => some (asciiName ['_', 's', 't', 'a', 'r', 't'])

def memoryName : Name := asciiName ['m', 'e', 'm', 'o', 'r', 'y']

def reserved (entry : EntryKind) : Std.HashSet Name :=
  let names := (∅ : Std.HashSet Name).insert memoryName
  match entry.name with
  | some name => names.insert name
  | none => names

def select (seen : Std.HashSet Name) : List FunctionExport → List FunctionExport
  | [] => []
  | candidate :: rest =>
    let name := sanitize candidate.name
    if name = [] ∨ name ∈ seen then select seen rest
    else { candidate with name } :: select (seen.insert name) rest

private def selectInto (seen : Std.HashSet Name) (prior : List FunctionExport) :
    List FunctionExport → List FunctionExport
  | [] => prior.reverse
  | candidate :: rest =>
    let name := sanitize candidate.name
    if name = [] ∨ name ∈ seen then selectInto seen prior rest
    else selectInto (seen.insert name) ({ candidate with name } :: prior) rest

private def selectTR (seen : Std.HashSet Name) (candidates : List FunctionExport) :
    List FunctionExport :=
  selectInto seen [] candidates

private theorem selectInto_eq (seen : Std.HashSet Name) (prior candidates : List FunctionExport) :
    selectInto seen prior candidates = prior.reverse ++ select seen candidates := by
  induction candidates generalizing seen prior with
  | nil => simp [selectInto, select]
  | cons candidate rest ih =>
    by_cases blocked : sanitize candidate.name = [] ∨ sanitize candidate.name ∈ seen <;>
      simp [select, selectInto, blocked, ih, List.append_assoc]

@[csimp] private theorem select_eq_selectTR : @select = @selectTR := by
  funext seen candidates
  simpa [selectTR] using (selectInto_eq seen [] candidates).symm

theorem selectedNames (seen : Std.HashSet Name) (candidates : List FunctionExport) :
    ((select seen candidates).map FunctionExport.name).Nodup ∧
    ∀ name ∈ (select seen candidates).map FunctionExport.name, name ≠ [] ∧ name ∉ seen := by
  induction candidates generalizing seen with
  | nil => simp [select]
  | cons candidate rest ih =>
    let name := sanitize candidate.name
    by_cases fresh : sanitize candidate.name = [] ∨ sanitize candidate.name ∈ seen
    · simpa only [select, ite_eq_left fresh] using ih seen
    · simp only [select, ite_eq_right fresh]
      obtain ⟨unique, allowed⟩ := ih (seen.insert name)
      have unseen : name ∉ seen := fun found => fresh (Or.inr found)
      have nonempty : name ≠ [] := fun empty => fresh (Or.inl empty)
      change (name :: (select (seen.insert name) rest).map FunctionExport.name).Nodup ∧
        ∀ n ∈ name :: (select (seen.insert name) rest).map FunctionExport.name, n ≠ [] ∧ n ∉ seen
      refine ⟨List.nodup_cons.mpr ⟨?_, unique⟩, ?_⟩
      · intro present
        exact (allowed name present).2 Std.HashSet.mem_insert_self
      · intro n present
        rcases List.mem_cons.mp present with equal | tail
        · subst n
          exact ⟨nonempty, unseen⟩
        · obtain ⟨nonempty, excluded⟩ := allowed n tail
          exact ⟨nonempty, fun old => excluded (Std.HashSet.mem_insert.mpr (Or.inr old))⟩

theorem reservedNames (entry : EntryKind) (candidates : List FunctionExport) :
    let functions := (select (reserved entry) candidates).map FunctionExport.name
    (functions ++ (entry.name.toList ++ [memoryName])).Nodup := by
  obtain ⟨unique, allowed⟩ := selectedNames (reserved entry) candidates
  change List.Pairwise (· ≠ ·) _
  rw [List.pairwise_append]
  refine ⟨unique, ?_, ?_⟩
  · cases entry <;> decide
  · intro functionName present reservedName reservedPresent equal
    subst reservedName
    apply (allowed functionName present).2
    cases entry <;>
      simp [reserved, EntryKind.name, Std.HashSet.mem_insert] at reservedPresent ⊢ <;>
      first | exact reservedPresent.symm | exact reservedPresent.imp Eq.symm Eq.symm

end ParserProofs.WasmExportSelection
