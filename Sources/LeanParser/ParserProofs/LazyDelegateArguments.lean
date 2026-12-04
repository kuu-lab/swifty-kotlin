import Std

namespace ParserProofs.LazyDelegateArguments

def lockSlot (modeFlags : List Bool) : Nat :=
  let candidates := modeFlags.dropLast.reverse
  match candidates.findIdx? (!·) with
  | some offset => candidates.length - offset
  | none => 0

theorem ignoresInitializer (arguments : List Bool) (first second : Bool) :
    lockSlot (arguments ++ [first]) = lockSlot (arguments ++ [second]) := by
  simp [lockSlot]

theorem noLockAmongModes (count : Nat) (initializer : Bool) :
    lockSlot (List.replicate count true ++ [initializer]) = 0 := by
  simp [lockSlot]

theorem selectsRightmostLock (earlier : List Bool) (trailingModes : Nat) (initializer : Bool) :
    lockSlot ((earlier ++ [false] ++ List.replicate trailingModes true) ++ [initializer]) =
      earlier.length + 1 := by
  have dropInitializer (arguments : List Bool) : (arguments ++ [initializer]).dropLast = arguments := by
    simp
  rw [lockSlot, dropInitializer]
  simp [Nat.add_comm, Nat.add_sub_cancel_left]

end ParserProofs.LazyDelegateArguments
