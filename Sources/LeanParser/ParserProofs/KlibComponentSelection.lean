import Init.Data.Array.Find

namespace ParserProofs.KlibComponentSelection

def hasManifest (flags : UInt8) : Bool := flags &&& 1 != 0

def isEligibleDefault (flags : UInt8) : Bool :=
  hasManifest flags && (flags &&& 2 != 0)

def select (orderedFlags : Array UInt8) : Option Nat :=
  match orderedFlags.findIdx? isEligibleDefault with
  | some index => some index
  | none => orderedFlags.findIdx? hasManifest

theorem selectsEligibleDefault {orderedFlags : Array UInt8} {index : Nat}
    (h : orderedFlags.findIdx? isEligibleDefault = some index) :
    select orderedFlags = some index := by
  simp [select, h]

theorem selectsLeastManifestWithoutDefault {orderedFlags : Array UInt8} {index : Nat}
    (h : orderedFlags.findIdx? isEligibleDefault = none) :
    select orderedFlags = some index ↔
      ∃ bound : index < orderedFlags.size, hasManifest orderedFlags[index] ∧
        ∀ earlier (hlt : earlier < index),
          ¬hasManifest (orderedFlags[earlier]'(Nat.lt_trans hlt bound)) := by
  rw [select, h]
  exact Array.findIdx?_eq_some_iff_getElem

theorem rejectsWithoutManifest {orderedFlags : Array UInt8}
    (h : ∀ flags ∈ orderedFlags, hasManifest flags = false) :
    select orderedFlags = none := by
  have noDefault : orderedFlags.findIdx? isEligibleDefault = none :=
    Array.findIdx?_eq_none_iff.mpr fun flags member => by
      simp [isEligibleDefault, h flags member]
  rw [select, noDefault]
  exact Array.findIdx?_eq_none_iff.mpr h

end ParserProofs.KlibComponentSelection
