namespace ParserProofs.FlowCollectRouting

structure Input where
  operation : UInt64
  argumentCount : UInt64
  hasFlowHandle : Bool
  hasRealDeclaration : Bool
  deriving Repr, DecidableEq

structure Plan where
  target : UInt64
  argumentLayout : UInt64
  deriving Repr, DecidableEq

def noRewrite : Plan := ⟨0, 0⟩

def collectTarget : UInt64 := 1
def collectLatestTarget : UInt64 := 2

def appendEnvironment : UInt64 := 1
def preserveArguments : UInt64 := 2
def receiverAndDefaultEnvironment : UInt64 := 3

def directCollect : UInt64 := 0
def directCollectLatest : UInt64 := 1
def runtimeCollect : UInt64 := 2
def runtimeCollectLatest : UInt64 := 3
def memberCollect : UInt64 := 4
def memberCollectLatest : UInt64 := 5

def route (input : Input) : Plan :=
  if !input.hasFlowHandle then noRewrite
  else if input.operation == directCollect then
    if input.hasRealDeclaration then noRewrite
    else if input.argumentCount == 2 then ⟨collectTarget, appendEnvironment⟩
    else if input.argumentCount == 3 then ⟨collectTarget, preserveArguments⟩
    else noRewrite
  else if input.operation == directCollectLatest then
    if input.hasRealDeclaration then noRewrite
    else if input.argumentCount == 2 then ⟨collectLatestTarget, appendEnvironment⟩
    else if input.argumentCount == 3 then ⟨collectLatestTarget, preserveArguments⟩
    else noRewrite
  else if input.operation == runtimeCollect then
    if input.argumentCount == 2 then ⟨collectTarget, appendEnvironment⟩
    else if input.argumentCount == 3 then ⟨collectTarget, preserveArguments⟩
    else noRewrite
  else if input.operation == runtimeCollectLatest then
    if input.argumentCount == 2 then ⟨collectLatestTarget, appendEnvironment⟩
    else if input.argumentCount == 3 then ⟨collectLatestTarget, preserveArguments⟩
    else noRewrite
  else if input.operation == memberCollect then
    if input.hasRealDeclaration then noRewrite
    else if input.argumentCount == 1 then ⟨collectTarget, receiverAndDefaultEnvironment⟩
    else noRewrite
  else if input.operation == memberCollectLatest then
    if input.hasRealDeclaration then noRewrite
    else if input.argumentCount == 1 then ⟨collectLatestTarget, receiverAndDefaultEnvironment⟩
    else noRewrite
  else noRewrite

theorem missingFlowHandleDoesNotRewrite (input : Input) (missing : input.hasFlowHandle = false) :
    route input = noRewrite := by
  simp [route, missing]

theorem sourceDeclaredCollectDoesNotRewrite (argumentCount : UInt64) :
    route ⟨directCollect, argumentCount, true, true⟩ = noRewrite := by
  simp [route, directCollect]

theorem sourceDeclaredCollectLatestDoesNotRewrite (argumentCount : UInt64) :
    route ⟨directCollectLatest, argumentCount, true, true⟩ = noRewrite := by
  simp [route, directCollectLatest]

theorem sourceDeclaredMemberCollectDoesNotRewrite :
    route ⟨memberCollect, 1, true, true⟩ = noRewrite := by
  decide

theorem sourceDeclaredMemberCollectLatestDoesNotRewrite :
    route ⟨memberCollectLatest, 1, true, true⟩ = noRewrite := by
  decide

theorem unsupportedCollectArityDoesNotRewrite :
    route ⟨directCollect, 4, true, false⟩ = noRewrite := by
  decide

theorem explicitRuntimeCollectIgnoresSourceShadow :
    route ⟨runtimeCollect, 2, true, true⟩ = ⟨collectTarget, appendEnvironment⟩ := by
  decide

end ParserProofs.FlowCollectRouting
