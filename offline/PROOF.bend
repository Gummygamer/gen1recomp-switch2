import Base
import ./LAWS.bend as L
def L.no_missing_model(front, back): {==}
def L.no_missing_front(model, back):
  match model:
    case False{}: {==}
    case True{}: {==}
def L.no_missing_back(model, front):
  match model:
    case False{}: {==}
    case True{}:
      match front:
        case False{}: {==}
        case True{}: {==}
def L.valid_publish(): {==}
