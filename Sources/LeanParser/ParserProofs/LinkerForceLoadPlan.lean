import Init.Omega

set_option warningAsError true

namespace ParserProofs.LinkerForceLoadPlan

abbrev LFArgument := List UInt8

def lfForceLoadFlag : LFArgument := "-force_load".toUTF8.toList
def lfSlash : UInt8 := 0x2F

def lfIsAbsolutePath (argument : LFArgument) : Bool :=
  argument.head? == some lfSlash

structure LFPlan where
  valid : Bool
  forceLoadedPaths : List LFArgument
  keptArguments : List LFArgument
  deriving Repr, DecidableEq

/-- One-pass form of the two macOS linker queries. A complete `-force_load`
pair is always removed from the kept arguments; the path is extracted only
when it is absolute. A trailing flag therefore remains in `keptArguments`,
while a complete relative pair does not. -/
def lfPlan : List LFArgument → LFPlan
  | [] => ⟨true, [], []⟩
  | argument :: rest =>
    if argument == lfForceLoadFlag then
      match rest with
      | [] => ⟨false, [], [argument]⟩
      | path :: tail =>
        let subplan := lfPlan tail
        let absolute := lfIsAbsolutePath path
        ⟨subplan.valid && absolute,
         if absolute then path :: subplan.forceLoadedPaths else subplan.forceLoadedPaths,
         subplan.keptArguments⟩
    else
      let subplan := lfPlan rest
      ⟨subplan.valid, subplan.forceLoadedPaths, argument :: subplan.keptArguments⟩

def lfBytes (text : String) : LFArgument := text.toUTF8.toList

theorem lfKept_arguments_preserve_input_order (arguments : List LFArgument) :
    (lfPlan arguments).keptArguments.Sublist arguments := by
  induction arguments using lfPlan.induct with
  | case1 => exact .slnil
  | case2 path isFlag =>
      have flag : path = lfForceLoadFlag := by simpa using isFlag
      simp [lfPlan, flag]
  | case3 path isFlag path₁ tail ih =>
      have flag : path = lfForceLoadFlag := by simpa using isFlag
      simp [lfPlan, flag]
      exact .cons lfForceLoadFlag (.cons path₁ ih)
  | case4 path tail notFlag ih =>
      cases tail with
      | nil =>
          rw [lfPlan.eq_2, ite_eq_right notFlag]
          simp [lfPlan]
      | cons path₁ tail₁ =>
          rw [lfPlan.eq_3, ite_eq_right notFlag]
          exact .cons_cons path ih

theorem lfEmpty_arguments_are_valid :
    lfPlan [] = ⟨true, [], []⟩ := by
  rfl

theorem lfConsecutive_pairs_are_extracted_once_in_order :
    lfPlan [lfBytes "a.o", lfForceLoadFlag, lfBytes "/a.a", lfForceLoadFlag, lfBytes "/b.a", lfBytes "-dead_strip"] =
      ⟨true, [lfBytes "/a.a", lfBytes "/b.a"], [lfBytes "a.o", lfBytes "-dead_strip"]⟩ := by
  native_decide

theorem lfTrailing_flag_is_invalid_but_kept :
    lfPlan [lfBytes "a.o", lfForceLoadFlag] =
      ⟨false, [], [lfBytes "a.o", lfForceLoadFlag]⟩ := by
  native_decide

theorem lfRelative_pair_is_invalid_and_removed :
    lfPlan [lfForceLoadFlag, lfBytes "relative.a", lfBytes "-dead_strip"] =
      ⟨false, [], [lfBytes "-dead_strip"]⟩ := by
  native_decide

theorem lfNon_pair_arguments_keep_input_order :
    lfPlan [lfBytes "one.o", lfBytes "-Xlinker", lfBytes "-dead_strip", lfBytes "-o", lfBytes "out"] =
      ⟨true, [], [lfBytes "one.o", lfBytes "-Xlinker", lfBytes "-dead_strip", lfBytes "-o", lfBytes "out"]⟩ := by
  native_decide

end ParserProofs.LinkerForceLoadPlan
