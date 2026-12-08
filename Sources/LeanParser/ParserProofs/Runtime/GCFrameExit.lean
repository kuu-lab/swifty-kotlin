/-
Record-shaped GC frame exit plan for the generated word binding.
-/
import ParserProofs.GCFrameExitPlan

namespace ParserProofs.Runtime.GCFrameExit

structure Input where
  rootFrameInstalled : UInt8
  handoffReturn : UInt8
  exceptional : UInt8

structure Result where
  exitCount : UInt64
  handoffPending : UInt8
  events : Array UInt64

def eventCode : ParserProofs.GCFrameExitPlan.FrameExitEvent → UInt64
  | .frameLeave => 0
  | .shadowPop => 1
  | .stackTraceExit => 2
  | .returnValue => 3

-- @describe word
def run (input : Input) : Result :=
  let plan := ParserProofs.GCFrameExitPlan.plan (input.rootFrameInstalled != 0) (input.handoffReturn != 0) (input.exceptional != 0)
  ⟨UInt64.ofNat plan.rootFrameExitCount,
   if plan.handoffPendingRoot then 1 else 0,
   (plan.events.map eventCode).toArray⟩

end ParserProofs.Runtime.GCFrameExit
