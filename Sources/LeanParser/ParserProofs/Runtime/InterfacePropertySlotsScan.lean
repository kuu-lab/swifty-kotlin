import ParserProofs.PropertyAccessAndDelegationPlans

namespace ParserProofs.Runtime.InterfacePropertySlotsScan

open ParserProofs.PropertyAccessorSlots.Interface

structure Input where
  values : Array UInt64

structure Result where
  words : Array UInt64

private def decodeOwner : UInt64 → Owner
  | 1 => .collection
  | 2 => .map
  | 3 => .closedFloatingPointRange
  | 4 => .continuation
  | 5 => .sendChannel
  | _ => .other

private def decodeName : UInt64 → Name
  | 1 => .size
  | 2 => .entries
  | 3 => .keys
  | 4 => .values
  | 5 => .start
  | 6 => .endInclusive
  | 7 => .context
  | 8 => .isClosedForSend
  | _ => .other

-- Input: owner, base, size name rank, then (name tag, name rank, symbol rank, flags).
-- Output: (candidate index, getter slot, setter slot + 1 or 0), using count as the synthetic index.
-- @describe word
def run (input : Input) : Result := Id.run do
  let values := input.values
  if values.size < 3 || (values.size - 3) % 4 != 0 then
    return ⟨#[]⟩
  let owner := decodeOwner (values[0]?.getD 0)
  let base := (values[1]?.getD 0).toNat
  let sizeOrder := (values[2]?.getD 0).toNat
  let rows := (List.range ((values.size - 3) / 4)).map fun index =>
    let pos := 3 + 4 * index
    let flags : UInt64 := values[pos + 3]?.getD 0
    { index
      name := decodeName (values[pos]?.getD 0)
      nameOrder := (values[pos + 1]?.getD 0).toNat
      symbolOrder := (values[pos + 2]?.getD 0).toNat
      isPrivate := flags &&& 1 != 0
      isDeclared := flags &&& 2 != 0
      runtimeLinked := flags &&& 4 != 0
      mutable := flags &&& 8 != 0 }
  let plan := planInterface owner base sizeOrder rows
  return ⟨(plan.flatMap fun (index, slots) =>
    [index.toUInt64, slots.getterSlot.toUInt64,
      ((slots.setterSlot.map (· + 1)).getD 0).toUInt64]).toArray⟩

end ParserProofs.Runtime.InterfacePropertySlotsScan
