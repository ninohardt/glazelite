#include "glazelite.h"

#ifndef GLAZELITE_NO_BACKEND  // see glazelite.h and no_backend.cpp

#include <R_ext/Arith.h>
#include <Rversion.h>

#include <glaze/util/itoa.hpp>
#include <glaze/util/itoa_40kb.hpp>
#include <glaze/util/zmij.hpp>

#include <algorithm>
#include <climits>
#include <cmath>
#include <cstdint>
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <fstream>
#include <functional>
#include <limits>
#include <memory>
#include <stdexcept>
#include <string>
#include <string_view>
#include <vector>

namespace {

// Fast contiguous output buffer supporting both in-memory string output
// (up to R's INT_MAX string limit) and bounded-memory streaming file output.
class output {
 public:
  static constexpr size_t kFileChunk = 65536;
  static constexpr size_t kSlack = 64;
  static constexpr size_t kReserveSlack = size_t{1} << 20;

  explicit output(const char* path = nullptr, bool append = false, size_t initial_cap = 4096)
      : file_mode_(path != nullptr) {
    if (file_mode_) {
      file_.open(path, std::ios::binary |
          (append ? std::ios::app : std::ios::trunc));
      if (!file_) throw std::runtime_error("cannot open output file");
      cap_ = kFileChunk;
      buf_ = static_cast<char*>(std::malloc(cap_ + kSlack));
      if (!buf_) throw std::bad_alloc();
      cur_ = buf_;
      end_ = buf_ + cap_;
    } else {
      cap_ = initial_cap < 256 ? 256 : initial_cap;
      if (cap_ > static_cast<size_t>(INT_MAX)) cap_ = static_cast<size_t>(INT_MAX);
      buf_ = static_cast<char*>(std::malloc(cap_ + kSlack));
      if (!buf_) throw std::bad_alloc();
      cur_ = buf_;
      end_ = buf_ + cap_;
    }
  }

  output(const output&) = delete;
  output& operator=(const output&) = delete;

  // The error for text beyond the size of an R string. toTOML() and toYAML()
  // set their own, because the text is not JSON for the caller and
  // write_json() is no way out.
  void too_large(const char* message) { too_large_ = message; }

  ~output() { std::free(buf_); }

  bool file_mode() const noexcept { return file_mode_; }
  char* cur() noexcept { return cur_; }
  char* end() noexcept { return end_; }
  const char* data() const noexcept { return buf_; }
  size_t size() const noexcept { return static_cast<size_t>(cur_ - buf_); }
  void set_cur(char* p) noexcept { cur_ = p; }
  void advance(size_t n) noexcept { cur_ += n; }

  GLZ_ALWAYS_INLINE void ensure(size_t need) {
    if (static_cast<size_t>(end_ - cur_) < need) [[unlikely]] {
      make_room(need);
    }
  }

  GLZ_ALWAYS_INLINE void put(char c) {
    ensure(1);
    *cur_++ = c;
  }

  GLZ_ALWAYS_INLINE void literal(std::string_view s) {
    append(s.data(), s.size());
  }

  GLZ_ALWAYS_INLINE void append(const char* s, size_t n) {
    if (n == 0) return;
    if (!file_mode_) {
      ensure(n);
      std::memcpy(cur_, s, n);
      cur_ += n;
      return;
    }
    if (n >= kFileChunk) {
      flush();
      file_.write(s, static_cast<std::streamsize>(n));
      if (!file_) throw std::runtime_error("error writing JSON file");
    } else {
      if (static_cast<size_t>(end_ - cur_) < n) flush();
      std::memcpy(cur_, s, n);
      cur_ += n;
    }
  }

  void flush() {
    if (file_mode_ && cur_ > buf_) {
      file_.write(buf_, static_cast<std::streamsize>(cur_ - buf_));
      if (!file_) throw std::runtime_error("error writing JSON file");
      cur_ = buf_;
    }
  }

  void finish() {
    flush();
    if (file_mode_) {
      file_.flush();
      if (!file_) throw std::runtime_error("error finishing JSON file");
    } else if (size() > static_cast<size_t>(INT_MAX)) {
      throw std::runtime_error(too_large_);
    }
  }

 private:
  void make_room(size_t need) {
    if (file_mode_) {
      flush();
      if (need > cap_) {
        // Only happens if a caller requests > kFileChunk in one ensure().
        char* next = static_cast<char*>(std::realloc(buf_, need + kSlack));
        if (!next) throw std::bad_alloc();
        buf_ = next;
        cur_ = buf_;
        cap_ = need;
        end_ = buf_ + cap_;
      }
      return;
    }
    const size_t used = static_cast<size_t>(cur_ - buf_);
    if (used > static_cast<size_t>(INT_MAX))
      throw std::runtime_error(too_large_);
    // Callers reserve a worst case (tens of kilobytes) before writing far
    // less, so room is granted beyond INT_MAX; the length actually written is
    // checked above on the next call and in finish() / to_r_string().
    const size_t limit = static_cast<size_t>(INT_MAX) + kReserveSlack;
    if (need > limit - used)
      throw std::runtime_error(too_large_);
    size_t next_cap = cap_;
    const size_t required = used + need;
    while (next_cap < required) {
      if (next_cap > limit / 2) {
        next_cap = limit;
        break;
      }
      next_cap *= 2;
    }
    char* next = static_cast<char*>(std::realloc(buf_, next_cap + kSlack));
    if (!next) throw std::bad_alloc();
    buf_ = next;
    cur_ = buf_ + used;
    cap_ = next_cap;
    end_ = buf_ + cap_;
  }

  bool file_mode_;
  const char* too_large_ = "JSON exceeds R's string-size limit; use write_json()";
  std::ofstream file_;
  char* buf_ = nullptr;
  char* cur_ = nullptr;
  char* end_ = nullptr;
  size_t cap_ = 0;
};

// Keeps R objects created while writing alive, and releases them when the
// scope ends, also when a C++ exception passes through.
class protect_guard {
 public:
  protect_guard() = default;
  protect_guard(const protect_guard&) = delete;
  protect_guard& operator=(const protect_guard&) = delete;
  ~protect_guard() { if (n_) UNPROTECT(n_); }
  SEXP add(SEXP x) { PROTECT(x); ++n_; return x; }

 private:
  int n_ = 0;
};

SEXP list_element(SEXP list, const char* name) {
  SEXP names = Rf_getAttrib(list, R_NamesSymbol);
  if (TYPEOF(list) == VECSXP && TYPEOF(names) == STRSXP) {
    for (R_xlen_t i = 0, n = XLENGTH(list); i < n; ++i) {
      if (std::strcmp(CHAR(STRING_ELT(names, i)), name) == 0) return VECTOR_ELT(list, i);
    }
  }
  throw std::runtime_error(std::string("missing JSON option: ") + name);
}

bool flag_option(SEXP list, const char* name) {
  SEXP x = list_element(list, name);
  if (TYPEOF(x) != LGLSXP || XLENGTH(x) != 1 || LOGICAL(x)[0] == NA_LOGICAL)
    throw std::runtime_error(std::string(name) + " must be TRUE or FALSE");
  return LOGICAL(x)[0] != 0;
}

int int_option(SEXP list, const char* name) {
  SEXP x = list_element(list, name);
  if (TYPEOF(x) != INTSXP || XLENGTH(x) != 1)
    throw std::runtime_error(std::string("invalid JSON option: ") + name);
  return INTEGER(x)[0];
}

std::string string_option(SEXP list, const char* name) {
  SEXP x = list_element(list, name);
  if (TYPEOF(x) != STRSXP || XLENGTH(x) != 1 || STRING_ELT(x, 0) == NA_STRING)
    throw std::runtime_error(std::string("invalid JSON option: ") + name);
  return CHAR(STRING_ELT(x, 0));
}

// The options of toJSON(), validated in R by .writer_options().
struct options {
  enum class layout { rows, columns, values };
  enum class posix { string, iso8601, epoch, mongo };

  layout dataframe = layout::rows;
  bool date_epoch = false;
  posix posixt = posix::string;
  bool factor_integer = false;
  bool null_as_list = true;
  bool na_string = false;
  // Whether `na` was given. As in jsonlite, a missing cell of a data frame
  // is left out of its record unless `na` is given.
  bool na_given = false;
  bool columnmajor = false;    // matrix = "columnmajor"
  bool force = false;
  bool keep_vec_names = false;
  bool json_verbatim = false;
  bool no_dots = false;
  bool raw_base64 = true;      // raw = "base64", written here; other modes by `convert`
  bool auto_unbox = false;
  int digits = NA_INTEGER;     // NA: shortest text that round-trips
  bool digits_signif = false;
  int indent = -1;             // negative: compact output
  bool always_decimal = false;
  int rownames = NA_LOGICAL;   // NA: write character row names only
  SEXP time_format = R_NilValue;
  // R function(x, in_frame) that rewrites a value without a native form here
  // (complex, raw other than base64, hms, blob, functions, S4, ...) as
  // jsonlite writes it; see .converter() in R/json.R. R_NilValue for toTOML()
  // and toYAML(), which reject such values.
  SEXP convert = R_NilValue;
  // R function(names) giving the keys of an object as jsonlite writes them:
  // unnamed elements keyed by position, no_dots, and make.unique(). Called
  // only where that changes something. R_NilValue for toTOML() and toYAML().
  SEXP keys = R_NilValue;
  std::string prefix;          // written before every record by stream_out()
  // For toTOML(): the text is not JSON but what glaze_toml_write.cpp reads.
  // A value that JSON cannot carry is written as '@' and the TOML literal:
  // a date, a date with a time (time_format then returns seconds since
  // 1970), and inf, -inf and nan. A missing value is still null.
  bool toml = false;
  // For toYAML(): the same text, for glaze_yaml_write.cpp. It differs in
  // two points. A date outside the years 0 to 9999 is a string and no
  // error. A missing cell of a data frame is written as null and is not
  // left out of its row, because YAML has null.
  bool yaml = false;
  // Whether the text has the '@' literals.
  bool literals() const { return toml || yaml; }

  explicit options(SEXP x) {
    if (TYPEOF(x) != VECSXP) throw std::runtime_error("invalid JSON options");
    const std::string df = string_option(x, "dataframe");
    dataframe = df == "columns" ? layout::columns
              : df == "values" ? layout::values : layout::rows;
    date_epoch = string_option(x, "Date") == "epoch";
    const std::string px = string_option(x, "POSIXt");
    posixt = px == "ISO8601" ? posix::iso8601 : px == "epoch" ? posix::epoch
           : px == "mongo" ? posix::mongo : posix::string;
    factor_integer = string_option(x, "factor") == "integer";
    null_as_list = string_option(x, "null") == "list";
    na_string = string_option(x, "na") == "string";
    auto_unbox = flag_option(x, "auto_unbox");
    digits = int_option(x, "digits");
    digits_signif = flag_option(x, "digits_signif");
    indent = int_option(x, "indent");
    always_decimal = flag_option(x, "always_decimal");
    SEXP rn = list_element(x, "rownames");
    if (TYPEOF(rn) != LGLSXP || XLENGTH(rn) != 1)
      throw std::runtime_error("invalid JSON option: rownames");
    rownames = LOGICAL(rn)[0];
    time_format = list_element(x, "time_format");
    if (!Rf_isFunction(time_format))
      throw std::runtime_error("invalid JSON option: time_format");
    toml = flag_option(x, "toml");
    yaml = flag_option(x, "yaml");
    na_given = flag_option(x, "na_given");
    columnmajor = string_option(x, "matrix") == "columnmajor";
    force = flag_option(x, "force");
    keep_vec_names = flag_option(x, "keep_vec_names");
    json_verbatim = flag_option(x, "json_verbatim");
    no_dots = flag_option(x, "no_dots");
    raw_base64 = string_option(x, "raw") == "base64";
    convert = list_element(x, "convert");
    keys = list_element(x, "keys");
    if ((convert != R_NilValue && !Rf_isFunction(convert)) ||
        (keys != R_NilValue && !Rf_isFunction(keys)))
      throw std::runtime_error("invalid JSON option: convert");
    SEXP pre = list_element(x, "prefix");
    if (TYPEOF(pre) != STRSXP || XLENGTH(pre) != 1 || STRING_ELT(pre, 0) == NA_STRING)
      throw std::runtime_error("invalid JSON option: prefix");
    if (Rf_getCharCE(STRING_ELT(pre, 0)) == CE_BYTES)
      throw std::runtime_error("strings with \"bytes\" encoding cannot be written");
    prefix =Rf_translateCharUTF8(STRING_ELT(pre, 0));
    // toTOML() and toYAML() keep what they wrote before these options
    // existed: new types stay errors there, and keys stay as they are.
    if (literals()) {
      na_given = columnmajor = force = keep_vec_names = json_verbatim = no_dots = false;
      convert = keys = R_NilValue;
      prefix.clear();
    }
  }
};

// How the elements of one atomic vector are written.
// `stamp` is a date with a time for toTOML() and toYAML(), as seconds since 1970.
// `int64` is a bit64::integer64 vector: a double vector whose bits are 64-bit
// integers, with the smallest one as NA.
// `verbatim` is JSON text of class "json" written as it is (json_verbatim).
// `epoch` is a date or date-time written as a number with always_decimal = TRUE,
// which jsonlite does not apply to them: a double written without the point.
enum class kind { lgl, integer, real, str, factor, date, mongo, stamp, int64, verbatim, epoch };

constexpr int64_t kNaInteger64 = std::numeric_limits<int64_t>::min();

struct vec {
  SEXP x = R_NilValue;       // the vector that is indexed, possibly converted
  kind k = kind::lgl;
  SEXP levels = R_NilValue;  // for factors
  bool unbox = false;        // marked with unbox()
  bool asis = false;         // wrapped in I()
  bool is_altrep = false;
  const int* ints = nullptr;
  const double* reals = nullptr;
#if defined(R_VERSION) && R_VERSION >= R_Version(4, 5, 0)
  const SEXP* strs = nullptr;
#endif
  R_xlen_t nlevels = 0;

  void bind_pointers() {
    is_altrep = ALTREP(x) != 0;
    if (is_altrep) return;
    switch (TYPEOF(x)) {
      case LGLSXP: ints = LOGICAL_RO(x); break;
      case INTSXP: ints = INTEGER_RO(x); break;
      case REALSXP: reals = REAL_RO(x); break;
#if defined(R_VERSION) && R_VERSION >= R_Version(4, 5, 0)
      case STRSXP: strs = STRING_PTR_RO(x); break;
#endif
      default: break;
    }
  }
};

// Lookup table for bytes needing JSON escaping (0 = safe, 1 = needs escape).
inline constexpr bool kNeedsEscape[256] = {
  1,1,1,1,1,1,1,1,1,1,1,1,1,1,1,1, 1,1,1,1,1,1,1,1,1,1,1,1,1,1,1,1,
  0,0,1,0,0,0,0,0,0,0,0,0,0,0,0,0, 0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,
  0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0, 0,0,0,0,0,0,0,0,0,0,0,0,1,0,0,0,
  0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0, 0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,
  0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0, 0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,
  0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0, 0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,
  0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0, 0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,
  0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0, 0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0
};

// Returns true iff all n bytes are printable ASCII (>= 0x20, < 0x80) and
// neither '"' nor '\\'. Guaranteed valid UTF-8 in every locale.
GLZ_ALWAYS_INLINE bool is_safe_ascii(const char* s, size_t n) noexcept {
  size_t i = 0;
  for (; i + 8 <= n; i += 8) {
    uint64_t w;
    std::memcpy(&w, s + i, 8);
    if (w & 0x8080808080808080ULL) return false;
    // Since all high bits are 0, b < 0x20 iff (b + 0x60) has high bit 0.
    const uint64_t ctrl = ~(w + 0x6060606060606060ULL) & 0x8080808080808080ULL;
    const uint64_t q = w ^ 0x2222222222222222ULL;
    const uint64_t quote = (q - 0x0101010101010101ULL) & ~q & 0x8080808080808080ULL;
    const uint64_t b = w ^ 0x5C5C5C5C5C5C5C5CULL;
    const uint64_t bslash = (b - 0x0101010101010101ULL) & ~b & 0x8080808080808080ULL;
    if (ctrl | quote | bslash) return false;
  }
  for (; i < n; ++i) {
    const unsigned char c = static_cast<unsigned char>(s[i]);
    if (c < 0x20 || c >= 0x80 || c == '"' || c == '\\') return false;
  }
  return true;
}

// Writes one escaped character into dst and returns the advanced pointer.
GLZ_ALWAYS_INLINE char* write_escaped_byte(char* dst, unsigned char c) noexcept {
  switch (c) {
    case '"':  dst[0] = '\\'; dst[1] = '"';  return dst + 2;
    case '\\': dst[0] = '\\'; dst[1] = '\\'; return dst + 2;
    case '\b': dst[0] = '\\'; dst[1] = 'b';  return dst + 2;
    case '\f': dst[0] = '\\'; dst[1] = 'f';  return dst + 2;
    case '\n': dst[0] = '\\'; dst[1] = 'n';  return dst + 2;
    case '\r': dst[0] = '\\'; dst[1] = 'r';  return dst + 2;
    case '\t': dst[0] = '\\'; dst[1] = 't';  return dst + 2;
    default: {
      static constexpr char hex[] = "0123456789abcdef";
      dst[0] = '\\'; dst[1] = 'u'; dst[2] = '0'; dst[3] = '0';
      dst[4] = hex[c >> 4]; dst[5] = hex[c & 15];
      return dst + 6;
    }
  }
}

// toTOML() gives the same message, so it does not name the format.
constexpr const char* kBytesError =
    "strings with \"bytes\" encoding cannot be written";

// Encodes an R CHARSXP as a JSON string into a std::string (used for
// pre-encoding data-frame keys and factor levels once per column).
// A missing string is encoded as `na_text`, the text of a missing value.
// A string marked as "bytes" cannot be converted to UTF-8; it is encoded as
// an empty std::string, which no valid encoding is, so that the caller can
// raise an error if that string is actually written. Converting it here
// would make R raise the error for levels that are never used.
std::string encode_charsxp(SEXP s, std::string_view na_text) {
  if (s == NA_STRING) return std::string(na_text);
  const char* raw = CHAR(s);
  const int length = Rf_length(s);
  if (length < 0) throw std::runtime_error("invalid string");
  const size_t raw_len = static_cast<size_t>(length);
  if (is_safe_ascii(raw, raw_len)) {
    std::string out;
    out.reserve(raw_len + 2);
    out.push_back('"');
    out.append(raw, raw_len);
    out.push_back('"');
    return out;
  }
  if (Rf_getCharCE(s) == CE_BYTES) return std::string();
  const char* data = Rf_translateCharUTF8(s);
  const size_t n = (data == raw) ? raw_len : std::strlen(data);
  std::string out;
  out.reserve(n + 8);
  out.push_back('"');
  size_t start = 0;
  for (size_t i = 0; i < n; ++i) {
    const unsigned char c = static_cast<unsigned char>(data[i]);
    if (!kNeedsEscape[c]) continue;
    if (i > start) out.append(data + start, i - start);
    char esc[6];
    const char* end = write_escaped_byte(esc, c);
    out.append(esc, static_cast<size_t>(end - esc));
    start = i + 1;
  }
  if (n > start) out.append(data + start, n - start);
  out.push_back('"');
  return out;
}

struct frame_info;

struct column {
  SEXP x = R_NilValue;
  bool is_list = false;
  bool is_matrix = false;
  // A list matrix, or an array of more than two dimensions: each row is the
  // slice of its first dimension, with the nesting levels in `lens` and the
  // distances between their elements in `steps`.
  bool is_array = false;
  std::vector<R_xlen_t> lens, steps;
  // A column that R converts (see options::convert), with
  // dataframe = "columns": written by value() as jsonlite writes it there.
  bool foreign = false;
  R_xlen_t nrow = 0, ncol = 0;           // of a matrix column
  vec v;                                 // atomic and matrix columns
  std::unique_ptr<frame_info> nested;    // data-frame columns
  std::string key_first;                 // "\"name\":" or "\"name\": "
  std::string key_comma;                 // ",\"name\":" (compact rows mode)
  std::vector<std::string> level_json;   // pre-encoded JSON strings for factors
  size_t max_level_len = 0;
};

struct frame_info {
  SEXP names = R_NilValue;
  std::vector<column> cols;
  R_xlen_t rows = 0;
  SEXP row_names = R_NilValue;           // written as row_key when not nil
  std::string row_key = "\"_row\"";      // "_row.1" when a column key is "_row"
  bool all_plain = true;
  size_t fast_row_bound = 0;
};

// Days since 1970-01-01 to a proleptic Gregorian date.
inline void civil_from_days(int64_t z, int64_t& year, unsigned& month, unsigned& day) noexcept {
  z += 719468;
  const int64_t era = (z >= 0 ? z : z - 146096) / 146097;
  const unsigned doe = static_cast<unsigned>(z - era * 146097);
  const unsigned yoe = (doe - doe / 1460 + doe / 36524 - doe / 146096) / 365;
  const unsigned doy = doe - (365 * yoe + yoe / 4 - yoe / 100);
  const unsigned mp = (5 * doy + 2) / 153;
  day = doy - (153 * mp + 2) / 5 + 1;
  month = mp < 10 ? mp + 3 : mp - 9;
  year = static_cast<int64_t>(yoe) + era * 400 + (month <= 2 ? 1 : 0);
}

// Fixed notation with at most `digits` decimals and no trailing zeros, with
// the rounding jsonlite applies: half-way cases go to the even digit.
int format_fixed(double value, char* out, int digits) {
  static const double pow10[] = {1, 10, 100, 1000, 10000, 100000, 1000000,
                                 10000000, 100000000, 1000000000};
  const bool negative = value < 0;
  if (negative) value = -value;
  int whole = static_cast<int>(value);
  const double scaled = (value - whole) * pow10[digits];
  uint32_t frac = static_cast<uint32_t>(scaled);
  double diff = scaled - frac;
  if (diff > 0.5 || (diff == 0.5 && (frac & 1))) {
    ++frac;
    if (frac >= pow10[digits]) { frac = 0; ++whole; }  // 0.95 becomes 1
  }
  if (digits == 0) {
    diff = value - whole;
    if (diff > 0.5 || (diff == 0.5 && (whole & 1))) ++whole;
    frac = 0;
  }
  char* p = out;
  if (negative) *p++ = '-';
  p = glz::to_chars(p, static_cast<uint32_t>(whole));
  if (frac != 0) {
    char digits_text[16];
    int n = std::snprintf(digits_text, sizeof(digits_text), "%0*u", digits,
                          static_cast<unsigned>(frac));
    while (n > 0 && digits_text[n - 1] == '0') --n;
    *p++ = '.';
    std::memcpy(p, digits_text, static_cast<size_t>(n));
    p += n;
  }
  return static_cast<int>(p - out);
}

// Heuristic initial buffer size for toJSON() to minimize reallocations.
size_t estimate_size(SEXP x) {
  if (x == R_NilValue) return 256;
  constexpr size_t kMaxHint = 64u * 1024u * 1024u;
  if (Rf_inherits(x, "data.frame")) {
    if (TYPEOF(x) != VECSXP) return 256;
    const R_xlen_t ncol = XLENGTH(x);
    if (ncol > 0) {
      SEXP c0 = VECTOR_ELT(x, 0);
      SEXP dim = Rf_getAttrib(c0, R_DimSymbol);
      // Only a hint: the writer validates the data frame itself later.
      R_xlen_t rows = (dim != R_NilValue && TYPEOF(dim) == INTSXP && XLENGTH(dim) >= 1)
                        ? INTEGER(dim)[0] : Rf_xlength(c0);
      if (rows < 0) rows = 0;
      SEXP names = Rf_getAttrib(x, R_NamesSymbol);
      size_t per_row = 4u;
      for (R_xlen_t j = 0; j < ncol; ++j) {
        size_t klen = (TYPEOF(names) == STRSXP && j < XLENGTH(names))
                        ? static_cast<size_t>(Rf_length(STRING_ELT(names, j))) + 4u : 8u;
        size_t vlen = 16u;
        switch (TYPEOF(VECTOR_ELT(x, j))) {
          case REALSXP: vlen = 21u; break;
          case INTSXP:  vlen = 10u; break;
          case LGLSXP:  vlen = 6u; break;
          case STRSXP:  vlen = 16u; break;
          default:      vlen = 16u; break;
        }
        per_row += klen + vlen;
      }
      size_t est = static_cast<size_t>(rows) * per_row + 64u;
      return est > kMaxHint ? kMaxHint : (est < 4096 ? 4096 : est);
    }
    return 4096;
  }
  switch (TYPEOF(x)) {
    case REALSXP: {
      size_t est = static_cast<size_t>(XLENGTH(x)) * 22u + 64u;
      return est > kMaxHint ? kMaxHint : (est < 4096 ? 4096 : est);
    }
    case INTSXP: {
      size_t est = static_cast<size_t>(XLENGTH(x)) * 10u + 64u;
      return est > kMaxHint ? kMaxHint : (est < 4096 ? 4096 : est);
    }
    case LGLSXP: {
      size_t est = static_cast<size_t>(XLENGTH(x)) * 6u + 64u;
      return est > kMaxHint ? kMaxHint : (est < 4096 ? 4096 : est);
    }
    case STRSXP: {
      size_t est = static_cast<size_t>(XLENGTH(x)) * 16u + 64u;
      return est > kMaxHint ? kMaxHint : (est < 4096 ? 4096 : est);
    }
    case VECSXP: {
      size_t est = static_cast<size_t>(XLENGTH(x)) * 128u + 64u;
      return est > kMaxHint ? kMaxHint : (est < 4096 ? 4096 : est);
    }
    default: return 4096;
  }
}

class writer {
 public:
  writer(output& out, const options& opt) : out_(out), opt_(opt) {}

  // Whether the row names of a data frame took the place of a column named
  // "_row". The entry points turn this into an R warning once the writer and
  // its buffers are gone, because a warning can become an R error.
  bool row_column_replaced() const noexcept { return row_column_replaced_; }

  void value(SEXP x, unsigned depth = 0, bool force_array = false) {
    if (depth > 1000) throw std::runtime_error("JSON nesting is too deep");
    if (x == R_NilValue) {
      out_.literal(opt_.null_as_list ? "{}" : "null");
      return;
    }
    // Fast path for plain (unclassed) R objects: avoids all Rf_inherits and
    // class-attribute lookups on scalars, vectors, matrices, and lists.
#if defined(R_VERSION) && R_VERSION >= R_Version(4, 5, 0)
    if (!ANY_ATTRIB(x)) {
      switch (TYPEOF(x)) {
        case VECSXP: {
          out_.put('[');
          const R_xlen_t n = XLENGTH(x);
          for (R_xlen_t i = 0; i < n; ++i) {
            if (i) out_.put(',');
            newline(depth + 1);
            value(VECTOR_ELT(x, i), depth + 1);
            interrupt(i);
          }
          if (n) newline(depth);
          out_.put(']');
          return;
        }
        case REALSXP: {
          const R_xlen_t n = XLENGTH(x);
          if (n == 1 && !force_array && auto_unbox()) {
            write_real_val(REAL_ELT(x, 0));
          } else {
            vec v; v.x = x; v.k = kind::real; v.bind_pointers();
            vector(v, n);
          }
          return;
        }
        case INTSXP: {
          const R_xlen_t n = XLENGTH(x);
          if (n == 1 && !force_array && auto_unbox()) {
            write_int_val(INTEGER_ELT(x, 0));
          } else {
            vec v; v.x = x; v.k = kind::integer; v.bind_pointers();
            vector(v, n);
          }
          return;
        }
        case LGLSXP: {
          const R_xlen_t n = XLENGTH(x);
          if (n == 1 && !force_array && auto_unbox()) {
            write_lgl_val(LOGICAL_ELT(x, 0));
          } else {
            vec v; v.x = x; v.k = kind::lgl; v.bind_pointers();
            vector(v, n);
          }
          return;
        }
        case STRSXP: {
          const R_xlen_t n = XLENGTH(x);
          if (n == 1 && !force_array && auto_unbox()) {
            string(STRING_ELT(x, 0));
          } else {
            vec v; v.x = x; v.k = kind::str; v.bind_pointers();
            vector(v, n);
          }
          return;
        }
        default:
          foreign(x, depth, force_array);
          return;
      }
    }
#endif
    if (!Rf_isObject(x)) {
      SEXP dim = Rf_getAttrib(x, R_DimSymbol);
      if (dim != R_NilValue) { array(x, dim, depth); return; }
      if (opt_.keep_vec_names && boxed_ == 0 && keep_names(x, depth)) [[unlikely]] return;
      switch (TYPEOF(x)) {
        case VECSXP: {
          SEXP names = Rf_getAttrib(x, R_NamesSymbol);
          if (names != R_NilValue) {
            object(x, names, depth);
          } else {
            out_.put('[');
            const R_xlen_t n = XLENGTH(x);
            for (R_xlen_t i = 0; i < n; ++i) {
              if (i) out_.put(',');
              newline(depth + 1);
              value(VECTOR_ELT(x, i), depth + 1);
              interrupt(i);
            }
            if (n) newline(depth);
            out_.put(']');
          }
          return;
        }
        case REALSXP: {
          const R_xlen_t n = XLENGTH(x);
          if (n == 1 && !force_array && auto_unbox()) {
            write_real_val(REAL_ELT(x, 0));
          } else {
            vec v; v.x = x; v.k = kind::real; v.bind_pointers();
            vector(v, n);
          }
          return;
        }
        case INTSXP: {
          const R_xlen_t n = XLENGTH(x);
          if (n == 1 && !force_array && auto_unbox()) {
            write_int_val(INTEGER_ELT(x, 0));
          } else {
            vec v; v.x = x; v.k = kind::integer; v.bind_pointers();
            vector(v, n);
          }
          return;
        }
        case LGLSXP: {
          const R_xlen_t n = XLENGTH(x);
          if (n == 1 && !force_array && auto_unbox()) {
            write_lgl_val(LOGICAL_ELT(x, 0));
          } else {
            vec v; v.x = x; v.k = kind::lgl; v.bind_pointers();
            vector(v, n);
          }
          return;
        }
        case STRSXP: {
          const R_xlen_t n = XLENGTH(x);
          if (n == 1 && !force_array && auto_unbox()) {
            string(STRING_ELT(x, 0));
          } else {
            vec v; v.x = x; v.k = kind::str; v.bind_pointers();
            vector(v, n);
          }
          return;
        }
        default:
          foreign(x, depth, force_array);
          return;
      }
    }

    if (Rf_inherits(x, "data.frame")) {
      // jsonlite writes unbox() of a data frame in the "columns" layout like
      // any data frame there, so prepare_frame() never sees it outside
      // records (where columns that need converting are not prepared for
      // frame_row()).
      if (Rf_inherits(x, "scalar") && opt_.dataframe != options::layout::columns) {
        // unbox() of a data frame with one row: the row itself.
        protect_guard guard;
        const frame_scope scope(*this);
        const frame_info f = prepare_frame(x, guard, depth);
        if (f.rows != 1) throw std::runtime_error("only data frames with one row can be unboxed");
        frame_row(f, 0, depth);
      } else {
        frame(x, depth);
      }
      return;
    }
    // Objects that jsonlite writes through methods for their class: S4
    // objects and blobs (a list of raw vectors).
    if (opt_.convert != R_NilValue &&
        (Rf_isS4(x) || (TYPEOF(x) == VECSXP && Rf_inherits(x, "blob")))) {
      foreign(x, depth, force_array);
      return;
    }
    SEXP dim = Rf_getAttrib(x, R_DimSymbol);
    if (dim != R_NilValue && !flat_despite_dim(x)) { array(x, dim, depth); return; }
    if (TYPEOF(x) == VECSXP && !Rf_inherits(x, "POSIXlt")) {
      SEXP names = Rf_getAttrib(x, R_NamesSymbol);
      if (names != R_NilValue) {
        object(x, names, depth);
      } else {
        out_.put('[');
        const R_xlen_t n = XLENGTH(x);
        for (R_xlen_t i = 0; i < n; ++i) {
          if (i) out_.put(',');
          newline(depth + 1);
          value(VECTOR_ELT(x, i), depth + 1);
          interrupt(i);
        }
        if (n) newline(depth);
        out_.put(']');
      }
      return;
    }
    protect_guard guard;
    bool convert = false;
    const vec v = classify(x, guard, &convert);
    if (convert) {
      foreign(x, depth, force_array);
      return;
    }
    // jsonlite does not keep the names of a factor written as integers, of a
    // time series, or of JSON text.
    if (opt_.keep_vec_names && frame_level_ == 0 && boxed_ == 0 && v.k != kind::verbatim &&
        TYPEOF(x) != VECSXP && !(v.k == kind::factor && opt_.factor_integer) &&
        !Rf_inherits(x, "ts") && !Rf_inherits(x, "mts") && !Rf_inherits(x, "json")) [[unlikely]] {
      SEXP names = Rf_getAttrib(x, R_NamesSymbol);
      if (names != R_NilValue) {
        named_vector(v, names, depth);
        return;
      }
    }
    const R_xlen_t n = XLENGTH(v.x);
    if (n == 1 && !force_array && (v.unbox || (auto_unbox() && !v.asis))) {
      scalar(v, 0);
      return;
    }
    vector(v, n);
  }

  // Writes records `from` (inclusive) to `to` (exclusive), one per line.
  void stream_batch(SEXP x, R_xlen_t from, R_xlen_t to) {
    if (Rf_inherits(x, "data.frame")) {
      protect_guard guard;
      const frame_scope scope(*this);
      const frame_info f = prepare_frame(x, guard, 0);
      if (to < 0 || to > f.rows) to = f.rows;
      const R_xlen_t start = from < 0 ? 0 : from;
      if (can_use_fast_frame(f)) {
        for (R_xlen_t i = start; i < to; ++i) {
          out_.literal(opt_.prefix);
          frame_row_fast(f, i);
          out_.put('\n');
          interrupt(i);
        }
      } else {
        for (R_xlen_t i = start; i < to; ++i) {
          out_.literal(opt_.prefix);
          frame_row(f, i, 0);
          out_.put('\n');
          interrupt(i);
        }
      }
      return;
    }
    if (TYPEOF(x) != VECSXP || Rf_getAttrib(x, R_NamesSymbol) != R_NilValue)
      throw std::runtime_error("stream batch must be a data frame or unnamed list of records");
    if (to < 0 || to > XLENGTH(x)) to = XLENGTH(x);
    for (R_xlen_t i = from < 0 ? 0 : from; i < to; ++i) {
      out_.literal(opt_.prefix);
      value(VECTOR_ELT(x, i));
      out_.put('\n');
      interrupt(i);
    }
  }

  // Whether a named vector was written as an object (keep_vec_names). The
  // entry points then give jsonlite's message, once the writer is gone.
  bool vec_names_kept() const noexcept { return vec_names_kept_; }

 private:
  output& out_;
  const options& opt_;
  mutable bool row_column_replaced_ = false;  // set by prepare_frame()
  R_xlen_t array_steps_ = 0;
  // Data frames being written. jsonlite does not apply keep_vec_names to
  // anything inside a data frame.
  int frame_level_ = 0;
  int convert_level_ = 0;  // conversions in progress, see foreign()
  bool vec_names_kept_ = false;
  // Elements of list matrices and arrays being written. jsonlite does not
  // pass auto_unbox or keep_vec_names on to them, at any depth.
  int boxed_ = 0;

  // See mixed_encodings(). They are only compared, never read. A CHARSXP
  // that is freed could be followed at its address by another one only made
  // by R code, so every call into R forgets them (forget_names()).
  mutable std::vector<SEXP> ascii_names_[2];
  mutable int ascii_last_ = 0;
  void forget_names() const noexcept {
    ascii_names_[0].clear();
    ascii_names_[1].clear();
  }

  struct boxed_scope {
    explicit boxed_scope(writer& w) : w_(w) { ++w_.boxed_; }
    ~boxed_scope() { --w_.boxed_; }
    boxed_scope(const boxed_scope&) = delete;
    boxed_scope& operator=(const boxed_scope&) = delete;
    writer& w_;
  };

  GLZ_ALWAYS_INLINE bool auto_unbox() const noexcept { return opt_.auto_unbox && boxed_ == 0; }

  // Whether jsonlite writes `x`, which has dimensions, as a plain vector, as
  // its methods for dates, date-times written as text, and factors written
  // as labels do. toTOML() and toYAML() keep their nested arrays.
  [[gnu::cold, gnu::noinline]] bool flat_despite_dim(SEXP x) const {
    if (opt_.literals()) return false;
    if (Rf_inherits(x, "factor")) return !opt_.factor_integer;
    if (Rf_inherits(x, "Date")) return !opt_.date_epoch;
    if (Rf_inherits(x, "POSIXt"))
      return opt_.posixt == options::posix::string || opt_.posixt == options::posix::iso8601;
    return false;
  }

  struct frame_scope {
    explicit frame_scope(writer& w) : w_(w) { ++w_.frame_level_; }
    ~frame_scope() { --w_.frame_level_; }
    frame_scope(const frame_scope&) = delete;
    frame_scope& operator=(const frame_scope&) = delete;
    writer& w_;
  };

  // Writes a value that has no native form here, as jsonlite writes it: a
  // raw vector as base64 directly, everything else after options::convert
  // has rewritten it in R. toTOML() and toYAML() reject such values.
  [[gnu::cold, gnu::noinline]] void foreign(SEXP x, unsigned depth, bool force_array) {
    if (opt_.convert == R_NilValue) throw std::runtime_error("unsupported R type");
    if (TYPEOF(x) == RAWSXP && opt_.raw_base64 && Rf_getAttrib(x, R_DimSymbol) == R_NilValue) {
      bool asis = false, unbox = false, plain = true;
      SEXP cls = Rf_getAttrib(x, R_ClassSymbol);
      if (TYPEOF(cls) == STRSXP) {
        for (R_xlen_t i = 0, n = XLENGTH(cls); i < n; ++i) {
          const char* name = CHAR(STRING_ELT(cls, i));
          if (!std::strcmp(name, "AsIs")) asis = true;
          else if (!std::strcmp(name, "scalar")) unbox = true;
          else if (std::strcmp(name, "raw")) plain = false;  // unbox() adds class(x)
        }
      }
      if (plain && !Rf_isS4(x)) {
        // jsonlite writes base64_enc(x), a string, which auto_unbox unboxes;
        // I() keeps it in an array only when x has one element.
        const bool scalar = !force_array &&
            (unbox || (auto_unbox() && !(asis && XLENGTH(x) == 1)));
        if (!scalar) out_.put('[');
        base64(RAW(x), static_cast<size_t>(XLENGTH(x)));
        if (!scalar) out_.put(']');
        return;
      }
    }
    if (x == R_MissingArg) {
      // The empty symbol, as in as.list() of a function. It cannot be passed
      // to R as an argument; jsonlite has no method for its class "name".
      if (!opt_.force) throw std::runtime_error("No method asJSON S3 class: name");
      out_.literal("{}");
      return;
    }
    protect_guard guard;
    SEXP y = convert(x, false, guard);
    if (Rf_inherits(y, "glazelite_verbatim")) {
      verbatim_text(y);
      return;
    }
    // The value takes the place of x, at the same depth. A conversion that
    // needs another conversion is counted, so that none can recur forever.
    if (++convert_level_ > 100) throw std::runtime_error("JSON conversion is nested too deeply");
    value(y, depth, force_array);
    --convert_level_;
  }

  // Calls options::convert. The result is protected by `guard`.
  [[gnu::noinline]] SEXP convert(SEXP x, bool in_frame, protect_guard& guard) const {
    SEXP flag = guard.add(Rf_ScalarLogical(in_frame ? 1 : 0));
    // A call or a symbol in a call would be evaluated: quote it. The call is
    // evaluated in the base environment, so that `quote` is base::quote even
    // where the user's workspace has another; the function is in the call
    // itself and runs in its own environment.
    SEXP arg = x;
    if (TYPEOF(x) == LANGSXP || TYPEOF(x) == SYMSXP)
      arg = guard.add(Rf_lang2(Rf_install("quote"), x));
    SEXP call = guard.add(Rf_lang3(opt_.convert, arg, flag));
    int failed = 0;
    SEXP res = R_tryEvalSilent(call, R_BaseEnv, &failed);
    forget_names();
    if (failed || res == nullptr) throw std::runtime_error("could not convert a value to JSON");
    guard.add(res);
    if (Rf_inherits(res, "glazelite_convert_error")) callback_error(res, "could not convert a value to JSON");
    return res;
  }

  // Throws the error that an R function called by the writer returned as a
  // value of class "glazelite_convert_error" (see .callback() in R/json.R).
  [[noreturn, gnu::cold]] static void callback_error(SEXP res, const char* fallback) {
    // Rf_translateChar() raises an R error for "bytes" strings.
    if (TYPEOF(res) != STRSXP || XLENGTH(res) != 1 || STRING_ELT(res, 0) == NA_STRING ||
        Rf_getCharCE(STRING_ELT(res, 0)) == CE_BYTES)
      throw std::runtime_error(fallback);
    throw std::runtime_error(Rf_translateChar(STRING_ELT(res, 0)));
  }

  // JSON text produced in R (class "glazelite_verbatim"), written as it is.
  void verbatim_text(SEXP y) {
    if (TYPEOF(y) != STRSXP || XLENGTH(y) != 1)
      throw std::runtime_error("could not convert a value to JSON");
    verbatim(STRING_ELT(y, 0));
  }

  void verbatim(SEXP s) {
    if (s == NA_STRING) { missing("NA"); return; }
    if (Rf_getCharCE(s) == CE_BYTES) throw std::runtime_error(kBytesError);
    const char* raw = CHAR(s);
    const char* data = Rf_translateCharUTF8(s);
    out_.append(data, data == raw ? static_cast<size_t>(Rf_length(s)) : std::strlen(data));
  }

  // Base64 as jsonlite's base64_enc() writes it, as one JSON string:
  // standard alphabet and padding, with a line break after every 72
  // characters (written as \n).
  void base64(const Rbyte* data, size_t n) {
    static constexpr char table[] =
        "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/";
    out_.put('"');
    constexpr size_t kLine = 54;           // bytes per line of 72 characters
    constexpr size_t kBlock = kLine * 256;  // about 19 KiB of text per step
    for (size_t pos = 0; pos < n; pos += kBlock) {
      const size_t cnt = n - pos < kBlock ? n - pos : kBlock;
      out_.ensure((cnt + 2) / 3 * 4 + (cnt / kLine + 1) * 2);
      char* p = out_.cur();
      const Rbyte* s = data + pos;
      size_t i = 0;
      for (; i + 3 <= cnt; i += 3) {
        const uint32_t v = (uint32_t{s[i]} << 16) | (uint32_t{s[i + 1]} << 8) | s[i + 2];
        p[0] = table[v >> 18];
        p[1] = table[(v >> 12) & 63];
        p[2] = table[(v >> 6) & 63];
        p[3] = table[v & 63];
        p += 4;
        if ((i + 3) % kLine == 0) {  // blocks start at multiples of kLine
          p[0] = '\\';
          p[1] = 'n';
          p += 2;
        }
      }
      if (i < cnt) {
        const uint32_t v = (uint32_t{s[i]} << 16) | (i + 1 < cnt ? uint32_t{s[i + 1]} << 8 : 0u);
        p[0] = table[v >> 18];
        p[1] = table[(v >> 12) & 63];
        p[2] = i + 1 < cnt ? table[(v >> 6) & 63] : '=';
        p[3] = '=';
        p += 4;
      }
      out_.set_cur(p);
      if ((pos / kBlock & 63) == 63) glazelite::check_interrupt();
    }
    out_.put('"');
  }

  // keep_vec_names for an unclassed atomic vector with names.
  [[gnu::cold, gnu::noinline]] bool keep_names(SEXP x, unsigned depth) {
    if (frame_level_ != 0) return false;
    kind k;
    switch (TYPEOF(x)) {
      case LGLSXP: k = kind::lgl; break;
      case INTSXP: k = kind::integer; break;
      case REALSXP: k = kind::real; break;
      case STRSXP: k = kind::str; break;
      default: return false;
    }
    SEXP names = Rf_getAttrib(x, R_NamesSymbol);
    if (names == R_NilValue) return false;
    vec v; v.x = x; v.k = k; v.bind_pointers();
    named_vector(v, names, depth);
    return true;
  }

  // A named vector as an object of scalars, as jsonlite writes it with
  // keep_vec_names = TRUE (as.list(x) with auto_unbox). jsonlite does not
  // pass the indentation on, so the object is compact also with pretty.
  [[gnu::cold, gnu::noinline]] void named_vector(const vec& v, SEXP names, unsigned) {
    const R_xlen_t n = XLENGTH(v.x);
    if (TYPEOF(names) != STRSXP || XLENGTH(names) != n) throw std::runtime_error("invalid names");
    vec_names_kept_ = true;
    protect_guard guard;
    names = object_keys(names, guard, false);
    out_.put('{');
    for (R_xlen_t i = 0; i < n; ++i) {
      if (i) out_.put(',');
      key(STRING_ELT(names, i), i);
      out_.put(':');
      scalar(v, i);
      interrupt(i);
    }
    out_.put('}');
  }

  // The key of element i of an object.
  GLZ_ALWAYS_INLINE void key(SEXP name, R_xlen_t i) {
    // A CHARSXP holds no NUL byte, so it is empty when its first byte is one.
    if (name != NA_STRING && CHAR(name)[0] != '\0') [[likely]] {
      string(name);
      return;
    }
    key_unnamed(name, i);
  }

  // The key of an element whose name is NA or empty.
  [[gnu::noinline]] void key_unnamed(SEXP name, R_xlen_t i) {
    if (opt_.literals() && name != NA_STRING) {
      // TOML and YAML have the empty key, and their readers return it as
      // this name.
      out_.literal("\"\"");
    } else {
      // As in jsonlite, an element without a name is keyed by its position.
      out_.ensure(24);
      char* p = out_.cur();
      *p++ = '"';
      p = glz::to_chars_40kb(p, static_cast<int64_t>(i + 1));
      *p++ = '"';
      out_.set_cur(p);
    }
  }

  // The keys of an object or the columns of a data frame as jsonlite writes
  // them (its cleannames()): with no_dots, and with duplicates made unique by
  // make.unique(), counting an unnamed element as named by its position.
  // Nearly always these are `names` as they are, which is checked here;
  // otherwise options::keys computes them in R. In data frames (`frame`),
  // unnamed columns also go to R, since the column keys are encoded there.
  SEXP object_keys(SEXP names, protect_guard& guard, bool frame) const {
    if (opt_.keys == R_NilValue || TYPEOF(names) != STRSXP) return names;
    // One key cannot clash: an unnamed one is keyed "1".
    if (!frame && !opt_.no_dots && XLENGTH(names) <= 1) [[likely]] return names;
    if (!opt_.no_dots && !keys_clash(names, frame)) [[likely]] return names;
    return cleaned_keys(names, guard);
  }

  [[gnu::cold, gnu::noinline]] SEXP cleaned_keys(SEXP names, protect_guard& guard) const {
    SEXP call = guard.add(Rf_lang2(opt_.keys, names));
    int failed = 0;
    SEXP res = R_tryEvalSilent(call, R_GlobalEnv, &failed);
    forget_names();
    if (failed || res == nullptr) throw std::runtime_error("could not make the keys of an object");
    guard.add(res);
    if (Rf_inherits(res, "glazelite_convert_error"))
      callback_error(res, "could not make the keys of an object");
    if (TYPEOF(res) != STRSXP || XLENGTH(res) != XLENGTH(names))
      throw std::runtime_error("could not make the keys of an object");
    return res;
  }

  // Whether make.unique() of jsonlite's keys would change one. The global
  // CHARSXP cache makes equal strings the same object, and every empty
  // string R_BlankString (tests/parity-writer.R checks empty names made in
  // several ways).
  bool keys_clash(SEXP names, bool frame) const {
    const R_xlen_t n = XLENGTH(names);
#if defined(R_VERSION) && R_VERSION >= R_Version(4, 5, 0)
    const SEXP* p = STRING_PTR_RO(names);
    auto at = [p](R_xlen_t i) { return p[i]; };
#else
    auto at = [names](R_xlen_t i) { return STRING_ELT(names, i); };
#endif
    auto unnamed_at = [&](R_xlen_t i) {
      const SEXP s = at(i);
      return s == NA_STRING || LENGTH(s) == 0;
    };
    bool unnamed = false;
    if (n <= 16) {
      // One pass: a repeated name, or an element without a name.
      for (R_xlen_t i = 0; i < n; ++i) {
        const SEXP s = at(i);
        if (s == NA_STRING || s == R_BlankString) {
          unnamed = true;
          continue;
        }
        for (R_xlen_t j = 0; j < i; ++j)
          if (at(j) == s) return true;
      }
    } else {
      // A hash table of the CHARSXP addresses, filled at most half, with
      // linear probing: one pass, where sorting took a millisecond for 20000
      // keys.
      int bits = 5;
      while ((R_xlen_t{1} << bits) < 2 * n) ++bits;
      const size_t mask = (size_t{1} << bits) - 1;
      std::vector<SEXP> table(mask + 1, nullptr);
      for (R_xlen_t i = 0; i < n; ++i) {
        const SEXP s = at(i);
        if (unnamed_at(i)) {
          unnamed = true;
          continue;
        }
        size_t h = static_cast<size_t>(
            (static_cast<uint64_t>(reinterpret_cast<uintptr_t>(s)) * 0x9E3779B97F4A7C15ull) >>
            (64 - bits));
        while (table[h] != nullptr) {
          if (table[h] == s) return true;
          h = (h + 1) & mask;
        }
        table[h] = s;
      }
    }
    if (mixed_encodings(names, n, at)) [[unlikely]] return true;
    if (!unnamed) return false;
    if (frame) return true;
    // A position as key may equal a name such as "2".
    for (R_xlen_t i = 0; i < n; ++i) {
      if (unnamed_at(i)) continue;
      const char c = CHAR(at(i))[0];
      if (c >= '0' && c <= '9') return true;
    }
    return false;
  }

  // Whether the names hold text other than ASCII in more than one encoding.
  // Equal text in different encodings, such as "caf\xe9" in latin1 and in
  // UTF-8, is held in different CHARSXPs, which keys_clash() does not compare;
  // R then works out the keys, in UTF-8. ASCII text is never marked, so
  // names that are all ASCII are only checked; the last two such sets of
  // names are remembered (ascii_names_), so that the keys of records, also
  // of records holding an object, cost a comparison.
  template <class At>
  bool mixed_encodings(SEXP names, R_xlen_t n, At at) const {
    for (int k = 0; k < 2; ++k) {
      const std::vector<SEXP>& seen = ascii_names_[k];
      if (static_cast<size_t>(n) != seen.size()) continue;
      R_xlen_t i = 0;
      while (i < n && at(i) == seen[static_cast<size_t>(i)]) ++i;
      if (i == n) {
        ascii_last_ = k;
        return false;
      }
    }
    bool ascii = true;
#if defined(R_VERSION) && R_VERSION >= R_Version(4, 5, 0)
    // R marks each CHARSXP as ASCII when it is made, so no bytes are read.
    // Rf_charIsASCII() is in the API from R 4.5.0.
    for (R_xlen_t i = 0; i < n && ascii; ++i) ascii = Rf_charIsASCII(at(i));
#else
    for (R_xlen_t i = 0; i < n && ascii; ++i) {
      for (const char* c = CHAR(at(i)); *c; ++c) {
        if (static_cast<unsigned char>(*c) >= 0x80) {
          ascii = false;
          break;
        }
      }
    }
#endif
    if (ascii) {
      // Replace the set that was not used last.
      ascii_last_ = 1 - ascii_last_;
      std::vector<SEXP>& seen = ascii_names_[ascii_last_];
      seen.resize(static_cast<size_t>(n));
      for (R_xlen_t i = 0; i < n; ++i) seen[static_cast<size_t>(i)] = at(i);
      return false;
    }
    bool utf8 = false, latin1 = false;
    for (R_xlen_t i = 0; i < n; ++i) {
      const cetype_t ce = Rf_getCharCE(STRING_ELT(names, i));
      if (ce == CE_UTF8) utf8 = true;
      else if (ce == CE_LATIN1) latin1 = true;
    }
    if (!utf8 && !latin1) return false;
    if (utf8 && latin1) return true;
    // Text that is not marked, in the native encoding, next to marked text.
    for (R_xlen_t i = 0; i < n; ++i) {
      SEXP s = STRING_ELT(names, i);
      if (s == NA_STRING || Rf_getCharCE(s) != CE_NATIVE) continue;
      for (const char* p = CHAR(s); *p; ++p)
        if (static_cast<unsigned char>(*p) >= 0x80) return true;
    }
    return false;
  }

  bool pretty() const noexcept { return opt_.indent >= 0; }

  GLZ_ALWAYS_INLINE void separator() {
    if (pretty()) {
      out_.ensure(2);
      char* p = out_.cur();
      p[0] = ','; p[1] = ' ';
      out_.set_cur(p + 2);
    } else {
      out_.put(',');
    }
  }

  GLZ_ALWAYS_INLINE void colon() {
    if (pretty()) {
      out_.ensure(2);
      char* p = out_.cur();
      p[0] = ':'; p[1] = ' ';
      out_.set_cur(p + 2);
    } else {
      out_.put(':');
    }
  }

  void newline(unsigned depth) {
    if (!pretty()) return;
    const size_t spaces = static_cast<size_t>(depth) * static_cast<size_t>(opt_.indent);
    if (spaces < 1024) {
      out_.ensure(1 + spaces);
      char* p = out_.cur();
      *p++ = '\n';
      if (spaces) std::memset(p, ' ', spaces);
      out_.set_cur(p + spaces);
    } else {
      out_.put('\n');
      char pad[256];
      std::memset(pad, ' ', sizeof(pad));
      size_t rem = spaces;
      while (rem > 0) {
        const size_t chunk = rem > sizeof(pad) ? sizeof(pad) : rem;
        out_.append(pad, chunk);
        rem -= chunk;
      }
    }
  }

  static void interrupt(R_xlen_t i) {
    if ((i & 65535) == 0) glazelite::check_interrupt();
  }

  // Determines how an atomic vector is written. Date-times are converted by
  // R's own formatting code; the result is protected by `guard`.
  // With `convert` given and options::convert set, a vector that has to be
  // rewritten in R (see foreign()) sets *convert instead of raising an error.
  // As in jsonlite, where the first class with a method decides, classes
  // without a meaning here are passed over when another class has one.
  vec classify(SEXP x, protect_guard& guard, bool* convert = nullptr) const {
    vec v;
    v.x = x;
    const bool may_convert = convert != nullptr && opt_.convert != R_NilValue;
    bool factor = false, date = false, datetime = false, int64 = false, json = false;
    bool known = false, unknown = false;
    if (Rf_isObject(x)) {
      SEXP cls = Rf_getAttrib(x, R_ClassSymbol);
      if (TYPEOF(cls) == STRSXP) {
        for (R_xlen_t i = 0, n = XLENGTH(cls); i < n; ++i) {
          const char* name = CHAR(STRING_ELT(cls, i));
          if (!std::strcmp(name, "AsIs")) v.asis = true;
          else if (!std::strcmp(name, "scalar")) v.unbox = true;
          else if (!std::strcmp(name, "factor") || !std::strcmp(name, "ordered")) factor = known = true;
          else if (!std::strcmp(name, "Date")) date = known = true;
          else if (!std::strcmp(name, "POSIXct") || !std::strcmp(name, "POSIXlt") ||
                   !std::strcmp(name, "POSIXt")) datetime = known = true;
          else if (!std::strcmp(name, "integer64")) int64 = known = true;
          else if (!std::strcmp(name, "json")) json = known = true;
          // Classes that change nothing in the output: as in jsonlite, a time
          // series is written as its values (and an "mts" as its matrix), and
          // "matrix" and "array" only name what the dimensions already say.
          else if (!std::strcmp(name, "numeric") || !std::strcmp(name, "integer") ||
                   !std::strcmp(name, "character") || !std::strcmp(name, "logical") ||
                   !std::strcmp(name, "glazelite_json") ||
                   !std::strcmp(name, "glazelite_toml") ||
                   !std::strcmp(name, "glazelite_yaml") ||
                   !std::strcmp(name, "noquote") || !std::strcmp(name, "ts") ||
                   !std::strcmp(name, "mts") || !std::strcmp(name, "matrix") ||
                   !std::strcmp(name, "array")) known = true;
          else if (may_convert && !known &&
                   (!std::strcmp(name, "hms") || !std::strcmp(name, "ITime") ||
                    !std::strcmp(name, "blob") || !std::strcmp(name, "vctrs_vctr"))) {
            // Classes that jsonlite writes through their own method, which
            // comes first here.
            *convert = true;
            return v;
          } else if (may_convert) unknown = true;
          else throw std::runtime_error(std::string("unsupported R class: ") + name);
        }
      }
      if (unknown && !known) {
        *convert = true;  // R gives jsonlite's error, or writes it with force = TRUE
        return v;
      }
    }
    if (datetime) {
      SEXP call = guard.add(Rf_lang2(opt_.time_format, x));
      int failed = 0;
      SEXP res = R_tryEvalSilent(call, R_GlobalEnv, &failed);
      forget_names();
      if (failed || res == nullptr)
        throw std::runtime_error("could not convert date-time values");
      v.x = guard.add(res);
      if (Rf_inherits(res, "glazelite_convert_error"))
        callback_error(res, "could not convert date-time values");
      if (opt_.literals()) {
        if (TYPEOF(v.x) != REALSXP) throw std::runtime_error("could not convert date-time values");
        v.k = kind::stamp;
      } else if (TYPEOF(v.x) == STRSXP) v.k = kind::str;
      else if (TYPEOF(v.x) == REALSXP)
        v.k = opt_.posixt == options::posix::mongo ? kind::mongo
            : opt_.always_decimal ? kind::epoch : kind::real;
      else throw std::runtime_error("could not convert date-time values");
      v.bind_pointers();
      return v;
    }
    switch (TYPEOF(x)) {
      case LGLSXP: v.k = kind::lgl; break;
      case INTSXP: v.k = kind::integer; break;
      case REALSXP: v.k = kind::real; break;
      case STRSXP: v.k = kind::str; break;
      default:
        if (may_convert) {
          *convert = true;
          return v;
        }
        throw std::runtime_error("unsupported R type");
    }
    if (json && opt_.json_verbatim && v.k == kind::str && !factor && !date && !int64) {
      v.k = kind::verbatim;
    } else if (int64) {
      if (v.k != kind::real || factor || date) throw std::runtime_error("invalid integer64");
      v.k = kind::int64;
    } else if (factor) {
      v.levels = Rf_getAttrib(x, R_LevelsSymbol);
      if (v.k != kind::integer || TYPEOF(v.levels) != STRSXP)
        throw std::runtime_error("invalid factor");
      v.k = kind::factor;
      v.nlevels = XLENGTH(v.levels);
    } else if (date) {
      if (v.k != kind::integer && v.k != kind::real)
        throw std::runtime_error("invalid Date");
      if (!opt_.date_epoch) v.k = kind::date;
      else if (v.k == kind::real && opt_.always_decimal && !opt_.literals()) v.k = kind::epoch;
    }
    v.bind_pointers();
    return v;
  }

  GLZ_ALWAYS_INLINE void write_int_raw(int value) {
    out_.ensure(16);
    out_.set_cur(glz::to_chars_40kb(out_.cur(), static_cast<int32_t>(value)));
  }

  GLZ_ALWAYS_INLINE void write_int_val(int value) {
    if (value == NA_INTEGER) missing("NA");
    else write_int_raw(value);
  }

  // Element i of an integer64 vector: the bits of the double.
  static GLZ_ALWAYS_INLINE int64_t int64_at(const vec& v, R_xlen_t i) {
    const double d = v.reals ? v.reals[i] : REAL_ELT(v.x, i);
    int64_t value;
    std::memcpy(&value, &d, sizeof value);
    return value;
  }

  // Exact digits, never a decimal point: jsonlite ignores `digits` and
  // `always_decimal` for integer64 as well.
  GLZ_ALWAYS_INLINE void write_int64_val(int64_t value) {
    if (value == kNaInteger64) { missing("NA"); return; }
    out_.ensure(24);
    out_.set_cur(glz::to_chars(out_.cur(), value));
  }

  GLZ_ALWAYS_INLINE void write_lgl_val(int value) {
    if (value == NA_LOGICAL) missing("NA");
    else if (value) {
      out_.ensure(4);
      std::memcpy(out_.cur(), "true", 4);
      out_.advance(4);
    } else {
      out_.ensure(5);
      std::memcpy(out_.cur(), "false", 5);
      out_.advance(5);
    }
  }

  GLZ_ALWAYS_INLINE void write_real_val(double value) {
    if (std::isfinite(value)) [[likely]] {
      number(value);
    } else {
      write_nonfinite(value);
    }
  }

  void write_nonfinite(double value) {
    if (R_IsNA(value)) missing("NA");
    else if (opt_.literals()) out_.literal(R_IsNaN(value) ? "@nan" : value < 0 ? "@-inf" : "@inf");
    else if (R_IsNaN(value)) missing("NaN");
    else missing(value < 0 ? "-Inf" : "Inf");
  }

  GLZ_ALWAYS_INLINE void number(double v) {
    if (opt_.digits == NA_INTEGER) [[likely]] {
      out_.ensure(40);
      char* start = out_.cur();
      char* end = glz::to_chars(start, v);
      if (opt_.always_decimal) [[unlikely]] {
        bool has_dot_or_exp = false;
        for (const char* p = start; p < end; ++p) {
          if (*p == '.' || *p == 'E' || *p == 'e') { has_dot_or_exp = true; break; }
        }
        if (!has_dot_or_exp) {
          end[0] = '.';
          end[1] = '0';
          end += 2;
        }
      }
      out_.set_cur(end);
      return;
    }
    number_rounded(v);
  }

  // snprintf(), which format_general() uses outside Windows, writes the
  // decimal separator of the C locale that is in force.
  // R starts with the "C" locale for numbers, but Sys.setlocale() and
  // libraries loaded into the session can change it, and "1,5" is two numbers
  // in JSON. Whatever stands where the point belongs becomes one point; a
  // separator can be longer than one byte. `v` is finite, so the text holds
  // no letters other than the exponent's.
  static int point_as_decimal_separator(char* buf, int len) noexcept {
    int out = 0;
    for (int i = 0; i < len; ++i) {
      const char c = buf[i];
      if ((c >= '0' && c <= '9') || c == '-' || c == '+' || c == 'e' || c == 'E' || c == '.') {
        buf[out++] = c;
      } else if (out == 0 || buf[out - 1] != '.') {
        buf[out++] = '.';
      }
    }
    return out;
  }

  // `decimal`: whether always_decimal applies.
  void number_rounded(double v, bool decimal = true) {
    // Rounded output follows jsonlite: fixed notation for ordinary values,
    // and a number of significant digits for very large or small ones.
    char buf[64];
    int len;
    const double a = std::fabs(v);
    if (opt_.digits_signif) {
      // jsonlite gives at most 17 significant digits, enough for any double;
      // toTOML() and toYAML() keep their limit of 15.
      const int most = opt_.literals() ? 15 : 17;
      len = glazelite::format_general(buf, sizeof(buf), opt_.digits > most ? most : opt_.digits, v);
    } else if (opt_.digits < 10 && a < 2147483647.0 && a > 1e-5) {
      len = format_fixed(v, buf, opt_.digits);
    } else {
      const double magnitude = a > 0 ? std::ceil(std::log10(a)) : 1.0;
      const double significant = std::fmin(17.0, std::fmax(1.0, magnitude) + opt_.digits);
      len = glazelite::format_general(buf, sizeof(buf), static_cast<int>(significant), v);
    }
    len = point_as_decimal_separator(buf, len);
    if (decimal && opt_.always_decimal) {
      bool all_digits = true;
      for (int i = 0; i < len; ++i) {
        const char c = buf[i];
        if (!((c >= '0' && c <= '9') || c == '-')) { all_digits = false; break; }
      }
      if (all_digits) {
        buf[len++] = '.';
        buf[len++] = '0';
      }
    }
    out_.append(buf, static_cast<size_t>(len));
  }

  GLZ_ALWAYS_INLINE void string(SEXP s) {
    if (s == NA_STRING) [[unlikely]] { missing("NA"); return; }
    const char* raw = CHAR(s);
    const size_t raw_len = static_cast<size_t>(Rf_length(s));
    if (is_safe_ascii(raw, raw_len)) [[likely]] {
      if (!out_.file_mode() || raw_len + 2 <= output::kFileChunk) [[likely]] {
        out_.ensure(raw_len + 2);
        char* p = out_.cur();
        *p++ = '"';
        if (raw_len) std::memcpy(p, raw, raw_len);
        p += raw_len;
        *p++ = '"';
        out_.set_cur(p);
      } else {
        out_.put('"');
        out_.append(raw, raw_len);
        out_.put('"');
      }
      return;
    }
    string_slow(s, raw, raw_len);
  }

  void string_slow(SEXP s, const char* raw, size_t raw_len) {
    if (Rf_getCharCE(s) == CE_BYTES) throw std::runtime_error(kBytesError);
    const char* data = Rf_translateCharUTF8(s);
    const size_t n = (data == raw) ? raw_len : std::strlen(data);
    if (n <= 4096) {
      out_.ensure(n * 6 + 2);
      char* p = out_.cur();
      *p++ = '"';
      size_t start = 0;
      for (size_t i = 0; i < n; ++i) {
        const unsigned char c = static_cast<unsigned char>(data[i]);
        if (!kNeedsEscape[c]) continue;
        if (i > start) {
          std::memcpy(p, data + start, i - start);
          p += (i - start);
        }
        p = write_escaped_byte(p, c);
        start = i + 1;
      }
      if (n > start) {
        std::memcpy(p, data + start, n - start);
        p += (n - start);
      }
      *p++ = '"';
      out_.set_cur(p);
      return;
    }
    // Escape long strings in runs so file output stays bounded.
    out_.put('"');
    size_t start = 0;
    for (size_t i = 0; i < n; ++i) {
      const unsigned char c = static_cast<unsigned char>(data[i]);
      if (!kNeedsEscape[c]) continue;
      if (i > start) out_.append(data + start, i - start);
      char esc[6];
      const char* end = write_escaped_byte(esc, c);
      out_.append(esc, static_cast<size_t>(end - esc));
      start = i + 1;
      if ((i & 1048575) == 0) glazelite::check_interrupt();
    }
    if (n > start) out_.append(data + start, n - start);
    out_.put('"');
  }

  GLZ_ALWAYS_INLINE void missing(const char* label) {
    if (opt_.na_string) {
      const size_t len = std::strlen(label);
      out_.ensure(len + 2);
      char* p = out_.cur();
      *p++ = '"';
      std::memcpy(p, label, len);
      p += len;
      *p++ = '"';
      out_.set_cur(p);
    } else {
      out_.ensure(4);
      std::memcpy(out_.cur(), "null", 4);
      out_.advance(4);
    }
  }

  void date(double days) {
    if (std::isfinite(days) && std::fabs(days) > 1e9 && opt_.toml)
      throw std::runtime_error("TOML has no date outside the years 0 to 9999");
    if (!std::isfinite(days) || std::fabs(days) > 1e9) { missing("NA"); return; }
    int64_t year;
    unsigned month, day;
    civil_from_days(static_cast<int64_t>(std::floor(days)), year, month, day);
    // toYAML() writes a date outside these years as a string, below.
    if (opt_.toml || (opt_.yaml && year >= 0 && year <= 9999)) [[unlikely]] {
      if (year < 0 || year > 9999)
        throw std::runtime_error("TOML has no date outside the years 0 to 9999");
      char buf[40];
      const int len = std::snprintf(buf, sizeof(buf), "@%04u-%02u-%02u",
                                    static_cast<unsigned>(year), month, day);
      out_.append(buf, static_cast<size_t>(len));
      return;
    }
    if (year >= 0 && year <= 9999) [[likely]] {
      out_.ensure(12);
      char* p = out_.cur();
      const unsigned y = static_cast<unsigned>(year);
      p[0] = '"';
      std::memcpy(p + 1, &glz::itoa_impl::digit_pairs[y / 100], 2);
      std::memcpy(p + 3, &glz::itoa_impl::digit_pairs[y % 100], 2);
      p[5] = '-';
      std::memcpy(p + 6, &glz::itoa_impl::digit_pairs[month], 2);
      p[8] = '-';
      std::memcpy(p + 9, &glz::itoa_impl::digit_pairs[day], 2);
      p[11] = '"';
      out_.set_cur(p + 12);
      return;
    }
    char buf[40];
    const int len = std::snprintf(buf, sizeof(buf), "\"%04lld-%02u-%02u\"",
                                  static_cast<long long>(year), month, day);
    out_.append(buf, static_cast<size_t>(len));
  }

  // For toTOML() and toYAML(): a date with a time, in UTC, to the
  // microsecond, which is what the seconds of a POSIXct can tell apart for
  // dates of this century. toYAML() writes one outside the years 0 to 9999
  // as a string.
  void stamp(double seconds) {
    if (!std::isfinite(seconds)) { missing("NA"); return; }
    const double scaled = std::round(seconds * 1e6);
    if (std::fabs(scaled) > 4e17)
      throw std::runtime_error(opt_.toml ? "TOML has no date outside the years 0 to 9999"
                                         : "a date with a time is too far from 1970 to be written");
    const int64_t micros = static_cast<int64_t>(scaled);
    int64_t whole = micros / 1000000, fraction = micros % 1000000;
    if (fraction < 0) { fraction += 1000000; --whole; }
    int64_t days = whole / 86400, clock = whole % 86400;
    if (clock < 0) { clock += 86400; --days; }
    int64_t year;
    unsigned month, day;
    civil_from_days(days, year, month, day);
    const bool in_range = year >= 0 && year <= 9999;
    if (!in_range && opt_.toml)
      throw std::runtime_error("TOML has no date outside the years 0 to 9999");
    char buf[80];
    int len = std::snprintf(buf, sizeof(buf), "%s%04lld-%02u-%02uT%02u:%02u:%02u",
                            in_range ? "@" : "\"", static_cast<long long>(year), month, day,
                            static_cast<unsigned>(clock / 3600),
                            static_cast<unsigned>(clock / 60 % 60),
                            static_cast<unsigned>(clock % 60));
    if (fraction != 0) {
      len += std::snprintf(buf + len, sizeof(buf) - static_cast<size_t>(len), ".%06u",
                           static_cast<unsigned>(fraction));
      while (buf[len - 1] == '0') --len;
    }
    buf[len++] = 'Z';
    if (!in_range) buf[len++] = '"';
    out_.append(buf, static_cast<size_t>(len));
  }

  // Whether toTOML() and toYAML() write this cell of a data frame although
  // is_missing() holds for it: inf and nan are values in TOML and YAML.
  bool toml_keeps(const vec& v, R_xlen_t i) const {
    if (!opt_.literals() || v.k != kind::real) return false;
    return !R_IsNA(v.reals ? v.reals[i] : REAL_ELT(v.x, i));
  }

  // Whether the label of this factor code is NA, a level made with addNA().
  // It is written as a missing value unless factors are written as integers.
  bool na_level(const vec& v, int code) const {
    return !opt_.factor_integer && code >= 1 && code <= v.nlevels &&
           STRING_ELT(v.levels, code - 1) == NA_STRING;
  }

  // A cell of a list column that holds a single missing value (but not NaN),
  // which toTOML() leaves out of its row like NULL.
  static bool missing_cell(SEXP x) {
    if (XLENGTH(x) != 1) return false;
    switch (TYPEOF(x)) {
      case LGLSXP: return LOGICAL_ELT(x, 0) == NA_LOGICAL;
      case INTSXP: {
        const int code = INTEGER_ELT(x, 0);
        if (code == NA_INTEGER) return true;
        if (!Rf_isFactor(x)) return false;
        SEXP levels = Rf_getAttrib(x, R_LevelsSymbol);
        return TYPEOF(levels) == STRSXP && code >= 1 && code <= XLENGTH(levels) &&
               STRING_ELT(levels, code - 1) == NA_STRING;
      }
      case REALSXP: {
        if (Rf_inherits(x, "integer64")) {
          const double d = REAL_ELT(x, 0);
          int64_t value;
          std::memcpy(&value, &d, sizeof value);
          return value == kNaInteger64;
        }
        return R_IsNA(REAL_ELT(x, 0));
      }
      case STRSXP: return STRING_ELT(x, 0) == NA_STRING;
      default: return false;
    }
  }

  bool is_missing(const vec& v, R_xlen_t i) const {
    switch (v.k) {
      case kind::lgl: return (v.ints ? v.ints[i] : LOGICAL_ELT(v.x, i)) == NA_LOGICAL;
      case kind::integer: return (v.ints ? v.ints[i] : INTEGER_ELT(v.x, i)) == NA_INTEGER;
      case kind::int64: return int64_at(v, i) == kNaInteger64;
      case kind::factor: {
        const int code = v.ints ? v.ints[i] : INTEGER_ELT(v.x, i);
        return code == NA_INTEGER || na_level(v, code);
      }
      case kind::str:
      case kind::verbatim:
#if defined(R_VERSION) && R_VERSION >= R_Version(4, 5, 0)
        return (v.strs ? v.strs[i] : STRING_ELT(v.x, i)) == NA_STRING;
#else
        return STRING_ELT(v.x, i) == NA_STRING;
#endif
      case kind::date:
        if (TYPEOF(v.x) == INTSXP) return (v.ints ? v.ints[i] : INTEGER_ELT(v.x, i)) == NA_INTEGER;
        return !std::isfinite(v.reals ? v.reals[i] : REAL_ELT(v.x, i));
      default: return !std::isfinite(v.reals ? v.reals[i] : REAL_ELT(v.x, i));
    }
  }

  void scalar(const vec& v, R_xlen_t i) {
    switch (v.k) {
      case kind::str:
#if defined(R_VERSION) && R_VERSION >= R_Version(4, 5, 0)
        string(v.strs ? v.strs[i] : STRING_ELT(v.x, i));
#else
        string(STRING_ELT(v.x, i));
#endif
        break;
      case kind::lgl:
        write_lgl_val(v.ints ? v.ints[i] : LOGICAL_ELT(v.x, i));
        break;
      case kind::integer:
        write_int_val(v.ints ? v.ints[i] : INTEGER_ELT(v.x, i));
        break;
      case kind::real:
        write_real_val(v.reals ? v.reals[i] : REAL_ELT(v.x, i));
        break;
      case kind::int64:
        write_int64_val(int64_at(v, i));
        break;
      case kind::factor: {
        const int code = v.ints ? v.ints[i] : INTEGER_ELT(v.x, i);
        if (code == NA_INTEGER) { missing("NA"); break; }
        if (code < 1 || code > v.nlevels) throw std::runtime_error("invalid factor level");
        if (opt_.factor_integer) write_int_raw(code);
        else string(STRING_ELT(v.levels, code - 1));
        break;
      }
      case kind::date: {
        if (TYPEOF(v.x) == INTSXP) {
          const int days = v.ints ? v.ints[i] : INTEGER_ELT(v.x, i);
          if (days == NA_INTEGER) missing("NA");
          else date(days);
        } else {
          date(v.reals ? v.reals[i] : REAL_ELT(v.x, i));
        }
        break;
      }
      case kind::mongo: {
        const double ms = v.reals ? v.reals[i] : REAL_ELT(v.x, i);
        if (!std::isfinite(ms)) { missing("NA"); break; }
        out_.ensure(52);
        char* p = out_.cur();
        std::memcpy(p, "{\"$date\":", 9);
        p = glz::to_chars(p + 9, ms);
        *p++ = '}';
        out_.set_cur(p);
        break;
      }
      case kind::stamp:
        stamp(v.reals ? v.reals[i] : REAL_ELT(v.x, i));
        break;
      case kind::verbatim:
        verbatim(STRING_ELT(v.x, i));
        break;
      case kind::epoch: {
        const double d = v.reals ? v.reals[i] : REAL_ELT(v.x, i);
        if (!std::isfinite(d)) {
          write_nonfinite(d);
        } else if (opt_.digits == NA_INTEGER) {
          out_.ensure(40);
          out_.set_cur(glz::to_chars(out_.cur(), d));
        } else {
          number_rounded(d, false);
        }
        break;
      }
    }
  }

  void vector(const vec& v, R_xlen_t n) {
    if (v.k == kind::verbatim) [[unlikely]] {
      // jsonlite inserts the text as it is, without an array around it;
      // several texts cannot form one value.
      if (n != 1)
        throw std::runtime_error("json_verbatim = TRUE needs JSON text of length one, not " +
                                 std::to_string(n));
      scalar(v, 0);
      return;
    }
    out_.put('[');
    if (n == 0) { out_.put(']'); return; }

    // Tight specialized loops for the common compact vector types.
    if (!pretty()) {
      if (v.k == kind::real && opt_.digits == NA_INTEGER && !opt_.always_decimal) {
        vector_real_fast(v, n);
        out_.put(']');
        return;
      }
      if (v.k == kind::integer) {
        vector_int_fast(v, n);
        out_.put(']');
        return;
      }
      if (v.k == kind::lgl) {
        vector_lgl_fast(v, n);
        out_.put(']');
        return;
      }
      if (v.k == kind::factor && !opt_.factor_integer && v.nlevels > 0 && v.nlevels <= 65536) {
        vector_factor_fast(v, n);
        out_.put(']');
        return;
      }
    }

    for (R_xlen_t i = 0; i < n; ++i) {
      if (i) separator();
      scalar(v, i);
      interrupt(i);
    }
    out_.put(']');
  }

  void vector_real_fast(const vec& v, R_xlen_t n) {
    // Chunk size chosen so worst-case output (chunk * 36) fits comfortably in
    // one 64 KiB file buffer (1024 * 36 = 36864 < 65536).
    constexpr R_xlen_t kBlock = 1024;
    double region[kBlock];
    const double* base = v.reals;
    for (R_xlen_t pos = 0; pos < n; ) {
      R_xlen_t cnt = n - pos;
      if (cnt > kBlock) cnt = kBlock;
      const double* src = base ? (base + pos) : (REAL_GET_REGION(v.x, pos, cnt, region), region);
      out_.ensure(static_cast<size_t>(cnt) * 36 + 8);
      char* cur = out_.cur();
      R_xlen_t j = 0;
      if (pos == 0) {
        const double val = src[0];
        if (std::isfinite(val)) [[likely]] {
          cur = glz::to_chars(cur, val);
        } else {
          out_.set_cur(cur);
          write_nonfinite(val);
          cur = out_.cur();
        }
        j = 1;
      }
      for (; j < cnt; ++j) {
        *cur++ = ',';
        const double val = src[j];
        if (std::isfinite(val)) [[likely]] {
          cur = glz::to_chars(cur, val);
        } else {
          out_.set_cur(cur);
          write_nonfinite(val);
          cur = out_.cur();
        }
      }
      out_.set_cur(cur);
      pos += cnt;
      if ((pos & 65535) == 0) glazelite::check_interrupt();
    }
  }

  void vector_int_fast(const vec& v, R_xlen_t n) {
    constexpr R_xlen_t kBlock = 2048;
    int region[kBlock];
    const int* base = v.ints;
    for (R_xlen_t pos = 0; pos < n; ) {
      R_xlen_t cnt = n - pos;
      if (cnt > kBlock) cnt = kBlock;
      const int* src = base ? (base + pos) : (INTEGER_GET_REGION(v.x, pos, cnt, region), region);
      out_.ensure(static_cast<size_t>(cnt) * 14 + 8);
      char* cur = out_.cur();
      R_xlen_t j = 0;
      if (pos == 0) {
        const int val = src[0];
        if (val != NA_INTEGER) [[likely]] cur = glz::to_chars_40kb(cur, static_cast<int32_t>(val));
        else if (opt_.na_string) { std::memcpy(cur, "\"NA\"", 4); cur += 4; }
        else { std::memcpy(cur, "null", 4); cur += 4; }
        j = 1;
      }
      for (; j < cnt; ++j) {
        *cur++ = ',';
        const int val = src[j];
        if (val != NA_INTEGER) [[likely]] {
          cur = glz::to_chars_40kb(cur, static_cast<int32_t>(val));
        } else if (opt_.na_string) {
          std::memcpy(cur, "\"NA\"", 4);
          cur += 4;
        } else {
          std::memcpy(cur, "null", 4);
          cur += 4;
        }
      }
      out_.set_cur(cur);
      pos += cnt;
      if ((pos & 65535) == 0) glazelite::check_interrupt();
    }
  }

  void vector_lgl_fast(const vec& v, R_xlen_t n) {
    constexpr R_xlen_t kBlock = 4096;
    int region[kBlock];
    const int* base = v.ints;
    for (R_xlen_t pos = 0; pos < n; ) {
      R_xlen_t cnt = n - pos;
      if (cnt > kBlock) cnt = kBlock;
      const int* src = base ? (base + pos) : (LOGICAL_GET_REGION(v.x, pos, cnt, region), region);
      out_.ensure(static_cast<size_t>(cnt) * 6 + 8);
      char* cur = out_.cur();
      for (R_xlen_t j = 0; j < cnt; ++j) {
        if (pos + j > 0) *cur++ = ',';
        const int val = src[j];
        if (val == NA_LOGICAL) {
          if (opt_.na_string) { std::memcpy(cur, "\"NA\"", 4); cur += 4; }
          else { std::memcpy(cur, "null", 4); cur += 4; }
        } else if (val) {
          std::memcpy(cur, "true", 4);
          cur += 4;
        } else {
          std::memcpy(cur, "false", 5);
          cur += 5;
        }
      }
      out_.set_cur(cur);
      pos += cnt;
      if ((pos & 65535) == 0) glazelite::check_interrupt();
    }
  }

  // The text of a missing value, as missing("NA") writes it.
  std::string_view na_text() const { return opt_.na_string ? "\"NA\"" : "null"; }

  void vector_factor_fast(const vec& v, R_xlen_t n) {
    std::vector<std::string> level_json(static_cast<size_t>(v.nlevels));
    for (R_xlen_t k = 0; k < v.nlevels; ++k) {
      level_json[static_cast<size_t>(k)] = encode_charsxp(STRING_ELT(v.levels, k), na_text());
    }
    const int* base = v.ints;
    for (R_xlen_t i = 0; i < n; ++i) {
      if (i) out_.put(',');
      const int code = base ? base[i] : INTEGER_ELT(v.x, i);
      if (code == NA_INTEGER) {
        missing("NA");
      } else {
        if (code < 1 || code > v.nlevels) throw std::runtime_error("invalid factor level");
        const std::string& s = level_json[static_cast<size_t>(code - 1)];
        if (s.empty()) [[unlikely]] throw std::runtime_error(kBytesError);
        out_.append(s.data(), s.size());
      }
      interrupt(i);
    }
  }

  void object(SEXP x, SEXP names, unsigned depth) {
    const R_xlen_t n = XLENGTH(x);
    if (TYPEOF(names) != STRSXP || XLENGTH(names) != n)
      throw std::runtime_error("invalid names");
    protect_guard guard;
    names = object_keys(names, guard, false);
    out_.put('{');
    for (R_xlen_t i = 0; i < n; ++i) {
      if (i) out_.put(',');
      newline(depth + 1);
      key(STRING_ELT(names, i), i);
      colon();
      value(VECTOR_ELT(x, i), depth + 1);
      interrupt(i);
    }
    if (n) newline(depth);
    out_.put('}');
  }

  // Checks a data frame and prepares its columns for row-wise writing. All
  // columns must provide the same number of rows, so that the row writers
  // never index past the end of a column.
  frame_info prepare_frame(SEXP x, protect_guard& guard, unsigned depth) const {
    if (depth > 1000) throw std::runtime_error("JSON nesting is too deep");
    if (TYPEOF(x) != VECSXP) throw std::runtime_error("invalid data frame");
    frame_info f;
    const R_xlen_t ncol = XLENGTH(x);
    f.names = Rf_getAttrib(x, R_NamesSymbol);
    if (ncol > 0 && (TYPEOF(f.names) != STRSXP || XLENGTH(f.names) != ncol))
      throw std::runtime_error("data frame columns must be named");
    // Automatic row names are expanded into a new vector, so protect them.
    SEXP row_names = guard.add(Rf_getAttrib(x, R_RowNamesSymbol));
    f.cols.resize(static_cast<size_t>(ncol));
    const char* col_sep = pretty() ? ": " : ":";
    SEXP keys = ncol > 0 ? object_keys(f.names, guard, true) : f.names;
    // jsonlite writes raw and complex columns differently in records than
    // elsewhere (see .convert()); with dataframe = "columns", a column is
    // written as a value of its own.
    const bool in_records = opt_.dataframe != options::layout::columns;
    for (R_xlen_t j = 0; j < ncol; ++j) {
      column& col = f.cols[static_cast<size_t>(j)];
      col.x = VECTOR_ELT(x, j);
      col.key_first = encode_charsxp(STRING_ELT(keys, j), "\"NA\"");
      if (col.key_first.empty()) throw std::runtime_error(kBytesError);
      col.key_first += col_sep;
      col.key_comma.reserve(col.key_first.size() + 1);
      col.key_comma.push_back(',');
      col.key_comma.append(col.key_first);

      R_xlen_t rows = 0;
      for (int step = 0;; ++step) {
        if (step > 100) throw std::runtime_error("could not convert a data frame column to JSON");
        SEXP dim = Rf_getAttrib(col.x, R_DimSymbol);
        if (Rf_inherits(col.x, "data.frame")) {
          col.nested = std::make_unique<frame_info>(prepare_frame(col.x, guard, depth + 1));
          rows = col.nested->rows;
          f.all_plain = false;
          break;
        }
        if (TYPEOF(col.x) == VECSXP && !Rf_inherits(col.x, "POSIXlt") &&
            !(opt_.convert != R_NilValue && (Rf_isS4(col.x) || Rf_inherits(col.x, "blob")))) {
          if (dim != R_NilValue) {
            // A list matrix or array; toTOML() and toYAML() keep rejecting it.
            if (opt_.literals())
              throw std::runtime_error("data frame columns with dimensions must be atomic matrices");
            array_layout(dim, XLENGTH(col.x), depth + 1, 1, col.lens, col.steps);
            col.is_array = true;
            rows = INTEGER(dim)[0];
            f.all_plain = false;
            break;
          }
          col.is_list = true;
          rows = XLENGTH(col.x);
          f.all_plain = false;
          break;
        }
        bool convert = false;
        col.v = classify(col.x, guard, &convert);
        if (!convert) break;
        if (!in_records) {
          col.foreign = true;
          rows = (TYPEOF(dim) == INTSXP && XLENGTH(dim) >= 1) ? INTEGER(dim)[0] : Rf_xlength(col.x);
          f.all_plain = false;
          break;
        }
        col.x = this->convert(col.x, true, guard);
        if (Rf_inherits(col.x, "glazelite_verbatim"))
          throw std::runtime_error("could not convert a data frame column to JSON");
      }
      if (!col.nested && !col.is_list && !col.is_array && !col.foreign) {
        SEXP dim = Rf_getAttrib(col.x, R_DimSymbol);
        if (col.v.k == kind::verbatim) f.all_plain = false;
        if (col.v.k == kind::factor && !opt_.factor_integer && col.v.nlevels > 0 &&
            col.v.nlevels <= 65536) {
          col.level_json.resize(static_cast<size_t>(col.v.nlevels));
          for (R_xlen_t k = 0; k < col.v.nlevels; ++k) {
            col.level_json[static_cast<size_t>(k)] = encode_charsxp(STRING_ELT(col.v.levels, k), na_text());
            if (col.level_json[static_cast<size_t>(k)].size() > col.max_level_len)
              col.max_level_len = col.level_json[static_cast<size_t>(k)].size();
          }
        }
        // An array of one dimension is written as a vector, and one of more
        // than two as slices of its first dimension, as in jsonlite.
        // toTOML() and toYAML() keep rejecting them.
        const bool plain_dim = !opt_.literals() && TYPEOF(dim) == INTSXP;
        if (plain_dim && XLENGTH(dim) == 1) {
          rows = XLENGTH(col.v.x);
        } else if (plain_dim && XLENGTH(dim) > 2) {
          array_layout(dim, XLENGTH(col.v.x), depth + 1, 1, col.lens, col.steps);
          col.is_array = true;
          rows = INTEGER(dim)[0];
          f.all_plain = false;
        } else if (dim != R_NilValue) {
          if (TYPEOF(dim) != INTSXP || XLENGTH(dim) != 2 ||
              INTEGER(dim)[0] < 0 || INTEGER(dim)[1] < 0 ||
              static_cast<R_xlen_t>(INTEGER(dim)[0]) * INTEGER(dim)[1] != XLENGTH(col.v.x))
            throw std::runtime_error("data frame columns with dimensions must be atomic matrices");
          col.is_matrix = true;
          col.nrow = INTEGER(dim)[0];
          col.ncol = INTEGER(dim)[1];
          rows = col.nrow;
          f.all_plain = false;
        } else {
          rows = XLENGTH(col.v.x);
        }
      }
      if (j == 0) f.rows = rows;
      else if (rows != f.rows)
        throw std::runtime_error("data frame columns differ in their number of rows");
    }
    if (ncol == 0) f.rows = row_names == R_NilValue ? 0 : XLENGTH(row_names);
    // Character row names are data and are written as "_row", as in jsonlite.
    if (opt_.rownames != 0 && row_names != R_NilValue && XLENGTH(row_names) == f.rows &&
        (TYPEOF(row_names) == STRSXP || (opt_.rownames == 1 && TYPEOF(row_names) == INTSXP)) &&
        !(opt_.rownames == NA_LOGICAL && !opt_.literals() && all_digits(row_names)))
      f.row_names = row_names;
    // A column that is itself called "_row" would give the key twice. As in
    // jsonlite, the row names then take the place of that column; unlike
    // jsonlite, the caller is told (see row_column_replaced()).
    if (f.row_names != R_NilValue) {
      for (R_xlen_t j = 0; j < ncol; ++j) {
        if (std::strcmp(CHAR(STRING_ELT(f.names, j)), "_row") != 0) continue;
        column& col = f.cols[static_cast<size_t>(j)];
        col.x = f.row_names;
        col.is_list = false;
        col.is_matrix = false;
        col.is_array = false;
        col.lens.clear();
        col.steps.clear();
        col.foreign = false;
        col.nrow = col.ncol = 0;
        col.nested.reset();
        col.level_json.clear();
        col.max_level_len = 0;
        col.v = classify(col.x, guard);
        f.row_names = R_NilValue;
        f.all_plain = true;
        for (const column& c : f.cols)
          if (c.nested || c.is_list || c.is_matrix || c.is_array || c.foreign ||
              c.v.k == kind::verbatim)
            f.all_plain = false;
        row_column_replaced_ = true;
        break;
      }
    }
    // A column whose key only became "_row", such as ".row" with no_dots,
    // keeps it. As in jsonlite (make.unique() over the keys and "_row"),
    // the row names then get the first free "_row.<n>".
    if (f.row_names != R_NilValue && ncol > 0 && TYPEOF(keys) == STRSXP) {
      auto taken = [&](const std::string& k) {
        for (R_xlen_t j = 0; j < ncol; ++j)
          if (k == CHAR(STRING_ELT(keys, j))) return true;
        return false;
      };
      if (taken("_row")) {
        std::string k;
        for (int n = 1;; ++n) {
          k = "_row." + std::to_string(n);
          if (!taken(k)) break;
        }
        f.row_key = "\"" + k + "\"";
      }
    }
    // Compute per-row worst-case size for the single-ensure fast path (short
    // strings up to 128 bytes are written directly without extra ensure calls).
    if (f.all_plain) {
      size_t bound = 16;
      for (const column& col : f.cols) {
        bound += col.key_comma.size();
        switch (col.v.k) {
          case kind::integer: bound += 16; break;
          case kind::int64:   bound += 24; break;
          case kind::real:    bound += 40; break;
          case kind::lgl:     bound += 6; break;
          case kind::str:     bound += 132; break;
          case kind::factor:  bound += opt_.factor_integer ? 16 : (col.max_level_len + 4); break;
          case kind::date:    bound += 40; break;
          case kind::mongo:   bound += 52; break;
          case kind::stamp:   bound += 40; break;
          case kind::verbatim: break;  // never plain
          case kind::epoch:   bound += 40; break;
        }
      }
      f.fast_row_bound = bound;
    }
    return f;
  }

  // Whether every row name consists of digits only. jsonlite does not write
  // such character row names unless rownames = TRUE.
  static bool all_digits(SEXP row_names) {
    if (TYPEOF(row_names) != STRSXP) return false;
    for (R_xlen_t i = 0, n = XLENGTH(row_names); i < n; ++i) {
      SEXP s = STRING_ELT(row_names, i);
      if (s == NA_STRING || Rf_length(s) == 0) return false;
      for (const char* p = CHAR(s); *p; ++p)
        if (*p < '0' || *p > '9') return false;
    }
    return true;
  }

  bool can_use_fast_frame(const frame_info& f) const noexcept {
    return f.all_plain && opt_.dataframe == options::layout::rows &&
           !pretty() && !opt_.na_string && !opt_.na_given &&
           opt_.digits == NA_INTEGER && !opt_.always_decimal;
  }

  void row_name(const frame_info& f, R_xlen_t row) {
    if (TYPEOF(f.row_names) == STRSXP) string(STRING_ELT(f.row_names, row));
    else write_int_raw(INTEGER_ELT(f.row_names, row));
  }

  // Fast single-pass row writer for compact plain data frames: reserves one
  // row upfront and keeps the output pointer in a register across all fields.
  void frame_row_fast(const frame_info& f, R_xlen_t row) {
    const bool single_ensure = (f.fast_row_bound <= 32768);
    if (single_ensure) out_.ensure(f.fast_row_bound);
    else out_.ensure(2);
    char* p = out_.cur();
    *p++ = '{';
    bool first = true;
    const size_t ncol = f.cols.size();
    for (size_t j = 0; j < ncol; ++j) {
      const column& col = f.cols[j];
      const vec& v = col.v;
      const std::string& key = first ? col.key_first : col.key_comma;
      const size_t klen = key.size();
      switch (v.k) {
        case kind::integer: {
          const int val = v.ints ? v.ints[row] : INTEGER_ELT(v.x, row);
          if (val == NA_INTEGER) continue;
          first = false;
          if (!single_ensure) { out_.set_cur(p); out_.ensure(klen + 16); p = out_.cur(); }
          std::memcpy(p, key.data(), klen);
          p = glz::to_chars_40kb(p + klen, static_cast<int32_t>(val));
          break;
        }
        case kind::int64: {
          const int64_t val = int64_at(v, row);
          if (val == kNaInteger64) continue;
          first = false;
          if (!single_ensure) { out_.set_cur(p); out_.ensure(klen + 24); p = out_.cur(); }
          std::memcpy(p, key.data(), klen);
          p = glz::to_chars(p + klen, val);
          break;
        }
        case kind::real: {
          const double val = v.reals ? v.reals[row] : REAL_ELT(v.x, row);
          if (!std::isfinite(val)) continue;
          first = false;
          if (!single_ensure) { out_.set_cur(p); out_.ensure(klen + 40); p = out_.cur(); }
          std::memcpy(p, key.data(), klen);
          p = glz::to_chars(p + klen, val);
          break;
        }
        case kind::lgl: {
          const int val = v.ints ? v.ints[row] : LOGICAL_ELT(v.x, row);
          if (val == NA_LOGICAL) continue;
          first = false;
          if (!single_ensure) { out_.set_cur(p); out_.ensure(klen + 6); p = out_.cur(); }
          std::memcpy(p, key.data(), klen);
          p += klen;
          if (val) { std::memcpy(p, "true", 4); p += 4; }
          else { std::memcpy(p, "false", 5); p += 5; }
          break;
        }
        case kind::str: {
#if defined(R_VERSION) && R_VERSION >= R_Version(4, 5, 0)
          SEXP s = v.strs ? v.strs[row] : STRING_ELT(v.x, row);
#else
          SEXP s = STRING_ELT(v.x, row);
#endif
          if (s == NA_STRING) continue;
          first = false;
          const char* raw = CHAR(s);
          const size_t raw_len = static_cast<size_t>(Rf_length(s));
          if (single_ensure && raw_len <= 128 && is_safe_ascii(raw, raw_len)) [[likely]] {
            std::memcpy(p, key.data(), klen);
            p += klen;
            *p++ = '"';
            if (raw_len) std::memcpy(p, raw, raw_len);
            p += raw_len;
            *p++ = '"';
          } else {
            out_.set_cur(p);
            out_.append(key.data(), klen);
            string(s);
            if (single_ensure) out_.ensure(f.fast_row_bound);
            p = out_.cur();
          }
          break;
        }
        case kind::factor: {
          const int code = v.ints ? v.ints[row] : INTEGER_ELT(v.x, row);
          if (code == NA_INTEGER || na_level(v, code)) continue;
          if (code < 1 || code > v.nlevels) throw std::runtime_error("invalid factor level");
          first = false;
          if (opt_.factor_integer) {
            if (!single_ensure) { out_.set_cur(p); out_.ensure(klen + 16); p = out_.cur(); }
            std::memcpy(p, key.data(), klen);
            p = glz::to_chars_40kb(p + klen, static_cast<int32_t>(code));
          } else if (!col.level_json.empty()) {
            const std::string& lv = col.level_json[static_cast<size_t>(code - 1)];
            if (lv.empty()) [[unlikely]] throw std::runtime_error(kBytesError);
            if (single_ensure) [[likely]] {
              std::memcpy(p, key.data(), klen);
              std::memcpy(p + klen, lv.data(), lv.size());
              p += klen + lv.size();
            } else {
              out_.set_cur(p);
              out_.append(key.data(), klen);
              out_.append(lv.data(), lv.size());
              p = out_.cur();
            }
          } else {
            out_.set_cur(p);
            out_.append(key.data(), klen);
            string(STRING_ELT(v.levels, code - 1));
            if (single_ensure) out_.ensure(f.fast_row_bound);
            p = out_.cur();
          }
          break;
        }
        case kind::date: {
          double days;
          if (TYPEOF(v.x) == INTSXP) {
            const int d = v.ints ? v.ints[row] : INTEGER_ELT(v.x, row);
            if (d == NA_INTEGER) continue;
            days = d;
          } else {
            days = v.reals ? v.reals[row] : REAL_ELT(v.x, row);
            if (!std::isfinite(days)) continue;
          }
          first = false;
          out_.set_cur(p);
          out_.append(key.data(), klen);
          date(days);
          if (single_ensure) out_.ensure(f.fast_row_bound);
          p = out_.cur();
          break;
        }
        case kind::mongo: {
          const double ms = v.reals ? v.reals[row] : REAL_ELT(v.x, row);
          if (!std::isfinite(ms)) continue;
          first = false;
          if (!single_ensure) { out_.set_cur(p); out_.ensure(klen + 52); p = out_.cur(); }
          std::memcpy(p, key.data(), klen);
          p += klen;
          std::memcpy(p, "{\"$date\":", 9);
          p = glz::to_chars(p + 9, ms);
          *p++ = '}';
          break;
        }
        case kind::stamp:
          break;  // toTOML() and toYAML() set always_decimal, which rules this path out
        case kind::verbatim:
          break;  // never plain, see prepare_frame()
        case kind::epoch:
          break;  // only with always_decimal, which rules this path out
      }
    }
    if (f.row_names != R_NilValue) {
      out_.set_cur(p);
      if (!first) out_.put(',');
      out_.literal(f.row_key);
      out_.put(':');
      row_name(f, row);
      out_.put('}');
      return;
    }
    if (!single_ensure) { out_.set_cur(p); out_.put('}'); return; }
    *p++ = '}';
    out_.set_cur(p);
  }

  void frame_row(const frame_info& f, R_xlen_t row, unsigned depth) {
    const bool values = opt_.dataframe == options::layout::values;
    out_.put(values ? '[' : '{');
    bool first = true;
    auto begin_field = [&](const column& col) {
      if (!first) {
        if (values) separator();
        else out_.put(',');
      }
      first = false;
      if (!values) {
        newline(depth + 1);
        out_.append(col.key_first.data(), col.key_first.size());
      }
    };
    for (size_t j = 0; j < f.cols.size(); ++j) {
      const column& col = f.cols[j];
      const bool plain = !col.nested && !col.is_list && !col.is_matrix && !col.is_array;
      // Missing fields are omitted from records unless `na` is given, as in
      // jsonlite. toYAML() writes them as null, which keeps the column where
      // every row lacks it.
      if (plain && !values && ((!opt_.na_given && !opt_.na_string && !opt_.yaml) ||
                               col.v.k == kind::verbatim) &&
          is_missing(col.v, row) && !toml_keeps(col.v, row)) continue;
      // TOML has no null: a cell of a list column that is NULL or a single
      // missing value is left out as well.
      if (opt_.toml && col.is_list &&
          (VECTOR_ELT(col.x, row) == R_NilValue || missing_cell(VECTOR_ELT(col.x, row))))
        continue;
      begin_field(col);
      if (col.nested) {
        // A data-frame column contributes its own row as a nested record.
        frame_row(*col.nested, row, depth + 1);
      } else if (col.is_list) {
        value(VECTOR_ELT(col.x, row), depth + 1);
      } else if (col.is_array) {
        // A list matrix or a higher array contributes the slice of its row.
        if (TYPEOF(col.x) == VECSXP) list_level(col.x, col.lens, col.steps, 0, row, depth + 1);
        else array_level(col.v, col.lens, col.steps, 0, row, depth + 1);
      } else if (col.is_matrix) {
        // A matrix column contributes its row as an array.
        out_.put('[');
        for (R_xlen_t k = 0; k < col.ncol; ++k) {
          if (k) separator();
          scalar(col.v, row + k * col.nrow);
        }
        out_.put(']');
      } else if (col.v.k == kind::factor && !col.level_json.empty()) {
        const int code = col.v.ints ? col.v.ints[row] : INTEGER_ELT(col.v.x, row);
        if (code == NA_INTEGER) missing("NA");
        else if (code < 1 || code > col.v.nlevels) throw std::runtime_error("invalid factor level");
        else {
          const std::string& lv = col.level_json[static_cast<size_t>(code - 1)];
          if (lv.empty()) [[unlikely]] throw std::runtime_error(kBytesError);
          out_.append(lv.data(), lv.size());
        }
      } else {
        scalar(col.v, row);
      }
    }
    if (f.row_names != R_NilValue) {
      if (!first) {
        if (values) separator();
        else out_.put(',');
      }
      first = false;
      if (!values) {
        newline(depth + 1);
        out_.literal(f.row_key);
        colon();
      }
      row_name(f, row);
    }
    if (!values && !first) newline(depth);
    out_.put(values ? ']' : '}');
  }

  void frame(SEXP x, unsigned depth) {
    protect_guard guard;
    const frame_scope scope(*this);
    const frame_info f = prepare_frame(x, guard, depth);
    if (opt_.dataframe == options::layout::columns) {
      out_.put('{');
      bool first = true;
      for (size_t j = 0; j < f.cols.size(); ++j) {
        const column& col = f.cols[j];
        if (!first) out_.put(',');
        first = false;
        newline(depth + 1);
        out_.append(col.key_first.data(), col.key_first.size());
        if (!col.nested && !col.is_list && !col.is_matrix && !col.is_array && !col.foreign)
          vector(col.v, f.rows);
        else value(col.x, depth + 1, true);
      }
      if (f.row_names != R_NilValue) {
        if (!first) out_.put(',');
        first = false;
        newline(depth + 1);
        out_.literal(f.row_key);
        colon();
        out_.put('[');
        for (R_xlen_t i = 0; i < f.rows; ++i) {
          if (i) separator();
          row_name(f, i);
        }
        out_.put(']');
      }
      if (!first) newline(depth);
      out_.put('}');
      return;
    }
    out_.put('[');
    if (can_use_fast_frame(f)) {
      for (R_xlen_t r = 0; r < f.rows; ++r) {
        if (r) out_.put(',');
        frame_row_fast(f, r);
        interrupt(r);
      }
    } else {
      for (R_xlen_t r = 0; r < f.rows; ++r) {
        if (r) out_.put(',');
        newline(depth + 1);
        frame_row(f, r, depth + 1);
        interrupt(r);
      }
      if (f.rows) newline(depth);
    }
    out_.put(']');
  }

  void array(SEXP x, SEXP dim, unsigned depth) {
    if (TYPEOF(x) == VECSXP) {
      list_array(x, dim, depth);
      return;
    }
    protect_guard guard;
    bool convert = false;
    const vec v = classify(x, guard, &convert);
    if (convert) {
      // A complex or raw matrix, say: R rewrites it and keeps its dimensions.
      foreign(x, depth, false);
      return;
    }
    std::vector<R_xlen_t> lens, steps;
    array_layout(dim, XLENGTH(v.x), depth, 0, lens, steps);
    array_level(v, lens, steps, 0, 0, depth);
  }

  // A list matrix or array, as jsonlite writes it: nested arrays of its
  // elements, which are written without auto_unbox and keep_vec_names.
  // toTOML() and toYAML() keep rejecting it.
  [[gnu::cold, gnu::noinline]] void list_array(SEXP x, SEXP dim, unsigned depth) {
    if (opt_.literals()) throw std::runtime_error("unsupported array type");
    std::vector<R_xlen_t> lens, steps;
    array_layout(dim, XLENGTH(x), depth, 0, lens, steps);
    list_level(x, lens, steps, 0, 0, depth);
  }

  void list_level(SEXP x, const std::vector<R_xlen_t>& lens, const std::vector<R_xlen_t>& steps,
                  size_t level, R_xlen_t offset, unsigned depth) {
    const R_xlen_t n = lens[level];
    const bool leaf = level + 1 == lens.size();
    out_.put('[');
    for (R_xlen_t i = 0; i < n; ++i) {
      if (i) {
        if (leaf) separator();
        else out_.put(',');
      }
      const R_xlen_t index = offset + i * steps[level];
      if (leaf) {
        const boxed_scope scope(*this);
        value(VECTOR_ELT(x, index), depth + 1);
      } else {
        newline(depth + 1);
        list_level(x, lens, steps, level + 1, index, depth + 1);
      }
      interrupt(++array_steps_);
    }
    if (n && !leaf) newline(depth);
    out_.put(']');
  }

  // The nesting levels of an array with dimensions `dim` and `length`
  // elements, outermost first, from dimension `first` on: their lengths and
  // the distances between their elements. The dimensions are in their
  // order, or with matrix = "columnmajor" in reverse order, as in jsonlite.
  // A data frame column passes `first` = 1: its rows are the slices of the
  // first dimension.
  void array_layout(SEXP dim, R_xlen_t length, unsigned depth, R_xlen_t first,
                    std::vector<R_xlen_t>& lens, std::vector<R_xlen_t>& steps) const {
    if (TYPEOF(dim) != INTSXP || XLENGTH(dim) <= first)
      throw std::runtime_error("invalid array dimensions");
    const R_xlen_t ndim = XLENGTH(dim);
    if (ndim > 1000 || depth > 1000 - ndim)
      throw std::runtime_error("JSON nesting is too deep");
    std::vector<R_xlen_t> strides(static_cast<size_t>(ndim), 0);
    R_xlen_t size = 1;
    for (R_xlen_t axis = 0; axis < ndim; ++axis) {
      const int n = INTEGER(dim)[axis];
      if (n == NA_INTEGER || n < 0)
        throw std::runtime_error("invalid array dimensions");
      // An empty array never indexes data. Avoid overflow even when zero
      // dimensions accompany large, otherwise unrepresentable products.
      if (length == 0) continue;
      strides[static_cast<size_t>(axis)] = size;
      if (n && size > R_XLEN_T_MAX / n)
        throw std::runtime_error("array dimensions are too large");
      size *= n;
    }
    if (length != 0 && size != length)
      throw std::runtime_error("array dimensions do not match its length");
    const R_xlen_t nlevels = ndim - first;
    lens.resize(static_cast<size_t>(nlevels));
    steps.resize(static_cast<size_t>(nlevels));
    for (R_xlen_t level = 0; level < nlevels; ++level) {
      const R_xlen_t axis = opt_.columnmajor ? ndim - 1 - level : first + level;
      lens[static_cast<size_t>(level)] = INTEGER(dim)[axis];
      steps[static_cast<size_t>(level)] = strides[static_cast<size_t>(axis)];
    }
  }

  void array_level(const vec& v, const std::vector<R_xlen_t>& lens,
                   const std::vector<R_xlen_t>& strides, size_t level, R_xlen_t offset,
                   unsigned depth) {
    const R_xlen_t n = lens[level];
    const bool leaf = level + 1 == lens.size();
    out_.put('[');
    if (leaf && n > 0 && !pretty()) {
      const R_xlen_t stride = strides[level];
      if (v.k == kind::real && v.reals && opt_.digits == NA_INTEGER && !opt_.always_decimal) {
        const double* p = v.reals + offset;
        constexpr R_xlen_t kBlock = 1024;
        for (R_xlen_t pos = 0; pos < n; ) {
          R_xlen_t cnt = n - pos;
          if (cnt > kBlock) cnt = kBlock;
          out_.ensure(static_cast<size_t>(cnt) * 36 + 8);
          char* cur = out_.cur();
          for (R_xlen_t j = 0; j < cnt; ++j) {
            if (pos + j > 0) *cur++ = ',';
            const double val = p[(pos + j) * stride];
            if (std::isfinite(val)) [[likely]] {
              cur = glz::to_chars(cur, val);
            } else {
              out_.set_cur(cur);
              write_nonfinite(val);
              cur = out_.cur();
            }
          }
          out_.set_cur(cur);
          pos += cnt;
          array_steps_ += cnt;
          if ((array_steps_ & 65535) < cnt) glazelite::check_interrupt();
        }
        out_.put(']');
        return;
      }
      if (v.k == kind::integer && v.ints) {
        const int* p = v.ints + offset;
        constexpr R_xlen_t kBlock = 2048;
        for (R_xlen_t pos = 0; pos < n; ) {
          R_xlen_t cnt = n - pos;
          if (cnt > kBlock) cnt = kBlock;
          out_.ensure(static_cast<size_t>(cnt) * 14 + 8);
          char* cur = out_.cur();
          for (R_xlen_t j = 0; j < cnt; ++j) {
            if (pos + j > 0) *cur++ = ',';
            const int val = p[(pos + j) * stride];
            if (val != NA_INTEGER) [[likely]] {
              cur = glz::to_chars_40kb(cur, static_cast<int32_t>(val));
            } else if (opt_.na_string) {
              std::memcpy(cur, "\"NA\"", 4);
              cur += 4;
            } else {
              std::memcpy(cur, "null", 4);
              cur += 4;
            }
          }
          out_.set_cur(cur);
          pos += cnt;
          array_steps_ += cnt;
          if ((array_steps_ & 65535) < cnt) glazelite::check_interrupt();
        }
        out_.put(']');
        return;
      }
    }
    for (R_xlen_t i = 0; i < n; ++i) {
      if (i) {
        if (leaf) separator();
        else out_.put(',');
      }
      const R_xlen_t index = offset + i * strides[level];
      if (leaf) scalar(v, index);
      else {
        newline(depth + 1);
        array_level(v, lens, strides, level + 1, index, depth + 1);
      }
      interrupt(++array_steps_);
    }
    if (n && !leaf) newline(depth);
    out_.put(']');
  }
};

const char* path_option(SEXP path) {
  if (TYPEOF(path) != STRSXP || XLENGTH(path) != 1 || STRING_ELT(path, 0) == NA_STRING)
    throw std::runtime_error("path must be one string");
  return Rf_translateChar(STRING_ELT(path, 0));
}

SEXP as_r_string(const output& out) {
  if (out.size() > static_cast<size_t>(INT_MAX))
    throw std::runtime_error("JSON exceeds R's string-size limit; use write_json()");
  return Rf_ScalarString(Rf_mkCharLenCE(out.data(), static_cast<int>(out.size()), CE_UTF8));
}

// Warns, after all C++ objects of the call are gone, that a column named
// "_row" was replaced by the row names.
SEXP warn_row_column(SEXP result, bool replaced) {
  if (replaced) {
    PROTECT(result);
    Rf_warning("%s",
               "the row names were written in place of the data frame column "
               "named '_row'; rename that column or set rownames = FALSE to keep it");
    UNPROTECT(1);
  }
  return result;
}

// Gives jsonlite's message for keep_vec_names = TRUE, after all C++ objects
// of the call are gone: a calling handler for messages may leave the call.
SEXP tell_vec_names(SEXP result, bool kept) {
  if (kept) {
    PROTECT(result);
    SEXP text = PROTECT(Rf_mkString(
        "Input to asJSON(keep_vec_names=TRUE) is a named vector. In a future version of "
        "jsonlite, this option will not be supported, and named vectors will be translated "
        "into arrays instead of objects. If you want JSON object output, please use a named "
        "list instead. See ?toJSON."));
    SEXP call = PROTECT(Rf_lang2(Rf_install("message"), text));
    Rf_eval(call, R_BaseEnv);
    UNPROTECT(3);
  }
  return result;
}

}  // namespace

// See glazelite.h.
std::string glazelite::write_generated_json(SEXP x, SEXP opts, bool& row_column_replaced) {
  const options opt(opts);
  output out(nullptr, false, estimate_size(x));
  out.too_large(opt.toml ? "the TOML text exceeds R's string-size limit"
                         : "the YAML text exceeds R's string-size limit");
  writer w(out, opt);
  w.value(x);
  out.finish();
  row_column_replaced = w.row_column_replaced();
  return std::string(out.data(), out.size());
}

extern "C" SEXP glazelite_to_json(SEXP x, SEXP opts) {
  bool replaced = false, kept = false;
  SEXP result = glazelite::guarded([&]() -> SEXP {
    const options opt(opts);
    output out(nullptr, false, estimate_size(x));
    writer w(out, opt);
    w.value(x);
    out.finish();
    replaced = w.row_column_replaced();
    kept = w.vec_names_kept();
    return as_r_string(out);
  });
  return tell_vec_names(warn_row_column(result, replaced), kept);
}

extern "C" SEXP glazelite_write_json(SEXP x, SEXP path, SEXP opts) {
  bool replaced = false, kept = false;
  SEXP result = glazelite::guarded([&]() -> SEXP {
    const options opt(opts);
    output out(path_option(path));
    writer w(out, opt);
    w.value(x);
    if (opt.indent >= 0) out.put('\n');
    out.finish();
    replaced = w.row_column_replaced();
    kept = w.vec_names_kept();
    return R_NilValue;
  });
  return tell_vec_names(warn_row_column(result, replaced), kept);
}

// Writes the records of one batch as newline-delimited JSON. With a path
// they are appended to that file; without one they are returned as a string.
// `range` holds the first and the last record to write (one-based), or is
// NULL for the whole batch.
extern "C" SEXP glazelite_stream_batch(SEXP x, SEXP path, SEXP opts, SEXP range) {
  bool replaced = false, kept = false;
  SEXP result = glazelite::guarded([&]() -> SEXP {
    const options opt(opts);
    R_xlen_t from = 0, to = -1;
    if (range != R_NilValue) {
      if (TYPEOF(range) != REALSXP || XLENGTH(range) != 2 ||
          !(REAL(range)[0] >= 1) || !(REAL(range)[1] >= 0))
        throw std::runtime_error("invalid record range");
      from = static_cast<R_xlen_t>(REAL(range)[0]) - 1;
      to = static_cast<R_xlen_t>(REAL(range)[1]);
    }
    if (path == R_NilValue) {
      output out;
      writer w(out, opt);
      w.stream_batch(x, from, to);
      out.finish();
      replaced = w.row_column_replaced();
      kept = w.vec_names_kept();
      return as_r_string(out);
    }
    output out(path_option(path), true);
    writer w(out, opt);
    w.stream_batch(x, from, to);
    out.finish();
    replaced = w.row_column_replaced();
    kept = w.vec_names_kept();
    return R_NilValue;
  });
  return tell_vec_names(warn_row_column(result, replaced), kept);
}

#endif  // GLAZELITE_NO_BACKEND
