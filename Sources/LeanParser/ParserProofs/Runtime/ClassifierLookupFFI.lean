import ParserProofs.ClassifierLookup

namespace ParserProofs.Runtime.ClassifierLookupFFI

open ParserProofs.ClassifierLookup

@[extern "kswiftk_lean_classifier_lookup_query"]
opaque query (context : USize) (operation : UInt8) : BaseIO UInt8

def nextScope (context : USize) : BaseIO (Option (ScopeKind × Bool)) := do
  let code ← query context 0
  let hasMatches := code &&& 1 != 0
  return match code >>> 1 with
    | 1 => some (.ordinary, hasMatches)
    | 2 => some (.file, hasMatches)
    | 3 => some (.explicitImport, hasMatches)
    | 4 => some (.defaultImport, hasMatches)
    | 5 => some (.starImport, hasMatches)
    | _ => none

@[export kswiftk_lean_classifier_lookup_compute]
def compute (context : USize) : IO UInt64 := do
  let winner ← select {
    next := nextScope context
    saveFile := discard (query context 1)
    saveStar := discard (query context 2)
    splitDefaults := return (← query context 3) != 0
  }
  return match winner with
    | .none => 0
    | .current => 1
    | .file => 2
    | .builtin => 3
    | .starImport => 4
    | .defaultImport => 5

end ParserProofs.Runtime.ClassifierLookupFFI
