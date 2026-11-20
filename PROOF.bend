import Base
import ./LAWS.bend as L

def L.no_unknown_file(verified, absent): {==}
def L.no_unverified_file(known, absent):
  match known:
    case False{}: {==}
    case True{}: {==}
def L.no_overwrite(known, verified):
  match known:
    case False{}: {==}
    case True{}:
      match verified:
        case False{}: {==}
        case True{}: {==}
def L.install_verified_new_file(): {==}
