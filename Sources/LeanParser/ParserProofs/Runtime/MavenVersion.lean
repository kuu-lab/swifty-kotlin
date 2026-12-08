/-
Record-shaped Maven version comparison for the generated scan binding.
Input is `[leftWordCount, left words..., rightWordCount, right words...]` where
each side is the original part encoding (zero header and a number, or a byte
count and its UTF-8 bytes). The comparison outcome is the fixed output
(0 = lt, 1 = eq, 2 = gt); malformed input reports valid = 0.
-/
import ParserProofs.MavenVersion

namespace ParserProofs.Runtime.MavenVersion

open ParserProofs.MavenVersion

structure Input where
  words : Array UInt64

structure Result where
  valid : UInt64
  comparison : UInt64

private def readParts (vals : List UInt64) : Option (List Part) :=
  let count := vals.length
  let rec go (index : Nat) (acc : List Part) : Option (List Part) :=
    if index >= count then some acc.reverse
    else
      let length := (vals.getD index 0).toNat
      if length == 0 then
        if index + 1 >= count then none
        else go (index + 2) (.number (vals.getD (index + 1) 0).toNat :: acc)
      else
        if length > count - (index + 1) then none
        else
          let byteWords := (List.range length).map fun offset => vals.getD (index + 1 + offset) 0
          if byteWords.any fun byte => byte > 255 then none
          else
            let key := byteWords.map fun byte => byte.toUInt8
            go (index + 1 + length) (.word key :: acc)
  termination_by count - index
  go 0 []

-- @describe word
def run (input : Input) : Result :=
  let vals := input.words.toList
  match vals with
  | [] => ⟨0, 0⟩
  | leftCountWord :: rest =>
    let leftCount := leftCountWord.toNat
    if rest.length < leftCount then ⟨0, 0⟩
    else
      let left := rest.take leftCount
      match rest.drop leftCount with
      | [] => ⟨0, 0⟩
      | rightCountWord :: restRight =>
        let rightCount := rightCountWord.toNat
        if restRight.length != rightCount then ⟨0, 0⟩
        else
          match readParts left, readParts restRight with
          | some leftParts, some rightParts =>
            ⟨1, match compareVersion leftParts rightParts with
              | .lt => 0
              | .eq => 1
              | .gt => 2⟩
          | _, _ => ⟨0, 0⟩

end ParserProofs.Runtime.MavenVersion
