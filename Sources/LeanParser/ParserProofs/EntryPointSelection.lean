set_option warningAsError true

namespace ParserProofs.EntryPointSelection

structure Candidate where
  isScript : Bool
  hasBinding : Bool
  hasKirBody : Bool
  name : List UInt8
  fqName : List UInt8
  deriving Repr, DecidableEq

def asciiBytes (text : String) : List UInt8 := text.toUTF8.data.toList

def uint16 (lo hi : UInt8) : Nat := lo.toNat + hi.toNat * 256

def parseCandidate (bytes : List UInt8) : Option (Candidate × List UInt8) :=
  match bytes with
  | flags :: nameLo :: nameHi :: rest =>
    let nameLength := uint16 nameLo nameHi
    let name := rest.take nameLength
    let afterName := rest.drop nameLength
    match afterName with
    | fqLo :: fqHi :: rest2 =>
      let fqLength := uint16 fqLo fqHi
      let fqName := rest2.take fqLength
      some ({
        isScript := flags.toNat % 2 == 1
        hasBinding := (flags.toNat / 2) % 2 == 1
        hasKirBody := (flags.toNat / 4) % 2 == 1
        name := name
        fqName := fqName
      }, rest2.drop fqLength)
    | _ => none
  | _ => none

def parseCandidates (bytes : List UInt8) : Nat → List Candidate
  | 0 => []
  | count + 1 =>
    match parseCandidate bytes with
    | some (candidate, rest) => candidate :: parseCandidates rest count
    | none => []

def eligible (candidate : Candidate) : Bool :=
  candidate.hasBinding && candidate.hasKirBody

def firstWhere (predicate : Candidate → Bool) : List Candidate → Nat → Option Nat
  | [], _ => none
  | candidate :: rest, index =>
    if predicate candidate then some index else firstWhere predicate rest (index + 1)

def choose (candidates : List Candidate) (explicit : Option (List UInt8)) : Option Nat :=
  match explicit with
  | some fqName =>
    firstWhere (fun candidate => eligible candidate && candidate.fqName == fqName) candidates 0
  | none =>
    match firstWhere (fun candidate => eligible candidate && candidate.isScript) candidates 0 with
    | some index => some index
    | none => firstWhere (fun candidate => eligible candidate && candidate.name == asciiBytes "main") candidates 0

theorem script_wins_over_main_instance :
    choose [
      ⟨false, true, true, asciiBytes "main", asciiBytes "pkg.main"⟩,
      ⟨true, true, true, asciiBytes "script", asciiBytes "pkg.Script"⟩
    ] none = some 1 := by
  native_decide

theorem first_main_in_file_order_wins_instance :
    choose [
      ⟨false, true, true, asciiBytes "main", asciiBytes "pkg.first"⟩,
      ⟨false, true, true, asciiBytes "main", asciiBytes "pkg.second"⟩
    ] none = some 0 := by
  native_decide

theorem explicit_exact_name_selects_only_match_instance :
    choose [
      ⟨false, true, true, asciiBytes "main", asciiBytes "pkg.main"⟩,
      ⟨false, true, true, asciiBytes "launch", asciiBytes "pkg.launch"⟩
    ] (some (asciiBytes "pkg.launch")) = some 1 := by
  native_decide

theorem explicit_missing_does_not_fall_back_instance :
    choose [⟨false, true, true, asciiBytes "main", asciiBytes "pkg.main"⟩]
      (some (asciiBytes "pkg.missing")) = none := by
  native_decide

theorem candidate_without_kir_body_is_skipped_instance :
    choose [
      ⟨false, true, false, asciiBytes "main", asciiBytes "pkg.main"⟩,
      ⟨false, true, true, asciiBytes "main", asciiBytes "pkg.second"⟩
    ] none = some 1 := by
  native_decide

end ParserProofs.EntryPointSelection
