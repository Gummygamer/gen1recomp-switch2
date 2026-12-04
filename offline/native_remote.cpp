// LuaJIT C modules ns2text and ns2image as network clients: the models run on
// the PC (offline/ai-server/ns2ai.py: Dory 1.0 4B and the sprite model, both on
// its GPU) and the console reaches it over the offline hotspot. The Lua API is
// the one the on-device bridges had (native_text.cpp, native_image.cpp), so the
// Fakemon and NPC chat mods and Rillwright need no transport of their own.
//   ns2text.ready() -> bool                  gateway answers and Dory is up
//   ns2text.open([loops]) -> name | nil,err  (loops is set on the PC: ns2ai.py --loops)
//   ns2text.generate{prompt=, max_tokens=, temperature=, top_p=, seed=, grammar=, on_piece=} -> text
//   ns2text.close() / ns2text.device()
//   ns2image.ready() / open() / close()
//   ns2image.generate{prompt=, negative=, seed=, init=, canvas=, strength=, steps=, cfg=, sampler=} -> RGB
// Server: first line of sdmc:/switch/gen1recomp/ai-server.txt ("host:port"),
// else NS2AI_SERVER (host tests), else 10.77.22.1:8765 (ns2jb offline hotspot).
#include <arpa/inet.h>
#include <cerrno>
#include <cmath>
#include <cstdint>
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <atomic>
#include <chrono>
#include <fcntl.h>
#include <mutex>
#include <netinet/in.h>
#include <netinet/tcp.h>
#include <poll.h>
#include <string>
#include <sys/socket.h>
#include <unistd.h>
extern "C" {
#include <lua.h>
#include <lauxlib.h>
}
#include "native_trace.h"
#include "native_crash.h" // crash report hooks; this is the only bridge source in a remote build

namespace {

const char *config_path = "sdmc:/switch/gen1recomp/ai-server.txt";
const int connect_ms = 3000;
const int text_idle_ms = 120000;  // longest wait for the next piece (prompt evaluation included)
const int image_idle_ms = 180000; // one view on the PC takes seconds; leave room for a model load

struct Server { std::string host; int port = 0; };

Server server() {
 std::string spec;
 if (FILE *f = std::fopen(config_path, "r")) {
  char line[128] = "";
  if (std::fgets(line, sizeof line, f)) spec = line;
  std::fclose(f);
 }
 if (spec.empty()) if (const char *e = std::getenv("NS2AI_SERVER")) spec = e;
 if (spec.empty()) spec = "10.77.22.1:8765";
 while (!spec.empty() && (spec.back() == '\n' || spec.back() == '\r' || spec.back() == ' ')) spec.pop_back();
 Server s; size_t colon = spec.rfind(':');
 s.host = spec.substr(0, colon);
 s.port = colon == std::string::npos ? 8765 : std::atoi(spec.c_str() + colon + 1);
 return s;
}

bool wait_fd(int fd, short events, int ms) {
 pollfd p{fd, events, 0};
 int r;
 do r = ::poll(&p, 1, ms); while (r < 0 && errno == EINTR);
 return r > 0 && (p.revents & (events | POLLHUP | POLLERR));
}

// One HTTP/1.1 exchange on its own connection (Connection: close).
class Conn {
public:
 ~Conn() { if (fd >= 0) ::close(fd); }
 bool open(std::string &error, int timeout_ms = connect_ms) {
  Server s = server();
  sockaddr_in addr{}; addr.sin_family = AF_INET; addr.sin_port = htons((uint16_t)s.port);
  if (s.port <= 0 || inet_pton(AF_INET, s.host.c_str(), &addr.sin_addr) != 1) {
   error = "Bad AI server address in ai-server.txt (use IPv4:port)"; return false;
  }
  fd = ::socket(AF_INET, SOCK_STREAM, 0);
  if (fd < 0) { error = "No network socket"; return false; }
  int flags = fcntl(fd, F_GETFL, 0);
  fcntl(fd, F_SETFL, flags | O_NONBLOCK);
  int one = 1; setsockopt(fd, IPPROTO_TCP, TCP_NODELAY, &one, sizeof one);
  int r = ::connect(fd, (sockaddr *)&addr, sizeof addr);
  if (r < 0 && errno != EINPROGRESS) { error = "Cannot reach the AI server at " + s.host; return false; }
  if (r < 0) {
   int err = 0; socklen_t len = sizeof err;
   if (!wait_fd(fd, POLLOUT, timeout_ms) || getsockopt(fd, SOL_SOCKET, SO_ERROR, &err, &len) < 0 || err) {
    error = "Cannot reach the AI server at " + s.host + " (is the PC on the hotspot and ns2ai.py running?)";
    return false;
   }
  }
  where = s.host + ":" + std::to_string(s.port);
  return true;
 }
 bool send_all(const char *p, size_t n, std::string &error) {
  while (n) {
   if (!wait_fd(fd, POLLOUT, 30000)) { error = "AI server stopped reading"; return false; }
   ssize_t w = ::send(fd, p, n, 0);
   if (w < 0 && (errno == EAGAIN || errno == EWOULDBLOCK || errno == EINTR)) continue;
   if (w <= 0) { error = "Connection to the AI server lost"; return false; }
   p += w; n -= (size_t)w;
  }
  return true;
 }
 bool request(const char *method, const char *path, const std::string &body, std::string &error) {
  std::string head = std::string(method) + " " + path + " HTTP/1.1\r\nHost: " + where +
   "\r\nConnection: close\r\nContent-Type: application/octet-stream\r\nContent-Length: " +
   std::to_string(body.size()) + "\r\n\r\n";
  return send_all(head.data(), head.size(), error) && send_all(body.data(), body.size(), error);
 }
 // Reads more bytes into buf; false at end of stream or timeout.
 bool fill(int ms, std::string &error) {
  char chunk[16384];
  for (;;) {
   if (!wait_fd(fd, POLLIN, ms)) { error = "AI server timed out"; return false; }
   ssize_t r = ::recv(fd, chunk, sizeof chunk, 0);
   if (r < 0 && (errno == EAGAIN || errno == EWOULDBLOCK || errno == EINTR)) continue;
   if (r <= 0) { eof = true; return false; }
   buf.append(chunk, (size_t)r);
   return true;
  }
 }
 // Status line and headers; leaves the start of the body in buf.
 bool response(int ms, int &status, std::string &error) {
  size_t end;
  while ((end = buf.find("\r\n\r\n")) == std::string::npos) {
   if (buf.size() > 65536 || !fill(ms, error)) { if (error.empty()) error = "Bad reply from the AI server"; return false; }
  }
  status = std::atoi(buf.c_str() + (buf.compare(0, 5, "HTTP/") == 0 ? buf.find(' ') + 1 : 0));
  buf.erase(0, end + 4);
  return status > 0;
 }
 // Rest of the body (Connection: close ends it).
 std::string drain(int ms, size_t limit) {
  std::string ignored;
  while (!eof && buf.size() < limit && fill(ms, ignored)) {}
  return buf;
 }
 std::string buf; bool eof = false;
private:
 int fd = -1; std::string where;
};

// Error text from a non-200 reply.
std::string reply_error(Conn &c, int status) {
 std::string text = c.drain(5000, 2048).substr(0, 512);
 return text.empty() ? "AI server error " + std::to_string(status) : text;
}

// GET /health: lines "text <name>" / "image <name>".
bool health(const char *kind, std::string &name, std::string &error, int timeout_ms = connect_ms) {
 Conn c; int status = 0;
 if (!c.open(error, timeout_ms) || !c.request("GET", "/health", "", error) || !c.response(5000, status, error)) return false;
 if (status != 200) { error = reply_error(c, status); return false; }
 std::string body = c.drain(5000, 4096), key = std::string(kind) + " ";
 for (size_t pos = 0; pos < body.size();) {
  size_t nl = body.find('\n', pos); if (nl == std::string::npos) nl = body.size();
  if (body.compare(pos, key.size(), key) == 0) { name = body.substr(pos + key.size(), nl - pos - key.size()); return true; }
  pos = nl + 1;
 }
 error = std::string(kind) == "text" ? "Dory is not running on the PC" : "Sprite model is not running on the PC";
 return false;
}

// ready() runs on the game's main thread before each job: answered from a
// 5 s cache, with a short connect timeout, so a missing PC costs at most 1 s.
struct ReadyCache { std::atomic<long long> at{-1}; std::atomic<bool> ok{false}; };
bool cached_ready(const char *kind, ReadyCache &cache) {
 using namespace std::chrono;
 const long long now = duration_cast<milliseconds>(steady_clock::now().time_since_epoch()).count();
 const long long at = cache.at.load();
 if (at >= 0 && now - at < 5000) return cache.ok.load();
 std::string name, error;
 const bool ok = health(kind, name, error, 1000);
 cache.ok = ok; cache.at = now;
 return ok;
}

void json_string(std::string &out, const char *s, size_t n) {
 out += '"';
 for (size_t i = 0; i < n; i++) {
  unsigned char ch = (unsigned char)s[i];
  if (ch == '"' || ch == '\\') { out += '\\'; out += (char)ch; }
  else if (ch == '\n') out += "\\n";
  else if (ch == '\r') out += "\\r";
  else if (ch == '\t') out += "\\t";
  else if (ch < 0x20) { char u[8]; std::snprintf(u, sizeof u, "\\u%04x", ch); out += u; }
  else out += (char)ch;
 }
 out += '"';
}

void json_number(std::string &out, const char *key, lua_Number v) {
 char num[64]; std::snprintf(num, sizeof num, "\"%s\":%.17g,", key, (double)v); out += num;
}

// Reads the request table without raising Lua errors.
struct Fields {
 lua_State *L;
 const char *str(const char *k, size_t &n) {
  lua_getfield(L, 1, k);
  const char *s = lua_type(L, -1) == LUA_TSTRING ? lua_tolstring(L, -1, &n) : nullptr;
  lua_pop(L, 1); // the request table keeps the string alive
  return s;
 }
 lua_Number num(const char *k, lua_Number d) {
  lua_getfield(L, 1, k);
  lua_Number v = lua_type(L, -1) == LUA_TNUMBER ? lua_tonumber(L, -1) : d;
  lua_pop(L, 1);
  return v;
 }
};

int fail(lua_State *L, const std::string &error) { lua_pushnil(L); lua_pushstring(L, error.c_str()); return 2; }

// ---- ns2text ---------------------------------------------------------------

std::mutex text_busy;
std::string text_name;

ReadyCache text_cache;
int text_ready(lua_State *L) { lua_pushboolean(L, cached_ready("text", text_cache)); return 1; }

int text_open(lua_State *L) {
 std::string name, error;
 if (!health("text", name, error)) return fail(L, error);
 text_name = "remote " + name;
 ns2_trace("ns2text", "Text model on the PC: %s", name.c_str());
 lua_pushstring(L, text_name.c_str()); return 1;
}

int text_close(lua_State *) { text_name.clear(); return 0; }
int text_device(lua_State *L) { lua_pushstring(L, text_name.c_str()); return 1; }

int text_generate(lua_State *L) {
 if (!lua_istable(L, 1)) return fail(L, "generate expects a table");
 Fields f{L};
 size_t prompt_len = 0, grammar_len = 0;
 const char *prompt = f.str("prompt", prompt_len), *grammar = f.str("grammar", grammar_len);
 lua_Number max_tokens = f.num("max_tokens", 256), temperature = f.num("temperature", 0.7);
 lua_Number top_p = f.num("top_p", 0.9), seed = f.num("seed", 0);
 if (!prompt || prompt_len == 0 || prompt_len > 65536) return fail(L, "Invalid prompt");
 if (grammar && grammar_len > 65536) return fail(L, "Invalid grammar");
 if (!(max_tokens >= 1 && max_tokens <= 4096)) return fail(L, "max_tokens must be 1..4096");
 if (!(temperature >= 0 && temperature <= 2)) return fail(L, "Invalid temperature");
 if (!(top_p > 0 && top_p <= 1)) return fail(L, "Invalid top_p");
 if (!(seed >= 0 && seed <= 4294967295.0 && seed == std::floor(seed))) return fail(L, "Invalid seed");
 lua_settop(L, 1);
 lua_getfield(L, 1, "on_piece");
 const bool streaming = lua_isfunction(L, 2);

 std::string body = "{\"prompt\":";
 json_string(body, prompt, prompt_len);
 body += ",";
 if (grammar) { body += "\"grammar\":"; json_string(body, grammar, grammar_len); body += ","; }
 json_number(body, "max_tokens", max_tokens); json_number(body, "temperature", temperature);
 json_number(body, "top_p", top_p);
 char tail[48]; std::snprintf(tail, sizeof tail, "\"seed\":%.0f}", (double)seed); body += tail;

 std::unique_lock<std::mutex> lock(text_busy, std::try_to_lock);
 if (!lock.owns_lock()) return fail(L, "Text inference busy");
 ns2_trace("ns2text", "Request: prompt %zu bytes, max %d tokens, grammar %s",
           prompt_len, (int)max_tokens, grammar ? "yes" : "no");
 Conn c; int status = 0; std::string error, out;
 if (!c.open(error) || !c.request("POST", "/text", body, error) || !c.response(text_idle_ms, status, error))
  return fail(L, error);
 if (status != 200) return fail(L, reply_error(c, status));
 // Frames: "P <n>\n"+bytes per piece, then "E 0\n" or "X <n>\n"+error.
 for (;;) {
  size_t nl;
  while ((nl = c.buf.find('\n')) == std::string::npos)
   if (!c.fill(text_idle_ms, error)) return fail(L, error.empty() ? "AI server closed the reply early" : error);
  char kind = c.buf[0];
  size_t n = (size_t)std::strtoul(c.buf.c_str() + 2, nullptr, 10);
  if ((kind != 'P' && kind != 'E' && kind != 'X') || n > (1u << 20)) return fail(L, "Bad reply from the AI server");
  while (c.buf.size() < nl + 1 + n)
   if (!c.fill(text_idle_ms, error)) return fail(L, error.empty() ? "AI server closed the reply early" : error);
  std::string payload = c.buf.substr(nl + 1, n);
  c.buf.erase(0, nl + 1 + n);
  if (kind == 'E') break;
  if (kind == 'X') return fail(L, "Dory: " + payload);
  out += payload;
  if (streaming) {
   lua_pushvalue(L, 2);
   lua_pushlstring(L, payload.data(), payload.size());
   if (lua_pcall(L, 1, 1, 0) != 0) { lua_pop(L, 1); break; }
   bool keep = !(lua_isboolean(L, -1) && !lua_toboolean(L, -1));
   lua_pop(L, 1);
   if (!keep) break; // closing the connection stops the PC at its next piece
  }
 }
 ns2_trace("ns2text", "Reply: %zu bytes", out.size());
 lua_pushlstring(L, out.data(), out.size()); return 1;
}

// ---- ns2image --------------------------------------------------------------

std::mutex image_busy;

ReadyCache image_cache;
int image_ready(lua_State *L) { lua_pushboolean(L, cached_ready("image", image_cache)); return 1; }

int image_open(lua_State *L) {
 std::string name, error;
 if (!health("image", name, error)) return fail(L, error);
 ns2_trace("ns2image", "Sprite model on the PC: %s", name.c_str());
 lua_pushstring(L, ("remote " + name).c_str()); return 1;
}

int image_close(lua_State *) { return 0; }

int image_generate(lua_State *L) {
 if (!lua_istable(L, 1)) return fail(L, "generate expects a table");
 Fields f{L};
 size_t prompt_len = 0, negative_len = 0, init_len = 0, sampler_len = 0;
 const char *prompt = f.str("prompt", prompt_len), *negative = f.str("negative", negative_len);
 const char *init = f.str("init", init_len), *sampler = f.str("sampler", sampler_len);
 lua_Number seed = f.num("seed", NAN), size = f.num("canvas", NAN), strength = f.num("strength", NAN);
 lua_Number steps = f.num("steps", NAN), cfg = f.num("cfg", NAN);
 if (!prompt || prompt_len == 0 || prompt_len > 4096) return fail(L, "Invalid prompt");
 if (negative && negative_len > 4096) return fail(L, "Invalid negative prompt");
 if (!(seed >= 0 && seed <= 2147483647 && seed == std::floor(seed))) return fail(L, "Invalid seed");
 if (!(size == 256 || size == 384 || size == 512 || size == 768)) return fail(L, "Invalid canvas size");
 if (!init || init_len != (size_t)(size * size * 3)) return fail(L, "Init image must be canvas RGB");
 if (!(strength > 0 && strength <= 1)) return fail(L, "Invalid strength");
 if (!(steps >= 1 && steps <= 60 && steps == std::floor(steps))) return fail(L, "Invalid step count");
 if (!(cfg >= 1 && cfg <= 15)) return fail(L, "Invalid guidance scale");

 std::string meta = "{\"prompt\":";
 json_string(meta, prompt, prompt_len);
 meta += ",\"negative\":";
 json_string(meta, negative ? negative : "", negative ? negative_len : 0);
 meta += ",\"sampler\":";
 json_string(meta, sampler ? sampler : "lcm", sampler ? sampler_len : 3);
 meta += ",";
 json_number(meta, "strength", strength); json_number(meta, "cfg", cfg);
 char tail[96];
 std::snprintf(tail, sizeof tail, "\"seed\":%.0f,\"canvas\":%.0f,\"steps\":%.0f}", (double)seed, (double)size, (double)steps);
 meta += tail;
 std::string body(4, '\0');
 const uint32_t n = (uint32_t)meta.size();
 for (int i = 0; i < 4; i++) body[i] = (char)((n >> (8 * i)) & 0xff);
 body += meta;
 body.append(init, init_len);

 std::unique_lock<std::mutex> lock(image_busy, std::try_to_lock);
 if (!lock.owns_lock()) return fail(L, "Image inference busy");
 ns2_trace("ns2image", "View request: %dpx, %d steps, strength %.2f", (int)size, (int)steps, (double)strength);
 Conn c; int status = 0; std::string error;
 if (!c.open(error) || !c.request("POST", "/image", body, error) || !c.response(image_idle_ms, status, error))
  return fail(L, error);
 if (status != 200) return fail(L, reply_error(c, status));
 std::string pixels = c.drain(image_idle_ms, init_len + 1);
 if (pixels.size() != init_len) return fail(L, "Sprite reply had the wrong size");
 ns2_trace("ns2image", "View received");
 lua_pushlstring(L, pixels.data(), pixels.size()); return 1;
}

} // namespace

extern "C" int luaopen_ns2text(lua_State *L) {
 static const luaL_Reg api[] = {{"ready", text_ready}, {"open", text_open}, {"generate", text_generate},
                                {"close", text_close}, {"device", text_device}, {nullptr, nullptr}};
 luaL_register(L, "ns2text", api);
 lua_pushboolean(L, 1); lua_setfield(L, -2, "remote");
 return 1;
}

extern "C" int luaopen_ns2image(lua_State *L) {
 static const luaL_Reg api[] = {{"ready", image_ready}, {"open", image_open}, {"generate", image_generate},
                                {"close", image_close}, {nullptr, nullptr}};
 luaL_register(L, "ns2image", api);
 lua_pushboolean(L, 1); lua_setfield(L, -2, "remote");
 return 1;
}
