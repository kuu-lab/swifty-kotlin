import ParserProofs.AnnotationSymbolResolution

namespace ParserProofs.Tests.AnnotationSymbolResolution

open ParserProofs.AnnotationSymbolResolution

private def trace (qualified global : Bool) (hits : List Probe) : Option Nat × List Probe :=
  let search : Search (StateM (List Probe)) Nat := {
    packageDepth := 1
    ownerCount := 2
    importCount := 2
    qualified
    allowGlobalShortName := global
    ownerDepth := fun index => pure (if index == 0 then 3 else 2)
    importHeader := fun index => pure { matchesName := true, isWildcard := index == 0 }
    defaultImportCount := fun _ => pure 2
    lookup := fun probe => do
      let prior ← get
      set (prior ++ [probe])
      return if hits.contains probe then some prior.length else none
  }
  (resolve search).run []

example :
    trace false true [.lexical 0 2, .lexical 1 2, .samePackage] =
      (some 1, [.lexical 0 3, .lexical 0 2]) := by native_decide

example :
    trace true true [.absolute, .defaultImport 0, .globalShortName] =
      (some 6, [.lexical 0 3, .lexical 0 2, .lexical 1 2, .explicitImport 1,
        .samePackage, .qualifiedWildcardMember 0, .absolute]) := by native_decide

example :
    trace false true [.defaultImport 1, .globalShortName] =
      (some 10, [.lexical 0 3, .lexical 0 2, .lexical 1 2, .explicitImport 1, .samePackage,
        .explicitImport 0, .importedMember 0, .explicitImport 1, .importedMember 1,
        .defaultImport 0, .defaultImport 1]) := by native_decide

example :
    trace false false [.globalShortName] =
      (none, [.lexical 0 3, .lexical 0 2, .lexical 1 2, .explicitImport 1, .samePackage,
        .explicitImport 0, .importedMember 0, .explicitImport 1, .importedMember 1,
        .defaultImport 0, .defaultImport 1]) := by native_decide

end ParserProofs.Tests.AnnotationSymbolResolution
