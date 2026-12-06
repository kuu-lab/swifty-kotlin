import ParserProofs.JVMSequenceBuilderResolution

namespace ParserProofs.Tests.JVMSequenceBuilderResolution

open ParserProofs.JVMSequenceBuilderResolution

private def env : Environment :=
  { requiresResolvedLibraryCalls := true
    hasName := true
    localShadowed := false
    kotlin := 1
    sequences := 2
    sequenceName := 3
    iteratorName := 4 }

private def factory (name terminal : Nat) : Candidate :=
  { hasSymbol := true
    isFunction := true
    isResidualStdlib := true
    isSynthetic := false
    name := name
    fqNameCount := 3
    fqName0 := 1
    fqName1 := 2
    fqName2 := terminal }

private def userFunction (synthetic : Bool) : Candidate :=
  { hasSymbol := true
    isFunction := true
    isResidualStdlib := false
    isSynthetic := synthetic
    name := 90
    fqNameCount := 3
    fqName0 := 1
    fqName1 := 2
    fqName2 := 3 }

example : scan env [userFunction false, factory 10 3] = (scan env [userFunction false]) := by
  native_decide

example : resolve env [factory 10 3, factory 10 4] = some 10 := by native_decide

example : resolve env [factory 10 3, factory 11 3] = none := by native_decide

example : resolve env [userFunction true, factory 10 3] = some 10 := by native_decide

example : resolve { env with localShadowed := true } [factory 10 3] = none := by native_decide

example : resolve { env with requiresResolvedLibraryCalls := false } [factory 10 3] = none := by native_decide

end ParserProofs.Tests.JVMSequenceBuilderResolution
