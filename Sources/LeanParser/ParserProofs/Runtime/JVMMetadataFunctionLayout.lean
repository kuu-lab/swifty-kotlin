import ParserProofs.JVMMetadataFunctionLayout

namespace ParserProofs.Runtime.JVMMetadataFunctionLayout

open ParserProofs.JVMMetadataFunctionLayout

structure LayoutInput where
  contextCount : UInt64
  valueCount : UInt64
  hasReceiver : Bool
  isSuspend : Bool

structure LayoutResult where
  arity : UInt64
  flags : UInt64
  extensionAnnotation : Bool
  contextAnnotation : Bool
  argumentGroups : Array UInt64

-- @describe word
def run (input : LayoutInput) : LayoutResult :=
  ⟨(arity input.contextCount.toNat input.valueCount.toNat input.hasReceiver input.isSuspend).toUInt64,
   flags input.isSuspend, input.hasReceiver, input.contextCount != 0,
   ((argumentGroups input.hasReceiver input.isSuspend).map ArgumentGroup.code).toArray⟩

end ParserProofs.Runtime.JVMMetadataFunctionLayout
