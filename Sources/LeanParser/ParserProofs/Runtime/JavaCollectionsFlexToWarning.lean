import ParserProofs.JavaCollectionsPlatform

set_option warningAsError true

-- Each source is wrapped in `section` so a top-level `open` stays inside that source.

section
namespace ParserProofs.Runtime.JavaCollectionsFlex

structure DecisionInput where
  nullability : UInt8
  captured : UInt8

structure DecisionResult where
  shouldFlex : UInt8

-- @describe scalar ParserProofs.Runtime.JavaCollectionsFlex.run
def run (input : DecisionInput) : DecisionResult :=
  if ParserProofs.JavaCollectionsPlatform.shouldFlex input.nullability (input.captured == 1)
  then ⟨1⟩ else ⟨0⟩

end ParserProofs.Runtime.JavaCollectionsFlex
end

section
namespace ParserProofs.Runtime.JavaCollectionsSignature

structure ScanInput where
  methodAndArguments : ByteArray
  methodLength : UInt64

structure ScanResult where
  isPlatform : Bool

-- @describe word ParserProofs.Runtime.JavaCollectionsSignature.run
def run (input : ScanInput) : ScanResult :=
  ⟨ParserProofs.JavaCollectionsPlatform.isPlatformSignature
    input.methodAndArguments.toList input.methodLength.toNat⟩

end ParserProofs.Runtime.JavaCollectionsSignature
end

section
namespace ParserProofs.Runtime.JavaCollectionsWarning

structure ScanInput where
  arguments : ByteArray
  explicitCount : UInt64
  expectedCount : UInt64

structure ScanResult where
  shouldWarn : Bool

-- @describe word ParserProofs.Runtime.JavaCollectionsWarning.run
def run (input : ScanInput) : ScanResult :=
  ⟨ParserProofs.JavaCollectionsPlatform.shouldWarn
    input.arguments.toList input.explicitCount.toNat input.expectedCount.toNat⟩

end ParserProofs.Runtime.JavaCollectionsWarning
end
