namespace ParserProofs.Runtime.JoinToStringDefaultMask

structure MaskInput where
  argumentLabels : Array UInt64
  separatorLabel : UInt64
  prefixLabel : UInt64
  postfixLabel : UInt64
  limitLabel : UInt64
  truncatedLabel : UInt64

structure MaskResult where
  mask : UInt64

private def supply (parameterLabels : List UInt64) (omitted : List Nat) (label : UInt64) :
    List Nat :=
  match parameterLabels.idxOf? label with
  | some index => omitted.erase index
  | none => omitted.drop 1

-- @describe word
def run (input : MaskInput) : MaskResult :=
  let parameterLabels :=
    [input.separatorLabel, input.prefixLabel, input.postfixLabel, input.limitLabel, input.truncatedLabel]
  let omitted := input.argumentLabels.foldl (supply parameterLabels) (List.range parameterLabels.length)
  ⟨omitted.foldl (fun mask index => mask ||| ((1 : UInt64) <<< index.toUInt64)) 0⟩

private theorem supply_sublist (parameterLabels : List UInt64) (omitted : List Nat) (label : UInt64) :
    (supply parameterLabels omitted label).Sublist omitted := by
  unfold supply
  split
  · exact List.erase_sublist
  · exact List.drop_sublist 1 omitted

end ParserProofs.Runtime.JoinToStringDefaultMask
