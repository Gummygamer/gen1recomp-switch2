import Base
import ./Policy.bend as P
law no_missing_model:
  for front: Bool
  for back: Bool
  {P.publish(False{}, front, back) == False{} : Bool}
law no_missing_front:
  for model: Bool
  for back: Bool
  {P.publish(model, False{}, back) == False{} : Bool}
law no_missing_back:
  for model: Bool
  for front: Bool
  {P.publish(model, front, False{}) == False{} : Bool}
law valid_publish:
  {P.publish(True{}, True{}, True{}) == True{} : Bool}

# Model residency: the image model can always start; it never shares memory
# with the text model, which never preempts it; each side frees only its own.
law image_open_always_gets_slot:
  for s: P.Slot
  {P.slot(s, P.ReqOpenImage{}) == P.SlotImage{} : P.Slot}
law text_never_preempts_image:
  {P.slot(P.SlotImage{}, P.ReqOpenText{}) == P.SlotImage{} : P.Slot}
law text_opens_when_no_image:
  {P.slot(P.SlotFree{}, P.ReqOpenText{}) == P.SlotText{} : P.Slot}
law text_reopen_keeps_slot:
  {P.slot(P.SlotText{}, P.ReqOpenText{}) == P.SlotText{} : P.Slot}
law image_close_frees_only_image:
  {P.slot(P.SlotImage{}, P.ReqCloseImage{}) == P.SlotFree{} : P.Slot}
law text_close_frees_only_text:
  {P.slot(P.SlotText{}, P.ReqCloseText{}) == P.SlotFree{} : P.Slot}
law image_close_keeps_text:
  {P.slot(P.SlotText{}, P.ReqCloseImage{}) == P.SlotText{} : P.Slot}
law text_close_keeps_image:
  {P.slot(P.SlotImage{}, P.ReqCloseText{}) == P.SlotImage{} : P.Slot}
law closing_image_when_free_is_noop:
  {P.slot(P.SlotFree{}, P.ReqCloseImage{}) == P.SlotFree{} : P.Slot}
law closing_text_when_free_is_noop:
  {P.slot(P.SlotFree{}, P.ReqCloseText{}) == P.SlotFree{} : P.Slot}

# Eviction happens exactly when the image model replaces the text model.
law evicts_text_for_image:
  {P.evicts(P.SlotText{}, P.ReqOpenImage{}) == True{} : Bool}
law no_eviction_when_free:
  for r: P.SlotReq
  {P.evicts(P.SlotFree{}, r) == False{} : Bool}
law no_eviction_when_image:
  for r: P.SlotReq
  {P.evicts(P.SlotImage{}, r) == False{} : Bool}
law opening_text_never_evicts:
  for s: P.Slot
  {P.evicts(s, P.ReqOpenText{}) == False{} : Bool}

# Artwork: local only with a body double and a successful local run; hosted
# art next when configured; procedural art only as the last resort.
law local_success_is_used:
  for hosted: Bool
  {P.art(True{}, True{}, True{}, hosted) == P.ArtLocal{} : P.Art}
law no_local_without_double_hosted:
  for ready: Bool
  for ok: Bool
  {P.art(ready, False{}, ok, True{}) == P.ArtHosted{} : P.Art}
law no_local_without_double_procedural:
  for ready: Bool
  for ok: Bool
  {P.art(ready, False{}, ok, False{}) == P.ArtProcedural{} : P.Art}
law no_local_without_model_hosted:
  for double: Bool
  for ok: Bool
  {P.art(False{}, double, ok, True{}) == P.ArtHosted{} : P.Art}
law no_local_without_model_procedural:
  for double: Bool
  for ok: Bool
  {P.art(False{}, double, ok, False{}) == P.ArtProcedural{} : P.Art}
law failed_local_prefers_hosted:
  {P.art(True{}, True{}, False{}, True{}) == P.ArtHosted{} : P.Art}
law failed_local_without_hosted_is_procedural:
  {P.art(True{}, True{}, False{}, False{}) == P.ArtProcedural{} : P.Art}

# Text: the on-device model always answers first (nothing goes to the
# network); hosted NIM only with a key; otherwise the request is refused.
law local_text_first:
  for key: Bool
  {P.route(True{}, key) == P.RouteLocal{} : P.Route}
law hosted_needs_key:
  {P.route(False{}, False{}) == P.RouteRefuse{} : P.Route}
law hosted_with_key:
  {P.route(False{}, True{}) == P.RouteHosted{} : P.Route}
