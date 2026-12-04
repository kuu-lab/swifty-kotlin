import ParserProofs.MavenRequests

/-!
FFI wrapper for Maven version-request aggregation.

Input layout: `[requestCount, request...]` where each request is
`[strictFlag, encodedLength, encodedPartWord...]`. `encodedPartWord` uses the
same self-delimiting encoding as `MavenVersionFFI`: zero plus a numeric value,
or a byte count followed by UTF-8 bytes. Output is one word, the selected
arrival-order request position.
-/
namespace ParserProofs.Runtime.MavenRequestsFFI

open ParserProofs.MavenVersion
open ParserProofs.MavenRequests

@[extern "kswiftk_lean_maven_requests_read"]
opaque readWord (context : USize) (index : UInt64) : UInt64

@[extern "kswiftk_lean_maven_requests_write"]
opaque writeWord (context : USize) (word : UInt64) : IO Unit

private def readEncodedParts (context : USize) (stop cursor : Nat) : Option (List Part × Nat) := do
  let mut index := cursor
  let mut parts : List Part := []
  for _ in [:stop - cursor] do
    if index == stop then break
    guard (index < stop)
    let length := (readWord context index.toUInt64).toNat
    index := index + 1
    if length == 0 then
      guard (index < stop)
      parts := .number (readWord context index.toUInt64).toNat :: parts
      index := index + 1
    else
      guard (length ≤ stop - index)
      let mut key : List UInt8 := []
      for _ in [:length] do
        let byte := readWord context index.toUInt64
        guard (byte ≤ 255)
        key := byte.toUInt8 :: key
        index := index + 1
      parts := .word key.reverse :: parts
  guard (index == stop)
  return (parts.reverse, index)

private def readRequests (context : USize) (inputCount cursor count : Nat) :
    Option (Array MRRequest × Nat) := do
  let mut requests := Array.mkEmpty count
  let mut next := cursor
  for _ in [:count] do
    guard (next + 2 ≤ inputCount)
    let strictWord := readWord context next.toUInt64
    guard (strictWord ≤ 1)
    let encodedLength := (readWord context (next + 1).toUInt64).toNat
    let start := next + 2
    guard (encodedLength ≤ inputCount - start)
    let stop := start + encodedLength
    let some (parts, afterParts) := readEncodedParts context stop start | return ← none
    guard (afterParts == stop)
    requests := requests.push ({ parts := parts, strict := strictWord == 1 } : MRRequest)
    next := stop
  return (requests, next)

@[export kswiftk_lean_maven_requests_compute]
def compute (context : USize) (inputCount : UInt64) : IO UInt64 := do
  let failure : UInt64 := 18446744073709551615
  let count := inputCount.toNat
  if count < 1 then
    return failure
  let requestCount := (readWord context 0).toNat
  if requestCount == 0 then
    return failure
  let some (requests, afterRequests) := readRequests context count 1 requestCount | return failure
  if afterRequests != count then
    return failure
  match mrSelect requests with
  | none => return failure
  | some position =>
    writeWord context position.toUInt64
    return 1

end ParserProofs.Runtime.MavenRequestsFFI
