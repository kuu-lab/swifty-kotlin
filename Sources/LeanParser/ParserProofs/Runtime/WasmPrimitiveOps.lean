namespace ParserProofs.Runtime.WasmPrimitiveOps

structure Input where
  operations : Array UInt64

structure Result where
  words : Array UInt64

def plan : UInt64 → UInt64
  | 0 => 0x7c
  | 1 => 0x7d
  | 2 => 0x7e
  | 3 => 0x7f
  | 4 => 0x81
  | 5 => 0x151
  | 6 => 0x152
  | 7 => 0x153
  | 8 => 0x157
  | 9 => 0x155
  | 10 => 0x159
  | 11 => 0x83
  | 12 => 0x84
  | 13 => 0x150
  | 14 => 0x200
  | 15 => 0x37d
  | _ => 0x400

-- @describe word
def run (input : Input) : Result := ⟨input.operations.map plan⟩

end ParserProofs.Runtime.WasmPrimitiveOps
