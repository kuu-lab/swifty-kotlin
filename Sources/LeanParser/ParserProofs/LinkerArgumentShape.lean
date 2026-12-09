import ParserProofs.LinkerForceLoadPlan

set_option warningAsError true

namespace ParserProofs.LinkerArgumentShape

open ParserProofs.LinkerForceLoadPlan (LFArgument lfBytes lfSlash)

def outputFollowsFirstOption (marker : LFArgument) (arguments : List LFArgument) : Bool :=
  let optionAndRest := arguments.dropWhile (· != lfBytes "-o")
  optionAndRest[1]? == some marker

def accepts (executableInitial : UInt8) (pathComponent marker argumentInitials : LFArgument)
    (fromDriver : Bool) (arguments : List LFArgument) : Bool :=
  executableInitial == lfSlash &&
    pathComponent == lfBytes "clang" &&
    arguments.count marker == 1 &&
    arguments.count (lfBytes "/dev/null") == (if fromDriver then 1 else 0) &&
    !argumentInitials.contains 0x40 &&
    outputFollowsFirstOption marker arguments

theorem accepted_has_unique_marker (executableInitial : UInt8)
    (pathComponent marker argumentInitials : LFArgument) (fromDriver : Bool)
    (arguments : List LFArgument)
    (accepted : accepts executableInitial pathComponent marker argumentInitials fromDriver arguments = true) :
    arguments.count marker = 1 := by
  simp [accepts, Bool.and_eq_true] at accepted
  exact accepted.1.1.1.2

theorem first_output_option_controls_acceptance :
    outputFollowsFirstOption (lfBytes "marker")
      (["-o", "other", "-o", "marker"].map lfBytes) = false ∧
    outputFollowsFirstOption (lfBytes "marker")
      (["-o", "marker", "-o", "other"].map lfBytes) = true := by
  native_decide

end ParserProofs.LinkerArgumentShape
