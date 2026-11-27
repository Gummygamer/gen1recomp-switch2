function word_to_u32(w) {
  let x = 0;
  for (let i = 0; w.$ === "WCon"; i++) {
    x |= Number(w.head) << i;
    w = w.tail;
  }
  return x >>> 0;
}

function u32_to_word(x) {
  let w = {$: "WNil"};
  for (let i = 31; i >= 0; i--) {
    w = {$: "WCon", head: ((x >>> i) & 1) === 1, tail: w};
  }
  return w;
}

function cmp_new(a, b) {
  return {$: a < b ? "LT" : a === b ? "EQ" : "GT"};
}

function tup_new(a, b) {
  return {$: "Tuple", fst: a, snd: b};
}

function nat_divmod(a, b) {
  return tup_new(b && Math.trunc(a / b), b ? a % b : a);
}

function nat_chk(n) {
  if (n > 281474976710655) {
    throw "bend: a Nat past the largest immediate 2^48-1";
  }
  return n;
}

function nat_in(n) {
  if (!Number.isInteger(n) || n < 0 || n > 2 ** 53) {
    throw "bend: expected a Nat host number: an integer from 0 to 2^53";
  }
  return n;
}

function f32_show(x) {
  let s = "nan";
  for (let p = 1; x === x && p <= 9 && f32_round(s) !== x; p += 1) {
    s = String(Number(x.toExponential(p - 1)));
  }
  return (Object.is(x, -0) ? "-0" : s).replace("Infinity", "inf");
}

function f32_bits(x) {
  return new Uint32Array(new Float32Array([x]).buffer)[0];
}

function f32_from_bits(u) {
  return new Float32Array(new Uint32Array([u]).buffer)[0];
}

function f32_read(s) {
  const re = /^[\t\n\v\f\r ]*[+-]?((\d+(?:\.\d*)?|\.\d+)(e[+-]?\d+)?|inf(inity)?|nan)$/i;
  return re.test(s) ? {$: "Some", value: f32_round(
    s.replace(/inf\w*/i, "Infinity"))} : {$: "None"};
}

const f32_round = function f32_round(s) {
  const d = Number(s);
  const a = Math.abs(d);
  const f = Math.fround(a);
  const g = 2 * a - Math.min(f, 2 ** 128);
  if (g === f || Math.fround(g) !== g || g === Infinity) {
    return Math.sign(d) * f;
  }
  let k = 0;
  while (a * 2 ** k % 1 !== 0) {
    k += 1;
  }
  const [, i, r, e] = /(\d*)\.?(\d*)(?:e([+-]?\d+))?$/i.exec(s);
  const n = Number(e ?? 0) - r.length;
  const x = BigInt(i + r) * 2n ** BigInt(k) * 10n ** BigInt(Math.max(n, 0));
  const y = BigInt(a * 2 ** k) * 10n ** BigInt(Math.max(-n, 0));
  return Math.sign(d) * (x === y || x > y !== g > f ? f : g);
};

const char_new = function char_new(c) {
  return c < 55296 || c >= 57344 && c <= 1114111 ? String.fromCodePoint(c) : String.fromCharCode(56320, c >>> 22, c >>> 11 & 2047, c & 2047);
};

function char_len(s, at = 0) {
  return s[at] === "\uDC00" ? 4 : s.codePointAt(at) > 0xFFFF ? 2 : 1;
}

function char_code(s) {
  return s.length < 4 ? s.codePointAt(0)
    : (s.charCodeAt(1) << 22 | s.charCodeAt(2) << 11 | s.charCodeAt(3)) >>> 0;
}

function string_contains(s, p) {
  // A match starts at a Char, not inside a packed U32 code.
  for (let at = 0; at <= s.length; at += char_len(s, at)) {
    if (s.startsWith(p, at)) {
      return true;
    }
  }
  return false;
}

function str_out(s) {
  return s.replace(/\uDC00[^]{3}/gu, "\uFFFD");
}

function str_in(s) {
  return s.replace(/\p{Cs}/gu, "\uFFFD");
}

// Array
// =====

function array_new(d, v, lgs) {
  if (d > 31 - lgs) {
    throw "bend: an array past the deepest block class 31 (depth + log2 words per cell)";
  }
  return Array(2 ** d).fill(v);
}

function array_node(a, b) {
  if (a.length !== b.length) {
    throw "bend: runtime fail-stop";
  }
  return a.concat(b);
}

function array_rmw(a, i, f) {
  const old = a[i %= a.length];
  a[i] = f(old);
  return tup_new(a, old);
}

// Run
// ===

function run_tail(f, x) {
  return {$: "$JMP", f: f.j?.f === f ? f.j : f, x};
}

function run_clo(j) {
  const f = (x) => run_loop(j(x));
  f.j = j;
  j.f = f;
  return f;
}

function run_loop(r) {
  while (r !== null && typeof r === "object" && r.$ === "$JMP") {
    r = r.f(r.x);
  }
  return r;
}

function run_lib(f, n) {
  return (...a) => a.length < n ? run_lib((...b) => f(...a, ...b), n - a.length)
    : run_loop(f(...a));
}

// Effect
// ======

const $0eff = Object.create(null);
const io_file_append = new Set();

function io_eff(k, run) {
  if (arguments.length > 2) {
    throw new Error("bend: " + k + " takes no need: an effect that waits parks itself");
  }
  if (k in $0eff) {
    throw new Error("bend: two effects register " + k);
  }
  $0eff[k] = run;
}
// Program
// =======

function $publish(_model_0, _front_0, _back_0) {
  return $Bool_and(_model_0, $$Bool_and(_front_0, _back_0));
}

function $slot(_s_0, _r_0) {
  if (_s_0.$ === "SlotFree") {
    if (_r_0.$ === "ReqOpenImage") {
      return {$: "SlotImage"};
    } else if (_r_0.$ === "ReqOpenText") {
      return {$: "SlotText"};
    } else if (_r_0.$ === "ReqCloseImage") {
      return {$: "SlotFree"};
    } else {
      return {$: "SlotFree"};
    }
  } else if (_s_0.$ === "SlotImage") {
    if (_r_0.$ === "ReqOpenImage") {
      return {$: "SlotImage"};
    } else if (_r_0.$ === "ReqOpenText") {
      return {$: "SlotImage"};
    } else if (_r_0.$ === "ReqCloseImage") {
      return {$: "SlotFree"};
    } else {
      return {$: "SlotImage"};
    }
  } else {
    if (_r_0.$ === "ReqOpenImage") {
      return {$: "SlotImage"};
    } else if (_r_0.$ === "ReqOpenText") {
      return {$: "SlotText"};
    } else if (_r_0.$ === "ReqCloseImage") {
      return {$: "SlotText"};
    } else {
      return {$: "SlotFree"};
    }
  }
}

function $evicts(_s_0, _r_0) {
  if (_s_0.$ === "SlotFree") {
    return false;
  } else if (_s_0.$ === "SlotImage") {
    return false;
  } else {
    if (_r_0.$ === "ReqOpenImage") {
      return true;
    } else if (_r_0.$ === "ReqOpenText") {
      return false;
    } else if (_r_0.$ === "ReqCloseImage") {
      return false;
    } else {
      return false;
    }
  }
}

function $art(_local_ready_0, _has_double_0, _local_ok_0, _hosted_0) {
  if (!_local_ready_0) {
    if (_hosted_0) {
      return {$: "ArtHosted"};
    } else {
      return {$: "ArtProcedural"};
    }
  } else {
    if (!_has_double_0) {
      if (_hosted_0) {
        return {$: "ArtHosted"};
      } else {
        return {$: "ArtProcedural"};
      }
    } else {
      if (_local_ok_0) {
        return {$: "ArtLocal"};
      } else {
        if (_hosted_0) {
          return {$: "ArtHosted"};
        } else {
          return {$: "ArtProcedural"};
        }
      }
    }
  }
}

function $route(_local_text_0, _api_key_0) {
  if (_local_text_0) {
    return {$: "RouteLocal"};
  } else {
    if (_api_key_0) {
      return {$: "RouteHosted"};
    } else {
      return {$: "RouteRefuse"};
    }
  }
}

function $gpu_fresh() {
  return {$: "GpuState", "failed": false, "unfinished": 0};
}

function $gpu_next(_s_0, _e_0) {
  const _failed_0 = _s_0["failed"];
  const _unfinished_0 = _s_0["unfinished"];
  if (_e_0.$ === "EvStart") {
    return {$: "GpuState", "failed": _failed_0, "unfinished": nat_chk(_unfinished_0 + 1)};
  } else if (_e_0.$ === "EvFinish") {
    return {$: "GpuState", "failed": _failed_0, "unfinished": 0};
  } else {
    return {$: "GpuState", "failed": true, "unfinished": _unfinished_0};
  }
}

function $gpu_failed(_s_0) {
  const _failed_0 = _s_0["failed"];
  return _failed_0;
}

function $gpu_unfinished(_s_0) {
  const _unfinished_0 = _s_0["unfinished"];
  return _unfinished_0;
}

function $gpu_strikes_left(_unfinished_0) {
  if (_unfinished_0 == 0) {
    return true;
  } else if (_unfinished_0 == 1) {
    return true;
  } else if (_unfinished_0 == 2) {
    return true;
  } else {
    return false;
  }
}

function $device_of(_left_0) {
  if (_left_0) {
    return {$: "DevGpu"};
  } else {
    return {$: "DevCpu"};
  }
}

function $device(_manual_0, _present_0, _failed_0, _unfinished_0) {
  if (_manual_0) {
    return {$: "DevCpu"};
  } else {
    if (!_present_0) {
      return {$: "DevCpu"};
    } else {
      if (_failed_0) {
        return {$: "DevCpu"};
      } else {
        return $device_of($$gpu_strikes_left(_unfinished_0));
      }
    }
  }
}

function $after(_d_0, _o_0) {
  if (_d_0.$ === "DevGpu") {
    if (_o_0.$ === "OutOk") {
      return {$: "ActDone"};
    } else {
      return {$: "ActRetryCpu"};
    }
  } else {
    if (_o_0.$ === "OutOk") {
      return {$: "ActDone"};
    } else {
      return {$: "ActFail"};
    }
  }
}

function $is_retry(_a_0) {
  if (_a_0.$ === "ActDone") {
    return false;
  } else if (_a_0.$ === "ActRetryCpu") {
    return true;
  } else {
    return false;
  }
}

function $channel_timeout_ms() {
  return 1000;
}

function $worst_mflop_per_ms() {
  return 170;
}

function $safety_margin() {
  return 4;
}

function $submit_cap_mflop() {
  return 8000;
}

function $text_ubatch() {
  return 64;
}

function $ceil_div(_a_0, _b_0) {
  const _x_0 = ((_a_0 + _b_0) >>> 0);
  const _x_1 = ((_x_0 - 1) >>> 0);
  return (_b_0 === 0 ? 0 : (_x_1 / _b_0) >>> 0);
}

function $text_node_mflop() {
  const _x_0 = (Math.imul(2, 2560) >>> 0);
  const _x_1 = $$text_ubatch();
  const _x_2 = $$ceil_div((Math.imul(_x_0, 7168) >>> 0), 1000);
  return $ceil_div((Math.imul(_x_1, _x_2) >>> 0), 1000);
}

function $text_attention_mflop() {
  const _x_0 = (Math.imul(2, 4096) >>> 0);
  const _x_1 = (Math.imul(_x_0, 16) >>> 0);
  const _x_2 = $$text_ubatch();
  const _x_3 = $$ceil_div((Math.imul(_x_1, 256) >>> 0), 1000);
  return $ceil_div((Math.imul(_x_2, _x_3) >>> 0), 1000);
}

function $image_attention_mflop() {
  const _x_0 = (Math.imul(4, 4096) >>> 0);
  const _x_1 = (Math.imul(_x_0, 4096) >>> 0);
  const _x_2 = $$ceil_div((1000 === 0 ? 0 : (_x_1 / 1000) >>> 0), 1000);
  return (Math.imul(_x_2, 320) >>> 0);
}

function $image_conv_mflop() {
  const _x_0 = (Math.imul(2, 4096) >>> 0);
  const _x_1 = (Math.imul(_x_0, 9) >>> 0);
  const _x_2 = $$ceil_div((Math.imul(_x_1, 320) >>> 0), 1000);
  const _x_3 = (Math.imul(_x_2, 320) >>> 0);
  const _x_4 = (1000 === 0 ? 0 : (_x_3 / 1000) >>> 0);
  return ((_x_4 + 1) >>> 0);
}

function $submit_fits(_node_0) {
  const _x_0 = $$submit_cap_mflop();
  const _x_1 = ((_x_0 + _node_0) >>> 0);
  const _x_2 = $$safety_margin();
  const _x_3 = $$channel_timeout_ms();
  const _x_4 = $$worst_mflop_per_ms();
  const _x_5 = (Math.imul(_x_1, _x_2) >>> 0);
  const _x_6 = (Math.imul(_x_3, _x_4) >>> 0);
  return (_x_5 <= _x_6);
}

function $job_rank(_current_0, _first_0) {
  if (_current_0) {
    if (_first_0) {
      return 0;
    } else {
      return 1;
    }
  } else {
    if (_first_0) {
      return 2;
    } else {
      return 3;
    }
  }
}

function $reuse_target(_others_0) {
  return TAB_0[Math.min(_others_0, 2)];
}

function $wild_fakemon(_own_0, _reused_0) {
  if (_own_0 == 0) {
    if (_reused_0 == 0) {
      return false;
    } else {
      return true;
    }
  } else {
    return true;
  }
}

function $Bool_and(_a_0, _b_0) {
  if (!_a_0) {
    return false;
  } else {
    return _b_0;
  }
}

const $$Bool_and = $Bool_and;
const $$gpu_strikes_left = $gpu_strikes_left;
const $$text_ubatch = $text_ubatch;
const $$ceil_div = $ceil_div;
const $$submit_cap_mflop = $submit_cap_mflop;
const $$safety_margin = $safety_margin;
const $$channel_timeout_ms = $channel_timeout_ms;
const $$worst_mflop_per_ms = $worst_mflop_per_ms;
const TAB_0 = [0, 1, 2];export default {
  "publish": run_lib((a0,a1,a2) => run_loop($publish(a0,a1,a2)), 3),
  "slot": run_lib((a0,a1) => run_loop($slot(a0,a1)), 2),
  "evicts": run_lib((a0,a1) => run_loop($evicts(a0,a1)), 2),
  "art": run_lib((a0,a1,a2,a3) => run_loop($art(a0,a1,a2,a3)), 4),
  "route": run_lib((a0,a1) => run_loop($route(a0,a1)), 2),
  "gpu_fresh": run_lib(() => run_loop($gpu_fresh()), 0),
  "gpu_next": run_lib((a0,a1) => run_loop($gpu_next(a0,a1)), 2),
  "gpu_failed": run_lib((a0) => run_loop($gpu_failed(a0)), 1),
  "gpu_unfinished": run_lib((a0) => run_loop($gpu_unfinished(a0)), 1),
  "gpu_strikes_left": run_lib((a0) => run_loop($gpu_strikes_left(nat_in(a0))), 1),
  "device_of": run_lib((a0) => run_loop($device_of(a0)), 1),
  "device": run_lib((a0,a1,a2,a3) => run_loop($device(a0,a1,a2,nat_in(a3))), 4),
  "after": run_lib((a0,a1) => run_loop($after(a0,a1)), 2),
  "is_retry": run_lib((a0) => run_loop($is_retry(a0)), 1),
  "channel_timeout_ms": run_lib(() => run_loop($channel_timeout_ms()), 0),
  "worst_mflop_per_ms": run_lib(() => run_loop($worst_mflop_per_ms()), 0),
  "safety_margin": run_lib(() => run_loop($safety_margin()), 0),
  "submit_cap_mflop": run_lib(() => run_loop($submit_cap_mflop()), 0),
  "text_ubatch": run_lib(() => run_loop($text_ubatch()), 0),
  "ceil_div": run_lib((a0,a1) => run_loop($ceil_div(a0,a1)), 2),
  "text_node_mflop": run_lib(() => run_loop($text_node_mflop()), 0),
  "text_attention_mflop": run_lib(() => run_loop($text_attention_mflop()), 0),
  "image_attention_mflop": run_lib(() => run_loop($image_attention_mflop()), 0),
  "image_conv_mflop": run_lib(() => run_loop($image_conv_mflop()), 0),
  "submit_fits": run_lib((a0) => run_loop($submit_fits(a0)), 1),
  "job_rank": run_lib((a0,a1) => run_loop($job_rank(a0,a1)), 2),
  "reuse_target": run_lib((a0) => run_loop($reuse_target(nat_in(a0))), 1),
  "wild_fakemon": run_lib((a0,a1) => run_loop($wild_fakemon(nat_in(a0),nat_in(a1))), 2),
};
