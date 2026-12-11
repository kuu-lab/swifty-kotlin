set_option warningAsError true

namespace ParserProofs.UnnamedInternalFunctionResolution

def parametersMatch (arguments : Array (Option UInt64)) (parameters : Array UInt64) : Bool :=
  arguments.size == parameters.size &&
    (Array.range arguments.size).all fun index =>
      match arguments.getD index none with
      | none => false
      | some argument => argument == parameters.getD index 0

def select (arguments : Array (Option UInt64)) (candidates : Array (Array UInt64)) : Option Nat :=
  let exactMatches := (Array.range candidates.size).filter fun index =>
    parametersMatch arguments (candidates.getD index #[])
  if exactMatches.size == 1 then
    exactMatches[0]?
  else if candidates.size == 1 then
    some 0
  else
    none

theorem uniqueExactCandidateIsSelected :
    select #[some 2] #[#[1], #[2]] = some 1 := by decide +kernel

theorem soleCandidateIsFallback :
    select #[none] #[#[2]] = some 0 := by decide +kernel

theorem soleCandidateFallsBackWhenTypeDiffers :
    select #[some 1] #[#[2]] = some 0 := by decide +kernel

theorem multipleUnknownCandidatesAreAmbiguous :
    select #[none] #[#[1], #[2]] = none := by decide +kernel

theorem multipleExactCandidatesAreAmbiguous :
    select #[some 1] #[#[1], #[1]] = none := by decide +kernel

theorem noCandidatesRemainUnresolved :
    select #[some 1] #[] = none := by decide +kernel

end ParserProofs.UnnamedInternalFunctionResolution
