set_option warningAsError true

namespace ParserProofs.SyntheticSymbolScheme

def bandBase : Nat := 10000
def kindCount : Nat := 9
def bandLimit : Nat := 1000000
def firstBandCapacity : Nat := (bandLimit - bandBase) / kindCount
def overflowBandBase : Nat := 800000000
def overflowBandLimit : Nat := 900000000
def maxOriginalRawValue : Nat := firstBandCapacity + (overflowBandLimit - overflowBandBase) / kindCount - 1
def mirrorBandBase : Nat := 1000000000
def accessorReceiverBandBase : Nat := 900000000
def int32Max : Nat := 2147483647
def maxMirrorOriginalMagnitude : Nat := (int32Max - mirrorBandBase) / kindCount - 1

def kindReceiver : Nat := 0

def encode (kind sign magnitude : Nat) : List Nat :=
  if kind >= kindCount || sign > 1 then [0]
  else if sign == 0 then
    if magnitude > maxOriginalRawValue then [0]
    else if magnitude < firstBandCapacity then
      [1, bandBase + kindCount * magnitude + kind]
    else
      [1, overflowBandBase + kindCount * (magnitude - firstBandCapacity) + kind]
  else if kind == kindReceiver && magnitude >= overflowBandBase && magnitude < overflowBandLimit then
    [1, accessorReceiverBandBase + magnitude - overflowBandBase]
  else if magnitude <= maxMirrorOriginalMagnitude then
    [1, mirrorBandBase + kindCount * magnitude + kind]
  else [0]

def decode (sign magnitude : Nat) : List Nat :=
  if sign != 1 then [0]
  else if magnitude >= accessorReceiverBandBase && magnitude < mirrorBandBase then
    [1, kindReceiver, 1, overflowBandBase + magnitude - accessorReceiverBandBase]
  else
    let indexed :=
      if magnitude >= bandBase && magnitude < bandLimit then
        some (bandBase, 0, 0)
      else if magnitude >= overflowBandBase && magnitude < overflowBandLimit then
        some (overflowBandBase, 0, firstBandCapacity)
      else if magnitude >= mirrorBandBase && magnitude <= int32Max then
        some (mirrorBandBase, 1, 0)
      else none
    match indexed with
    | none => [0]
    | some (base, originalSign, originalOffset) =>
      let index := magnitude - base
      let kind := index % kindCount
      [1, kind, originalSign, originalOffset + index / kindCount]

def roundTrip (kind sign magnitude : Nat) : Bool :=
  match encode kind sign magnitude with
  | [1, encoded] => decode 1 encoded = [1, kind, sign, magnitude]
  | _ => false

theorem positive_boundary_round_trips_instance :
    roundTrip kindReceiver 0 0 ∧
    roundTrip 8 0 (firstBandCapacity - 1) ∧
    roundTrip 8 0 firstBandCapacity ∧
    roundTrip 3 0 maxOriginalRawValue := by native_decide

theorem negative_and_accessor_receiver_round_trips_instance :
    roundTrip 3 1 1000000 ∧
    roundTrip 8 1 maxMirrorOriginalMagnitude ∧
    roundTrip kindReceiver 1 overflowBandBase ∧
    roundTrip kindReceiver 1 (overflowBandLimit - 1) := by native_decide

theorem distinct_canonical_inputs_do_not_collide_instance :
    encode 1 0 0 != encode 2 0 0 ∧
    encode 1 0 0 != encode 1 0 1 ∧
    encode 3 1 1000000 != encode 3 0 1000000 := by native_decide

theorem outputs_fit_int32_instance :
    (encode 8 0 maxOriginalRawValue).getD 0 0 = 1 ∧
    (encode 8 0 maxOriginalRawValue).getD 1 0 <= int32Max ∧
    (encode 8 1 maxMirrorOriginalMagnitude).getD 0 0 = 1 ∧
    (encode 8 1 maxMirrorOriginalMagnitude).getD 1 0 <= int32Max := by native_decide

end ParserProofs.SyntheticSymbolScheme
