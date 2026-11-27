import Base

def publish(model: Bool, front: Bool, back: Bool) -> Bool:
  model && (front && back)

# One large model resident at a time (native_model_slot.h).
type Slot is Data:
  SlotFree{}
  SlotImage{}
  SlotText{}

type SlotReq is Data:
  ReqOpenImage{}
  ReqOpenText{}
  ReqCloseImage{}
  ReqCloseText{}

def slot(s: Slot, r: SlotReq) -> Slot:
  match s:
    case SlotFree{}:
      match r:
        case ReqOpenImage{}: SlotImage{}
        case ReqOpenText{}: SlotText{}
        case ReqCloseImage{}: SlotFree{}
        case ReqCloseText{}: SlotFree{}
    case SlotImage{}:
      match r:
        case ReqOpenImage{}: SlotImage{}
        case ReqOpenText{}: SlotImage{}
        case ReqCloseImage{}: SlotFree{}
        case ReqCloseText{}: SlotImage{}
    case SlotText{}:
      match r:
        case ReqOpenImage{}: SlotImage{}
        case ReqOpenText{}: SlotText{}
        case ReqCloseImage{}: SlotText{}
        case ReqCloseText{}: SlotFree{}

# The text model must be unloaded before this transition.
def evicts(s: Slot, r: SlotReq) -> Bool:
  match s:
    case SlotFree{}: False{}
    case SlotImage{}: False{}
    case SlotText{}:
      match r:
        case ReqOpenImage{}: True{}
        case ReqOpenText{}: False{}
        case ReqCloseImage{}: False{}
        case ReqCloseText{}: False{}

# Where a creature's battle sprites come from (fakemon_pipeline.lua).
type Art is Data:
  ArtLocal{}
  ArtHosted{}
  ArtProcedural{}

def art(local_ready: Bool, has_double: Bool, local_ok: Bool, hosted: Bool) -> Art:
  match local_ready:
    case False{}:
      match hosted:
        case True{}: ArtHosted{}
        case False{}: ArtProcedural{}
    case True{}:
      match has_double:
        case False{}:
          match hosted:
            case True{}: ArtHosted{}
            case False{}: ArtProcedural{}
        case True{}:
          match local_ok:
            case True{}: ArtLocal{}
            case False{}:
              match hosted:
                case True{}: ArtHosted{}
                case False{}: ArtProcedural{}

# Which text model answers (Fakemon metadata, NPC chat).
type Route is Data:
  RouteLocal{}
  RouteHosted{}
  RouteRefuse{}

def route(local_text: Bool, api_key: Bool) -> Route:
  match local_text:
    case True{}: RouteLocal{}
    case False{}:
      match api_key:
        case True{}: RouteHosted{}
        case False{}: RouteRefuse{}

# ---------------------------------------------------------------------------
# Switch 2 GPU health, shared by the text (Dory) and image bridges through
# native_gpu.h. OunceVK gives each GPU channel a 1000 ms timeout; work that
# overruns it loses the Vulkan device ("device lost"), so a GPU problem must
# never stop a model from answering: the CPU takes over.

type Device is Data:
  DevGpu{}
  DevCpu{}

# Per-build state kept on the SD card (models/gpu-state): a GPU fault seen by
# this build, and GPU attempts that started but never finished (the process
# crashed, hung or was closed while the GPU was working).
type GpuState is Data:
  GpuState{failed: Bool, unfinished: Nat}

type GpuEvent is Data:
  EvStart{}
  EvFinish{}
  EvFault{}

def gpu_fresh() -> GpuState:
  GpuState{False{}, 0n}

def gpu_next(s: GpuState, e: GpuEvent) -> GpuState:
  match s:
    case GpuState{failed, unfinished}:
      match e:
        case EvStart{}: GpuState{failed, 1n+unfinished}
        case EvFinish{}: GpuState{failed, 0n}
        case EvFault{}: GpuState{True{}, unfinished}

def gpu_failed(s: GpuState) -> Bool:
  match s:
    case GpuState{failed, unfinished}: failed

def gpu_unfinished(s: GpuState) -> Nat:
  match s:
    case GpuState{failed, unfinished}: unfinished

# Three unfinished GPU attempts are taken as a GPU that hangs or crashes.
def gpu_strikes_left(unfinished: Nat) -> Bool:
  match unfinished:
    case 0n: True{}
    case 1n+a:
      match a:
        case 0n: True{}
        case 1n+b:
          match b:
            case 0n: True{}
            case 1n+c: False{}

def device_of(left: Bool) -> Device:
  match left:
    case True{}: DevGpu{}
    case False{}: DevCpu{}

# manual: a models/*.cpu-only file; present: Vulkan lists a GPU.
def device(manual: Bool, present: Bool, failed: Bool, unfinished: Nat) -> Device:
  match manual:
    case True{}: DevCpu{}
    case False{}:
      match present:
        case False{}: DevCpu{}
        case True{}:
          match failed:
            case True{}: DevCpu{}
            case False{}:
              device_of(gpu_strikes_left(unfinished))

# What a bridge does once a request has run on a device.
type Outcome is Data:
  OutOk{}
  OutFault{}

type Action is Data:
  ActDone{}
  ActRetryCpu{}
  ActFail{}

def after(d: Device, o: Outcome) -> Action:
  match d:
    case DevGpu{}:
      match o:
        case OutOk{}: ActDone{}
        case OutFault{}: ActRetryCpu{}
    case DevCpu{}:
      match o:
        case OutOk{}: ActDone{}
        case OutFault{}: ActFail{}

def is_retry(a: Action) -> Bool:
  match a:
    case ActDone{}: False{}
    case ActRetryCpu{}: True{}
    case ActFail{}: False{}

# GPU work per Vulkan submission. Units: MFLOP, ms. The worst-case rate is an
# assumption, not a measurement: 10% of the Switch 2 GPU's handheld peak
# (1536 CUDA cores at 561 MHz, about 1.7 TFLOPS FP32).
def channel_timeout_ms() -> U32:
  1000

def worst_mflop_per_ms() -> U32:
  170

def safety_margin() -> U32:
  4

# GGML_VK_MAX_SUBMIT_FLOPS (offline/ggml-vulkan-submit.patch), in MFLOP.
def submit_cap_mflop() -> U32:
  8000

# Tokens per GPU micro-batch while Dory reads a prompt (n_ubatch).
def text_ubatch() -> U32:
  64

def ceil_div(+a: U32, +b: U32) -> U32:
  ((a + b - 1) / b : U32)

# Dory 1.0 4B (GGUF metadata): the largest single operation per token is its
# feed-forward matmul (2 x 2560 x 7168); attention over the 4096-token context
# (2 x 4096 x 16 heads x 256) is smaller. MFLOP per micro-batch, rounded up.
# Per-token kFLOP first, so no product leaves U32 while the micro-batch stays
# within text_ubatch_in_range (LAWS.bend).
def text_node_mflop() -> U32:
  ceil_div((text_ubatch() * ceil_div((2 * 2560 * 7168 : U32), 1000) : U32), 1000)

def text_attention_mflop() -> U32:
  ceil_div((text_ubatch() * ceil_div((2 * 4096 * 16 * 256 : U32), 1000) : U32), 1000)

# Sprite model at the 512-pixel canvas (64 x 64 latent = 4096 tokens, 320
# channels at full resolution): flash attention (QK and PV, 4 t^2 c) and the
# 3x3 convolution (2 hw 9 c c) are its largest single operations.
def image_attention_mflop() -> U32:
  (ceil_div((4 * 4096 * 4096 / 1000 : U32), 1000) * 320 : U32)

def image_conv_mflop() -> U32:
  (ceil_div((2 * 4096 * 9 * 320 : U32), 1000) * 320 / 1000 + 1 : U32)

# One submission holds at most the cap plus the operation that crossed it.
def submit_fits(+node: U32) -> Bool:
  ((submit_cap_mflop() + node) * safety_margin() <= channel_timeout_ms() * worst_mflop_per_ms() : U32)

# ---------------------------------------------------------------------------
# Fakemon scheduling (fakemon/main.lua). Lower rank runs first: the map the
# player stands on, and a map's first creature (which turns its wild
# encounters into Fakemon) before anyone's second.
def job_rank(current: Bool, first: Bool) -> Nat:
  match current:
    case True{}:
      match first:
        case True{}: 0n
        case False{}: 1n
    case False{}:
      match first:
        case True{}: 2n
        case False{}: 3n

# Creatures generated for other maps that a map borrows on entry (at most two).
def reuse_target(others: Nat) -> Nat:
  match others:
    case 0n: 0n
    case 1n+a:
      match a:
        case 0n: 1n
        case 1n+b: 2n

# A wild encounter becomes a Fakemon whenever the map's pool is not empty.
def wild_fakemon(own: Nat, reused: Nat) -> Bool:
  match own:
    case 1n+a: True{}
    case 0n:
      match reused:
        case 0n: False{}
        case 1n+b: True{}
