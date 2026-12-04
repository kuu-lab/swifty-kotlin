set_option warningAsError true

namespace ParserProofs.FNV1a64

def offsetBasis : UInt64 := 0xcbf29ce484222325
def prime : UInt64 := 0x100000001b3

def step (state : UInt64) (byte : UInt8) : UInt64 :=
  (state ^^^ byte.toUInt64) * prime

def fnv1a64 (state : UInt64) (bytes : Array UInt8) : UInt64 :=
  bytes.foldl step state

theorem fnv1a64_empty (state : UInt64) : fnv1a64 state #[] = state := rfl

theorem fnv1a64_cons (state : UInt64) (byte : UInt8) (rest : Array UInt8) :
    fnv1a64 state (#[byte] ++ rest) = fnv1a64 (step state byte) rest := by
  simp [fnv1a64]

theorem fnv1a64_append (state : UInt64) (left right : Array UInt8) :
    fnv1a64 state (left ++ right) = fnv1a64 (fnv1a64 state left) right := by
  simp [fnv1a64, Array.foldl_append]

end ParserProofs.FNV1a64
