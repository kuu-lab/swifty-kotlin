import ParserProofs.CompilerPluginSelectionPlans
import ParserProofs.Runtime.DescriptionTransport

set_option warningAsError true

namespace ParserProofs.Runtime.ParcelMethodSelection

open ParserProofs.ParcelMethodSelection

structure ScanInput where
  bytes : ByteArray

structure ScanResult where
  words : Array UInt64

def readU64 (bytes : List UInt8) (pos : Nat) : Nat :=
  ((bytes.drop pos).take 8).zipIdx.foldl (fun acc pair => acc + pair.1.toNat * 256 ^ pair.2) 0

-- @describe word ParserProofs.Runtime.ParcelMethodSelection.run
def run (input : ScanInput) : ScanResult :=
  let bytes := input.bytes.toList
  if bytes.length != 24 then
    ⟨#[0]⟩
  else
    ⟨#[UInt64.ofNat (choose (readU64 bytes 0) (readU64 bytes 8) (readU64 bytes 16))]⟩

end ParserProofs.Runtime.ParcelMethodSelection

namespace ParserProofs.Runtime.ParcelizeEligibility

open ParserProofs.ParcelizeEligibility
open ParserProofs.Runtime.DescriptionTransport (readU64 readString readMany)

structure ScanInput where
  bytes : ByteArray

structure ScanResult where
  words : Array UInt64

def readNode (bytes : ByteArray) (pos : Nat) : Option (GraphNode × Nat) := do
  let (fqName, next) ← readString bytes pos
  let (simpleName, next) ← readString bytes next
  let (edgeCount, next) ← readU64 bytes next
  let (edges, next) ← readMany (readU64 bytes) edgeCount next
  some (⟨fqName, simpleName, edges⟩, next)

def parseInput (bytes : ByteArray) : Option (Bool × Bool × Nat × List GraphNode) := do
  let (kind, next) ← readU64 bytes 0
  let (inner, next) ← readU64 bytes next
  let (origin, next) ← readU64 bytes next
  let (nodeCount, next) ← readU64 bytes next
  let (nodes, finish) ← readMany (readNode bytes) nodeCount next
  if finish == bytes.size then some (kind == 1, inner != 0, origin, nodes) else none

-- @describe word ParserProofs.Runtime.ParcelizeEligibility.run
def run (input : ScanInput) : ScanResult :=
  match parseInput input.bytes with
  | none => ⟨#[0]⟩
  | some (isClass, isInner, origin, nodes) =>
    ⟨#[UInt64.ofNat (decide isClass isInner origin nodes)]⟩

end ParserProofs.Runtime.ParcelizeEligibility
