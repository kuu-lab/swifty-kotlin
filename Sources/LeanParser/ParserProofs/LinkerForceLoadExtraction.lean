import Init.Omega

set_option warningAsError true

namespace ParserProofs.LinkerForceLoadExtraction

abbrev FLBytes := List UInt8

def flForceLoadFlag : FLBytes := [45, 102, 111, 114, 99, 101, 95, 108, 111, 97, 100]
def flSlash : UInt8 := 47

def flIsAbsolute (bytes : FLBytes) : Bool :=
  match bytes with
  | first :: _ => first == flSlash
  | [] => false

def flKept : List FLBytes → List FLBytes
  | [] => []
  | arg :: rest =>
    if arg == flForceLoadFlag then
      match rest with
      | [] => [arg]
      | _ :: tail => flKept tail
    else
      arg :: flKept rest

def flPaths? : List FLBytes → Option (List FLBytes)
  | [] => some []
  | arg :: rest =>
    if arg == flForceLoadFlag then
      match rest with
      | [] => none
      | path :: tail =>
        if flIsAbsolute path then
          match flPaths? tail with
          | some paths => some (path :: paths)
          | none => none
        else
          none
    else
      match flPaths? rest with
      | some paths => some paths
      | none => none

theorem flKept_preserves_argument_order (args : List FLBytes) :
    (flKept args).Sublist args := by
  induction args using flKept.induct with
  | case1 => simp [flKept]
  | case2 head hflag =>
      simp [flKept, hflag]
  | case3 head hflag path tail ih =>
      simp [flKept, hflag]
      exact .cons head (.cons path ih)
  | case4 head tail hflag ih =>
      have hfalse : (head == flForceLoadFlag) = false := eq_false_of_ne_true hflag
      rw [flKept.eq_def]
      simp [hfalse]
      exact ih


def flCountFlags : List FLBytes → Nat
  | [] => 0
  | arg :: rest => (if arg == flForceLoadFlag then 1 else 0) + flCountFlags rest

private theorem flAbsolute_ne_flag (path : FLBytes) (absolute : flIsAbsolute path = true) :
    (path == flForceLoadFlag) = false := by
  cases path with
  | nil => simp [flIsAbsolute] at absolute
  | cons first rest =>
      simp [flIsAbsolute] at absolute
      have firstEq : first = flSlash := by simpa using absolute
      cases rest with
      | nil =>
          simp [flForceLoadFlag, firstEq, flSlash]
      | cons second tail =>
          simp [flForceLoadFlag, firstEq, flSlash]

theorem flPaths_count_extracts_each_pair_once (args : List FLBytes) (paths : List FLBytes)
    (extracted : flPaths? args = some paths) :
    paths.length = flCountFlags args := by
  revert paths
  induction args using flPaths?.induct with
  | case1 =>
      intro paths extracted
      simp [flPaths?] at extracted
      subst paths
      simp [flCountFlags]
  | case2 head hflag =>
      intro paths extracted
      simp [flPaths?, hflag] at extracted
  | case3 head hflag path tail absolute tailPaths tailExtracted ih =>
      intro paths extracted
      have pathNotFlag : (path == flForceLoadFlag) = false := flAbsolute_ne_flag path absolute
      simp [flPaths?, hflag, absolute, tailExtracted] at extracted
      subst paths
      have tailCount := ih tailPaths tailExtracted
      simp [flCountFlags, hflag, pathNotFlag, tailCount]
      omega
  | case4 head hflag path tail absolute tailNone ih =>
      intro paths extracted
      simp [flPaths?, hflag, absolute, tailNone] at extracted
  | case5 head hflag path tail notAbsolute =>
      intro paths extracted
      simp [flPaths?, hflag, notAbsolute] at extracted
  | case6 head tail hflag tailPaths tailExtracted ih =>
      intro paths extracted
      have hfalse : (head == flForceLoadFlag) = false := eq_false_of_ne_true hflag
      rw [flPaths?.eq_def] at extracted
      simp [hfalse, tailExtracted] at extracted
      subst paths
      have tailCount := ih tailPaths tailExtracted
      simp [flCountFlags, hfalse, tailCount]
  | case7 head tail hflag tailNone ih =>
      intro paths extracted
      have hfalse : (head == flForceLoadFlag) = false := eq_false_of_ne_true hflag
      rw [flPaths?.eq_def] at extracted
      simp [hfalse, tailNone] at extracted

private def flBytes (text : String) : FLBytes := text.toUTF8.toList

theorem flConsecutive_pairs_are_extracted_once_and_order_is_preserved :
    flPaths? [flBytes "object.o", flBytes "-force_load", flBytes "/a.a", flBytes "-force_load", flBytes "/b.a", flBytes "-dead_strip"] =
      some [flBytes "/a.a", flBytes "/b.a"] ∧
    flKept [flBytes "object.o", flBytes "-force_load", flBytes "/a.a", flBytes "-force_load", flBytes "/b.a", flBytes "-dead_strip"] =
      [flBytes "object.o", flBytes "-dead_strip"] := by
  native_decide

theorem flIncomplete_and_relative_pairs_keep_api_specific_results :
    flPaths? [flBytes "-force_load"] = none ∧
    flKept [flBytes "-force_load"] = [flBytes "-force_load"] ∧
    flPaths? [flBytes "-force_load", flBytes "relative.a"] = none ∧
    flKept [flBytes "-force_load", flBytes "relative.a"] = [] ∧
    flPaths? [flBytes "-force_load", flBytes "-force_load", flBytes "/a.a"] = none ∧
    flKept [flBytes "-force_load", flBytes "-force_load", flBytes "/a.a"] = [flBytes "/a.a"] := by
  native_decide

theorem flEmpty_arguments_are_valid :
    flPaths? [] = some [] ∧ flKept [] = [] := by
  native_decide

end ParserProofs.LinkerForceLoadExtraction
