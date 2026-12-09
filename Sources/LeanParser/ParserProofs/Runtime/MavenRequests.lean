/-
Record-shaped Maven request selection for the generated scan binding. Input is
`[requestCount, (strict, encodedLength, encoded parts...)...]`; the selected
position is the fixed output. Malformed input and the no-selection case report
valid = 0.
-/
import ParserProofs.MavenRequests
import ParserProofs.MavenVersion

namespace ParserProofs.Runtime.MavenRequests

open ParserProofs.MavenVersion
open ParserProofs.MavenRequests

structure Input where
  words : Array UInt64

structure Result where
  valid : UInt64
  position : UInt64

private def readEncodedParts (vals : Array UInt64) (stop cursor : Nat) : Option (List Part × Nat) :=
  let rec go (index : Nat) (parts : List Part) : Option (List Part × Nat) :=
    if index >= stop then some (parts.reverse, index)
    else
      let length := (vals.getD index 0).toNat
      if length == 0 then
        if index + 1 >= stop then none
        else go (index + 2) (.number (vals.getD (index + 1) 0).toNat :: parts)
      else
        if length > stop - (index + 1) then none
        else
          let byteWords := (List.range length).map fun offset => vals.getD (index + 1 + offset) 0
          if byteWords.any fun byte => byte > 255 then none
          else
            let key := byteWords.map fun byte => byte.toUInt8
            go (index + 1 + length) (.word key :: parts)
  termination_by stop - index
  if cursor > stop then none
  else go cursor []

private def readRequests (vals : Array UInt64) (cursor count inputCount : Nat) :
    Option (Array MRRequest × Nat) :=
  let rec go (next : Nat) (remaining : Nat) (requests : Array MRRequest) : Option (Array MRRequest × Nat) :=
    match remaining with
    | 0 => some (requests, next)
    | n + 1 =>
      if next + 2 > inputCount then none
      else
        let strictWord := vals.getD next 0
        if strictWord > 1 then none
        else
          let encodedLength := (vals.getD (next + 1) 0).toNat
          let start := next + 2
          if encodedLength > inputCount - start then none
          else
            let stop := start + encodedLength
            match readEncodedParts vals stop start with
            | none => none
            | some (parts, afterParts) =>
              if afterParts != stop then none
              else
                go stop n (requests.push ({ parts := parts, strict := strictWord == 1 } : MRRequest))
  termination_by remaining
  go cursor count (Array.mkEmpty count)

-- @describe word
def run (input : Input) : Result :=
  let vals := input.words
  let count := vals.size
  if count < 1 then ⟨0, 0⟩
  else
    let requestCount := (vals.getD 0 0).toNat
    if requestCount == 0 then ⟨0, 0⟩
    else
      match readRequests vals 1 requestCount count with
      | none => ⟨0, 0⟩
      | some (requests, afterRequests) =>
        if afterRequests != count then ⟨0, 0⟩
        else
          match mrSelect requests with
          | none => ⟨0, 0⟩
          | some position => ⟨1, position.toUInt64⟩

end ParserProofs.Runtime.MavenRequests
