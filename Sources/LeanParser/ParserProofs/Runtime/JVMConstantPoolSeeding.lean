import ParserProofs.JVMConstantPoolSeeding

namespace ParserProofs.Runtime.JVMConstantPoolSeeding

open ParserProofs.JVMConstantPoolSeeding

structure ScanInput where
  bytes : ByteArray

structure ScanResult where
  words : Array UInt64

def u64LE (value : Nat) : List UInt8 :=
  ((List.range 8).map fun index => UInt8.ofNat ((value / 256 ^ index) % 256))

def readU64LE (bytes : List UInt8) : Option (Nat × List UInt8) :=
  let head := bytes.take 8
  if head.length != 8 then
    none
  else
    let value := head.zipIdx.foldl (fun acc pair => acc + pair.1.toNat * 256 ^ pair.2) 0
    some (value, bytes.drop 8)

def parseEntries : Nat → List UInt8 → Option (List PoolEntry × List UInt8)
  | 0, rest => some ([], rest)
  | count + 1, rest =>
    match readU64LE rest with
    | none => none
    | some (length, afterLength) =>
      let entry := afterLength.take length
      if entry.length != length then
        none
      else
        match parseEntries count (afterLength.drop length) with
        | none => none
        | some (entries, final) => some (entry :: entries, final)

def encodeEntry : PoolEntry × Bool → List UInt8
  | (entry, indexed) =>
    u64LE entry.length ++ u64LE (if indexed then 1 else 0) ++ entry

def encodeEntries (entries : List PoolEntry) (flags : List Bool) : List UInt8 :=
  u64LE entries.length ++ (entries.zip flags).flatMap encodeEntry

def encodePlan : Option (List PoolEntry × List Bool) → List UInt8
  | some (entries, flags) => u64LE 1 ++ encodeEntries entries flags
  | none => u64LE 0

def packChunk (chunk : List UInt8) : UInt64 :=
  UInt64.ofNat (chunk.zipIdx.foldl (fun acc pair => acc + pair.1.toNat * 256 ^ pair.2) 0)

def packBytesLoop (remaining : List UInt8) (acc : Array UInt64) : Nat → Array UInt64
  | 0 => acc
  | fuel + 1 =>
    if remaining.isEmpty then
      acc
    else
      let chunk := remaining.take 8
      packBytesLoop (remaining.drop 8) (acc.push (packChunk chunk)) fuel

def packOutput (bytes : List UInt8) : Array UInt64 :=
  let packed := packBytesLoop bytes #[] (bytes.length / 8 + 1)
  #[UInt64.ofNat bytes.length] ++ packed

-- @describe word
def run (input : ScanInput) : ScanResult :=
  let bytes := input.bytes.toList
  let encoded :=
    match readU64LE bytes with
    | some (count, rest) =>
      match parseEntries count rest with
      | some (entries, _) => encodePlan (seedPlan entries)
      | none => encodePlan none
    | none => encodePlan none
  ⟨packOutput encoded⟩

end ParserProofs.Runtime.JVMConstantPoolSeeding
