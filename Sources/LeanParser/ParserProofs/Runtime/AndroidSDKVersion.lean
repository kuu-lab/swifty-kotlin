/-
Record-shaped Android SDK version decisions for the generated scan binding.
Input is `[operation, leftByteCount, rightByteCount, left bytes..., right bytes...]`;
operation 0 is platform matching, operation 1 is strict ascending order, any
other operation reports valid = 0 as does malformed input. The boolean decision
is the fixed output.
-/
import ParserProofs.AndroidSDKVersion

namespace ParserProofs.Runtime.AndroidSDKVersion

open ParserProofs.AndroidSDKVersion

structure Input where
  words : Array UInt64

structure Result where
  valid : UInt64
  result : UInt64

private def readBytes (vals : Array UInt64) (start count : Nat) : Option AVBytes :=
  if start > vals.size || count > vals.size - start then none
  else
    let words := (List.range count).map fun offset => vals.getD (start + offset) 0
    if words.any fun word => word.toNat > 255 then none
    else some (words.map fun word => word.toUInt8)

-- @describe word
def run (input : Input) : Result :=
  let vals := input.words
  if vals.size < 3 then ⟨0, 0⟩
  else
    let operation := (vals.getD 0 0).toNat
    let leftCount := (vals.getD 1 0).toNat
    let rightCount := (vals.getD 2 0).toNat
    if vals.size != 3 + leftCount + rightCount then ⟨0, 0⟩
    else if operation > 1 then ⟨0, 0⟩
    else
      match readBytes vals 3 leftCount, readBytes vals (3 + leftCount) rightCount with
      | some left, some right =>
        let decision :=
          if operation == 0 then
            avPlatformVersionMatches left right
          else
            avVersionAscending left right
        ⟨1, if decision then 1 else 0⟩
      | _, _ => ⟨0, 0⟩

end ParserProofs.Runtime.AndroidSDKVersion
