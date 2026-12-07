import Std.Data.HashSet

set_option warningAsError true

namespace ParserProofs.BundledStdlibPackageSelection

abbrev NameId := UInt64
abbrev NamePath := List NameId

structure CandidateFact where
  hasSymbol : Bool
  package : NamePath
  deriving Repr, DecidableEq

structure ImportFact where
  path : NamePath
  receiverMatches : Bool
  deriving Repr, DecidableEq

structure PlanInput where
  sourcePackage : NamePath
  candidates : List CandidateFact
  imports : List ImportFact
  deriving Repr, DecidableEq

inductive Selection where
  | none
  | sourcePackage
  | directImport (index : Nat)
  | parentImport (index : Nat)
  deriving Repr, DecidableEq

def candidatePackage (candidate : CandidateFact) : Option NamePath :=
  if candidate.hasSymbol && candidate.package.length > 0 then
    some candidate.package
  else
    none

def validPackages (candidates : List CandidateFact) : List NamePath :=
  candidates.filterMap candidatePackage

private def selectImportWithSet (packages : Std.HashSet NamePath) : List ImportFact → Nat → Selection
  | [], _ => .none
  | fact :: rest, index =>
    if packages.contains fact.path then
      .directImport index
    else
      let parentPackage := fact.path.dropLast
      if fact.path.length > 1 && packages.contains parentPackage && fact.receiverMatches then
        .parentImport index
      else
        selectImportWithSet packages rest (index + 1)

def selectImport (packages : List NamePath) (imports : List ImportFact) (index : Nat) : Selection :=
  selectImportWithSet (Std.HashSet.ofList packages) imports index

def choose (input : PlanInput) : Selection :=
  let packages := validPackages input.candidates
  if packages.isEmpty then
    .none
  else
    let packageSet := Std.HashSet.ofList packages
    if packageSet.contains input.sourcePackage then
      .sourcePackage
    else
      selectImportWithSet packageSet input.imports 0

private def pkgA : NamePath := [1, 10]
private def pkgB : NamePath := [2, 20]
private def aliasInA : NamePath := [1, 10, 100]
private def aliasInB : NamePath := [2, 20, 100]

theorem empty_candidates_have_no_selection :
    choose {
      sourcePackage := pkgA
      candidates := []
      imports := [{ path := pkgA, receiverMatches := true }]
    } = .none := by
  native_decide

theorem missing_symbols_and_empty_packages_are_invalid :
    choose {
      sourcePackage := pkgA
      candidates := [
        { hasSymbol := false, package := pkgA },
        { hasSymbol := true, package := [] }
      ]
      imports := [{ path := pkgA, receiverMatches := true }]
    } = .none := by
  native_decide

theorem current_package_wins_before_imports :
    choose {
      sourcePackage := pkgA
      candidates := [
        { hasSymbol := true, package := pkgB },
        { hasSymbol := true, package := pkgA }
      ]
      imports := [
        { path := pkgB, receiverMatches := false },
        { path := aliasInB, receiverMatches := true }
      ]
    } = .sourcePackage := by
  native_decide

theorem direct_import_wins_before_receiver_parent_for_same_import :
    choose {
      sourcePackage := [9]
      candidates := [
        { hasSymbol := true, package := pkgA },
        { hasSymbol := true, package := aliasInA }
      ]
      imports := [{ path := aliasInA, receiverMatches := true }]
    } = .directImport 0 := by
  native_decide

theorem imports_are_inspected_in_source_order :
    choose {
      sourcePackage := [9]
      candidates := [
        { hasSymbol := true, package := pkgA },
        { hasSymbol := true, package := pkgB }
      ]
      imports := [
        { path := aliasInA, receiverMatches := true },
        { path := pkgB, receiverMatches := false }
      ]
    } = .parentImport 0 := by
  native_decide

theorem direct_import_in_source_order_wins :
    choose {
      sourcePackage := [9]
      candidates := [
        { hasSymbol := true, package := pkgA },
        { hasSymbol := true, package := pkgB }
      ]
      imports := [
        { path := pkgB, receiverMatches := false },
        { path := aliasInA, receiverMatches := true }
      ]
    } = .directImport 0 := by
  native_decide

theorem receiver_alias_match_selects_parent_package :
    choose {
      sourcePackage := [9]
      candidates := [{ hasSymbol := true, package := pkgA }]
      imports := [{ path := aliasInA, receiverMatches := true }]
    } = .parentImport 0 := by
  native_decide

theorem receiver_alias_mismatch_continues_to_later_imports :
    choose {
      sourcePackage := [9]
      candidates := [
        { hasSymbol := true, package := pkgA },
        { hasSymbol := true, package := pkgB }
      ]
      imports := [
        { path := aliasInA, receiverMatches := false },
        { path := aliasInB, receiverMatches := true }
      ]
    } = .parentImport 1 := by
  native_decide

theorem receiver_alias_mismatch_alone_has_no_selection :
    choose {
      sourcePackage := [9]
      candidates := [{ hasSymbol := true, package := pkgA }]
      imports := [{ path := aliasInA, receiverMatches := false }]
    } = .none := by
  native_decide

theorem unrelated_imports_have_no_selection :
    choose {
      sourcePackage := [9]
      candidates := [{ hasSymbol := true, package := pkgA }]
      imports := [
        { path := [7], receiverMatches := true },
        { path := [7, 8], receiverMatches := true }
      ]
    } = .none := by
  native_decide

end ParserProofs.BundledStdlibPackageSelection
