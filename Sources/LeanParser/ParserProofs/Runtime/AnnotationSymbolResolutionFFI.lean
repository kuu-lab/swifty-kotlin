import ParserProofs.AnnotationSymbolResolution

namespace ParserProofs.Runtime.AnnotationSymbolResolutionFFI

open ParserProofs.AnnotationSymbolResolution

@[extern "kswiftk_lean_annotation_symbol_query"]
private opaque query (context : USize) (operation : UInt8) (index depth : USize) : IO UInt64

private def missing : UInt64 := 18446744073709551614

private def lookup (context : USize) (probe : Probe) : IO (Option UInt64) := do
  let result ← match probe with
    | .lexical owner depth => query context 3 (USize.ofNat owner) (USize.ofNat depth)
    | .explicitImport index => query context 4 (USize.ofNat index) 0
    | .samePackage => query context 5 0 0
    | .importedMember index => query context 6 (USize.ofNat index) 0
    | .qualifiedWildcardMember index => query context 7 (USize.ofNat index) 0
    | .absolute => query context 8 0 0
    | .defaultImport index => query context 9 (USize.ofNat index) 0
    | .globalShortName => query context 10 0 0
  return if result == missing then none else some result

@[export kswiftk_lean_annotation_symbol_resolve]
def resolveAt (context packageDepth ownerCount importCount : USize)
    (qualified allowGlobalShortName : Bool) : IO UInt64 := do
  let result ← resolve {
    packageDepth := packageDepth.toNat
    ownerCount := ownerCount.toNat
    importCount := importCount.toNat
    qualified
    allowGlobalShortName
    ownerDepth := fun index => return (← query context 0 (USize.ofNat index) 0).toNat
    importHeader := fun index => do
      let flags ← query context 1 (USize.ofNat index) 0
      return { matchesName := flags &&& 1 != 0, isWildcard := flags &&& 2 != 0 }
    defaultImportCount := fun _ => return (← query context 2 0 0).toNat
    lookup := lookup context
  }
  return result.getD missing

end ParserProofs.Runtime.AnnotationSymbolResolutionFFI
