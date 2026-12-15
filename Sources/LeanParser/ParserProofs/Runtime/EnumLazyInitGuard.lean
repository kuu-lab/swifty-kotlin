namespace ParserProofs.Runtime.EnumLazyInitGuard

structure Candidates where
  enumEnsureInit : Option UInt32
  localCompanionInit : Option UInt32
  importedCompanionInit : Option UInt32
  entryMarker : Option UInt32

structure Choice where
  route : UInt8
  symbol : UInt32

def select (candidates : Candidates) : Choice :=
  match candidates.enumEnsureInit with
  | some symbol => ⟨1, symbol⟩
  | none =>
    match candidates.localCompanionInit with
    | some symbol => ⟨2, symbol⟩
    | none =>
      match candidates.importedCompanionInit with
      | some symbol => ⟨3, symbol⟩
      | none =>
        match candidates.entryMarker with
        | some symbol => ⟨4, symbol⟩
        | none => ⟨0, 0⟩

theorem enum_ensure_init_precedes_companion_and_marker
    (ensure localSymbol imported marker : UInt32) :
    select ⟨some ensure, some localSymbol, some imported, some marker⟩ = ⟨1, ensure⟩ := by
  rfl

theorem local_companion_precedes_imported_and_marker
    (localSymbol imported marker : UInt32) :
    select ⟨none, some localSymbol, some imported, some marker⟩ = ⟨2, localSymbol⟩ := by
  rfl

theorem imported_companion_precedes_marker (imported marker : UInt32) :
    select ⟨none, none, some imported, some marker⟩ = ⟨3, imported⟩ := by
  rfl

theorem entry_marker_is_fallback (marker : UInt32) :
    select ⟨none, none, none, some marker⟩ = ⟨4, marker⟩ := by
  rfl

theorem no_candidates_produce_no_guard :
    select ⟨none, none, none, none⟩ = ⟨0, 0⟩ := by
  rfl

end ParserProofs.Runtime.EnumLazyInitGuard
