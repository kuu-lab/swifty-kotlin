set_option warningAsError true

namespace ParserProofs.GCFrameExitPlan

inductive FrameExitEvent where
  | frameLeave
  | shadowPop
  | stackTraceExit
  | returnValue
  deriving BEq, DecidableEq, Repr

structure FrameExitPlan where
  rootFrameExitCount : Nat
  handoffPendingRoot : Bool
  events : List FrameExitEvent

def frameExitEvents (rootFrameInstalled : Bool) : List FrameExitEvent :=
  (if rootFrameInstalled then [.frameLeave] else []) ++
    [.shadowPop, .stackTraceExit, .returnValue]

def plan (rootFrameInstalled handoffReturn exceptional : Bool) : FrameExitPlan :=
  let _ := exceptional
  { rootFrameExitCount := if rootFrameInstalled then 1 else 0,
    handoffPendingRoot := handoffReturn,
    events := frameExitEvents rootFrameInstalled }

theorem events_shape (rootFrameInstalled handoffReturn exceptional : Bool) :
    (plan rootFrameInstalled handoffReturn exceptional).events = frameExitEvents rootFrameInstalled := rfl

theorem frame_leave_count_matches_exit_count (rootFrameInstalled handoffReturn exceptional : Bool) :
    (plan rootFrameInstalled handoffReturn exceptional).events.count .frameLeave =
      (plan rootFrameInstalled handoffReturn exceptional).rootFrameExitCount := by
  cases rootFrameInstalled <;> rfl

theorem frame_leave_before_shadow_pop (handoffReturn exceptional : Bool) :
    (plan true handoffReturn exceptional).events.idxOf .frameLeave <
      (plan true handoffReturn exceptional).events.idxOf .shadowPop := by
  native_decide +revert

theorem shadow_pop_before_return (rootFrameInstalled handoffReturn exceptional : Bool) :
    (plan rootFrameInstalled handoffReturn exceptional).events.idxOf .shadowPop <
      (plan rootFrameInstalled handoffReturn exceptional).events.idxOf .returnValue := by
  cases rootFrameInstalled <;> native_decide +revert

theorem root_frame_exit_count_matches_frame_presence (rootFrameInstalled handoffReturn exceptional : Bool) :
    (plan rootFrameInstalled handoffReturn exceptional).rootFrameExitCount =
      (if rootFrameInstalled then 1 else 0) := by
  cases rootFrameInstalled <;> rfl

theorem handoff_flag_is_input (rootFrameInstalled handoffReturn exceptional : Bool) :
    (plan rootFrameInstalled handoffReturn exceptional).handoffPendingRoot = handoffReturn := rfl

theorem exceptional_paths_share_events (rootFrameInstalled handoffReturn : Bool) :
    (plan rootFrameInstalled handoffReturn true).events =
      (plan rootFrameInstalled handoffReturn false).events := rfl

end ParserProofs.GCFrameExitPlan
