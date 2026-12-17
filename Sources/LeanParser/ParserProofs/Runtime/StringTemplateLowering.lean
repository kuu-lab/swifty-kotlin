import ParserProofs.StringLiteralToTemplate

namespace ParserProofs.Runtime.StringTemplateLowering

open ParserProofs.StringTemplateLowering

structure ScanInput where
  bytes : ByteArray

structure ScanResult where
  words : Array UInt64

-- @describe word
def run (input : ScanInput) : ScanResult := ⟨(plan input.bytes).foldl (fun words step =>
  match step with
  | .literal index => words.push 0 |>.push (UInt64.ofNat index)
  | .interpolate index => words.push 1 |>.push (UInt64.ofNat index)
  | .empty => words.push 2 |>.push 0
  | .useFirst => words.push 3 |>.push 0
  | .concatenate right => words.push 4 |>.push (UInt64.ofNat right)) #[]⟩

end ParserProofs.Runtime.StringTemplateLowering
