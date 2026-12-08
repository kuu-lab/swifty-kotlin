import Std.Data.HashSet

set_option warningAsError true

namespace ParserProofs.OptInFirstDiagnostics

def rowWidth : Nat := 4

def byteAt (bytes : Array UInt8) (index : Nat) : Nat :=
  (bytes.getD index 0).toNat

def markerAt (bytes : Array UInt8) (row : Nat) : Nat :=
  byteAt bytes (row * rowWidth) + byteAt bytes (row * rowWidth + 1) * 256

def optedInAt (bytes : Array UInt8) (row : Nat) : Bool :=
  byteAt bytes (row * rowWidth + 2) != 0

def levelAt (bytes : Array UInt8) (row : Nat) : Nat :=
  byteAt bytes (row * rowWidth + 3)

def choose (bytes : List UInt8) (count : Nat) : List Nat := Id.run do
  let byteArray := bytes.toArray
  if byteArray.size != count * rowWidth then return []
  let mut seen : Std.HashSet Nat := {}
  let mut out : Array Nat := #[]
  for row in [0:count] do
    let marker := markerAt byteArray row
    if !optedInAt byteArray row && !seen.contains marker then
      seen := seen.insert marker
      out := out.push row
      out := out.push (levelAt byteArray row)
  return out.toList

theorem consented_markers_are_omitted_instance :
    choose [1,0,1,0, 2,0,0,1] 2 = [1,1] := by native_decide

theorem first_occurrence_wins_in_input_order_instance :
    choose [7,0,0,0, 7,0,0,1, 3,0,0,1, 7,0,0,0] 4 = [0,0,2,1] := by native_decide

theorem malformed_input_has_no_plan_instance :
    choose [1,0,0] 1 = [] := by native_decide

end ParserProofs.OptInFirstDiagnostics
