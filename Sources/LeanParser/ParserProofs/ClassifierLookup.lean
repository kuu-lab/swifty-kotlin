namespace ParserProofs.ClassifierLookup

inductive ScopeKind where
  | ordinary
  | file
  | explicitImport
  | defaultImport
  | starImport
  deriving BEq

inductive Winner where
  | none
  | current
  | file
  | builtin
  | starImport
  | defaultImport
  deriving Inhabited

inductive Action where
  | skip
  | finish
  | saveFile
  | saveStar
  | splitDefaults

structure Search where
  reachedFile : Bool := false
  hasFile : Bool := false
  hasBuiltin : Bool := false
  hasStar : Bool := false
  hasDefaults : Bool := false

def Search.observe (search : Search) (kind : ScopeKind) : Search :=
  if kind == .file then { search with reachedFile := true } else search

def Search.onMatch (search : Search) (kind : ScopeKind) : Action :=
  if !search.reachedFile then .finish
  else match kind with
    | .explicitImport => .finish
    | .defaultImport => if search.hasDefaults then .skip else .splitDefaults
    | .starImport => if search.hasStar then .skip else .saveStar
    | .file | .ordinary => if search.hasFile then .skip else .saveFile

def Search.winner (search : Search) : Winner :=
  if search.hasFile then .file
  else if search.hasBuiltin then .builtin
  else if search.hasStar then .starImport
  else if search.hasDefaults then .defaultImport
  else .none

structure Lookup where
  next : BaseIO (Option (ScopeKind × Bool))
  saveFile : BaseIO Unit
  saveStar : BaseIO Unit
  splitDefaults : BaseIO Bool

def select (lookup : Lookup) : BaseIO Winner := do
  let mut search : Search := {}
  repeat
    let some (kind, hasMatches) ← lookup.next | break
    search := search.observe kind
    unless hasMatches do continue
    match search.onMatch kind with
    | .skip => pure ()
    | .finish => return .current
    | .saveFile =>
      lookup.saveFile
      search := { search with hasFile := true }
    | .saveStar =>
      lookup.saveStar
      search := { search with hasStar := true }
    | .splitDefaults =>
      let hasBuiltin ← lookup.splitDefaults
      search := { search with hasBuiltin, hasDefaults := true }
  return search.winner

theorem file_marks_boundary (search : Search) : (search.observe .file).reachedFile = true := rfl

theorem local_match_stops (search : Search) (kind : ScopeKind) (localScope : search.reachedFile = false) :
    search.onMatch kind = .finish := by
  simp [Search.onMatch, localScope]

theorem explicit_import_match_stops (search : Search) :
    search.onMatch .explicitImport = .finish := by
  cases search.reachedFile <;> simp_all [Search.onMatch]

theorem only_first_matching_defaults_split (search : Search)
    (file : search.reachedFile = true) (saved : search.hasDefaults = true) :
    search.onMatch .defaultImport = .skip := by
  simp [Search.onMatch, file, saved]

theorem file_precedes_import_fallbacks (search : Search) (file : search.hasFile = true) :
    search.winner = .file := by
  simp [Search.winner, file]

theorem builtin_precedes_star (search : Search)
    (file : search.hasFile = false) (builtin : search.hasBuiltin = true) :
    search.winner = .builtin := by
  simp [Search.winner, file, builtin]

theorem star_precedes_ordinary_defaults (search : Search)
    (file : search.hasFile = false) (builtin : search.hasBuiltin = false) (star : search.hasStar = true) :
    search.winner = .starImport := by
  simp [Search.winner, file, builtin, star]

end ParserProofs.ClassifierLookup
