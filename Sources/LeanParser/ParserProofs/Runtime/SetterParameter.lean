namespace ParserProofs.Runtime.SetterParameter

private inductive HeaderToken where
  | other | openParen | closeParen | openBracket | closeBracket | colon | name
  deriving BEq

private def classify : UInt64 → HeaderToken
  | 1 => .openParen
  | 2 => .closeParen
  | 3 => .openBracket
  | 4 => .closeBracket
  | 5 => .colon
  | 6 => .name
  | _ => .other

structure ScanInput where
  tokens : Array UInt64

structure ScanResult where
  name : UInt64
  missingType : UInt64
  modifierPrefix : Array UInt64
  deriving DecidableEq, Repr

-- @describe word
def run (input : ScanInput) : ScanResult := Id.run do
  let tokens := input.tokens
  let some opening := tokens.findIdx? (fun token => classify token == .openParen)
    | return ⟨0, 0, #[]⟩
  let mut depth : Int := 0
  let mut name : UInt64 := 0
  let mut missingType : UInt64 := 0
  let mut nameZone : Array UInt64 := #[]
  let mut modifierCount := 0
  for index in [opening + 1:tokens.size] do
    let token := classify tokens[index]!
    if depth == 0 && token == .closeParen then
      break
    match token with
    | .openParen | .openBracket => depth := depth + 1
    | .closeParen | .closeBracket => depth := depth - 1
    | _ => pure ()
    if depth == 0 then
      if token == .colon then
        match tokens[index + 1]? with
        | none => missingType := (index + 1).toUInt64
        | some next =>
          if classify next == .closeParen then
            missingType := (index + 2).toUInt64
        break
      let position := (index + 1).toUInt64
      if token == .name then
        name := position
        modifierCount := nameZone.size
      nameZone := nameZone.push position
  return ⟨name, missingType, if name == 0 then nameZone else nameZone.extract 0 modifierCount⟩

end ParserProofs.Runtime.SetterParameter
