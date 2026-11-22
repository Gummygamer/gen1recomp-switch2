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
