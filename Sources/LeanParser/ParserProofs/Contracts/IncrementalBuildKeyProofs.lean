import ParserProofs.Runtime.IncrementalBuildKey

namespace ParserProofs.Runtime.IncrementalBuildKey

theorem selectsArtifact (includeStdlib stdlibOnly : Bool) :
    manifestSource true includeStdlib stdlibOnly = .artifact := rfl

theorem selectsBundledForStdlibOnly (includeStdlib : Bool) :
    manifestSource false includeStdlib true = .bundled := by
  cases includeStdlib <;> rfl

theorem flagsAreStable (flags : List (List UInt8)) :
    (selectedFlags flags).Sublist flags.zipIdx :=
  List.filter_sublist

end ParserProofs.Runtime.IncrementalBuildKey
