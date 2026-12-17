namespace ParserProofs.Runtime.JVMSignatureVariables

structure ScanInput where
  -- One token per Swift Character; non-ASCII graphemes are opaque.
  tokens : ByteArray
  parameterCount : UInt64

structure ScanResult where
  valid : Bool
  -- (position, name start, name end) triples. The return position is parameterCount.
  ranges : Array UInt64
  deriving BEq, Repr

private def find (tokens : ByteArray) (start stop : Nat) (token : UInt8) : Option Nat := Id.run do
  for i in [start:stop] do
    if tokens[i]! == token then return some i
  return none

private def skipType (tokens : ByteArray) (start stop : Nat) : Option (Nat × Bool) := Id.run do
  let mut pos := start
  for i in [start:stop] do
    if tokens[i]! != '['.toUInt8 then break
    pos := i + 1
  if pos >= stop then return none
  let tag := Char.ofNat tokens[pos]!.toNat
  if tag == 'T' then
    let some last := find tokens (pos + 1) stop ';'.toUInt8 | return none
    return some (last + 1, pos == start)
  if tag == 'L' then
    let mut depth : Int := 0
    for i in [pos+1:stop] do
      match Char.ofNat tokens[i]!.toNat with
      | '<' => depth := depth + 1
      | '>' => depth := depth - 1
      | ';' => if depth == 0 then return some (i + 1, false)
      | _ => pure ()
    return none
  if "BCDFIJSZV".contains tag then return some (pos + 1, false)
  return none

-- @describe word
def run (input : ScanInput) : ScanResult := Id.run do
  let tokens := input.tokens
  if tokens.size == 0 || tokens[0]! == '<'.toUInt8 then return ⟨false, #[]⟩
  let some left := find tokens 0 tokens.size '('.toUInt8 | return ⟨false, #[]⟩
  let some right := find tokens (left + 1) tokens.size ')'.toUInt8 | return ⟨false, #[]⟩
  let count := input.parameterCount.toNat
  if count > right - left - 1 then return ⟨false, #[]⟩
  let mut pos := left + 1
  let mut ranges := #[]
  for i in [:count+1] do
    if i == count then
      if pos != right then return ⟨false, #[]⟩
      pos := right + 1
    let stop := if i == count then tokens.size else right
    let some (next, variableType) := skipType tokens pos stop | return ⟨false, #[]⟩
    if variableType then
      ranges := ((ranges.push i.toUInt64).push (pos + 1).toUInt64).push (next - 1).toUInt64
    pos := next
  return ⟨true, ranges⟩

end ParserProofs.Runtime.JVMSignatureVariables
