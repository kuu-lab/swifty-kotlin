set_option warningAsError true

namespace ParserProofs.OptInFirstDiagnostics

def rowWidth : Nat := 4

def byteAt (bytes : List UInt8) (index : Nat) : Nat :=
  (bytes.getD index 0).toNat

def markerAt (bytes : List UInt8) (row : Nat) : Nat :=
  byteAt bytes (row * rowWidth) + byteAt bytes (row * rowWidth + 1) * 256

def optedInAt (bytes : List UInt8) (row : Nat) : Bool :=
  byteAt bytes (row * rowWidth + 2) != 0

def levelAt (bytes : List UInt8) (row : Nat) : Nat :=
  byteAt bytes (row * rowWidth + 3)

def chooseStep (bytes : List UInt8) (seen : List Nat) (out : List Nat) (row : Nat) : List Nat × List Nat :=
  let marker := markerAt bytes row
  if optedInAt bytes row || seen.contains marker then
    (seen, out)
  else
    (seen ++ [marker], out ++ [row, levelAt bytes row])

def chooseLoop (bytes : List UInt8) (count row : Nat) (seen : List Nat) (out : List Nat) : List Nat :=
  if row >= count then out
  else
    let next := chooseStep bytes seen out row
    chooseLoop bytes count (row + 1) next.1 next.2
termination_by count - row

def choose (bytes : List UInt8) (count : Nat) : List Nat :=
  if bytes.length != count * rowWidth then []
  else chooseLoop bytes count 0 [] []

theorem consented_markers_are_omitted_instance :
    choose [1,0,1,0, 2,0,0,1] 2 = [1,1] := by native_decide

theorem first_occurrence_wins_in_input_order_instance :
    choose [7,0,0,0, 7,0,0,1, 3,0,0,1, 7,0,0,0] 4 = [0,0,2,1] := by native_decide

theorem malformed_input_has_no_plan_instance :
    choose [1,0,0] 1 = [] := by native_decide

end ParserProofs.OptInFirstDiagnostics
