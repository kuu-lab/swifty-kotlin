import ParserProofs.RequiresOptInArguments

namespace ParserProofs.Runtime.RequiresOptInArguments

open ParserProofs.RequiresOptInArguments

structure ScanInput where
  bytes : ByteArray

structure ScanResult where
  messageIndex : UInt64
  isWarning : Bool

private def decodeArgument (row : String) : Argument :=
  match row.front.toNat with
  | 1 => .positional (row.drop 1).copy
  | 2 => .namedMessage
  | 3 => .namedLevel (row.drop 1).copy
  | _ => .ignored

-- @describe word
def run (input : ScanInput) : ScanResult :=
  let records := (String.fromUTF8? input.bytes).getD ""
  let arguments := (records.splitOn (String.singleton (Char.ofNat 0))).map decodeArgument
  let (messageIndex, level) := select arguments
  ⟨UInt64.ofNat ((messageIndex.map (· + 1)).getD 0), decide (level = .warning)⟩

end ParserProofs.Runtime.RequiresOptInArguments
