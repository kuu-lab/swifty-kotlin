import ParserProofs.MavenVersion

namespace ParserProofs.Runtime.MavenVersionFFI

open ParserProofs.MavenVersion

@[extern "kswiftk_lean_maven_version_read_word"]
private opaque readWord (buffer index : USize) : UInt64

/-- Each part is either a zero header and a number, or a byte count and its UTF-8 bytes. -/
private def readParts (buffer size : USize) : Option (List Part) := do
  let count := size.toNat
  let mut index := 0
  let mut parts := []
  for _ in [:count] do
    if index == count then break
    let length := (readWord buffer (USize.ofNat index)).toNat
    index := index + 1
    if length == 0 then
      if index == count then return ← none
      parts := .number (readWord buffer (USize.ofNat index)).toNat :: parts
      index := index + 1
    else
      if length > count - index then return ← none
      let mut key := []
      for _ in [:length] do
        let byte := readWord buffer (USize.ofNat index)
        if byte > 255 then return ← none
        key := byte.toUInt8 :: key
        index := index + 1
      parts := .word key.reverse :: parts
  return parts.reverse

@[export kswiftk_lean_maven_version_compute]
def compute (left leftSize right rightSize : USize) : IO UInt64 := do
  let some leftParts := readParts left leftSize | return 18446744073709551615
  let some rightParts := readParts right rightSize | return 18446744073709551615
  return match compareVersion leftParts rightParts with
    | .lt => 0
    | .eq => 1
    | .gt => 2

end ParserProofs.Runtime.MavenVersionFFI
