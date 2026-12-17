// Base64 as jsonlite encodes and decodes it, and the JSON writer behind
// serializeJSON(). This file uses nothing but the R API and the C++17
// library, so it is part of every build, also the one without the Glaze
// backend (see glazelite.h): base64_enc(), base64_dec() and serializeJSON()
// keep working there.
#include "glazelite.h"

#include <climits>
#include <cmath>
#include <cstdint>
#include <cstring>
#include <string>

namespace {

// ---- base64 ------------------------------------------------------------------

constexpr char kBase64[] =
    "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/";
constexpr char kBase64Url[] =
    "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-_";

// jsonlite starts a new line after every 72 characters (18 groups of three
// bytes) of the full groups, and adds no newline after the last line: an
// input of 54 bytes ends with a newline, one of 55 bytes does not. The
// URL-safe variant keeps the line breaks and drops the padding.
size_t base64_length(size_t n, bool url, size_t newline_length) {
  const size_t groups = n / 3, rest = n % 3;
  size_t length = groups * 4 + groups / 18 * newline_length;
  if (rest) length += url ? rest + 1 : 4;
  return length;
}

// Writes the text for n bytes at `out` and returns its end; `newline` is
// what is written for each line break.
char* base64_encode(const unsigned char* in, size_t n, char* out, bool url,
                    const char* newline = "\n") {
  const char* table = url ? kBase64Url : kBase64;
  const size_t newline_length = std::strlen(newline);
  const unsigned char* const end = in + n;
  int groups_on_line = 0;
  while (end - in >= 3) {
    const unsigned a = in[0], b = in[1], c = in[2];
    out[0] = table[a >> 2];
    out[1] = table[((a & 0x03u) << 4) | (b >> 4)];
    out[2] = table[((b & 0x0fu) << 2) | (c >> 6)];
    out[3] = table[c & 0x3fu];
    out += 4;
    in += 3;
    if (++groups_on_line == 18) {
      std::memcpy(out, newline, newline_length);
      out += newline_length;
      groups_on_line = 0;
    }
  }
  if (end - in == 1) {
    const unsigned a = in[0];
    *out++ = table[a >> 2];
    *out++ = table[(a & 0x03u) << 4];
    if (!url) {
      *out++ = '=';
      *out++ = '=';
    }
  } else if (end - in == 2) {
    const unsigned a = in[0], b = in[1];
    *out++ = table[a >> 2];
    *out++ = table[((a & 0x03u) << 4) | (b >> 4)];
    *out++ = table[(b & 0x0fu) << 2];
    if (!url) *out++ = '=';
  }
  return out;
}

// The value of each byte in the alphabet, '=' as zero, and 0x80 for every
// other byte, which the decoder skips (line breaks, spaces, but also '-',
// '_' and any other character), as jsonlite does.
struct decode_table {
  unsigned char value[256];
  decode_table() {
    std::memset(value, 0x80, sizeof value);
    for (int i = 0; i < 64; ++i) value[static_cast<unsigned char>(kBase64[i])] = static_cast<unsigned char>(i);
    value[static_cast<unsigned char>('=')] = 0;
  }
};

const decode_table& decoder() {
  static const decode_table table;
  return table;
}

// The same, with '-' and '_' also standing for 62 and 63.
const decode_table& url_decoder() {
  static const decode_table table = [] {
    decode_table t;
    t.value[static_cast<unsigned char>('-')] = 62;
    t.value[static_cast<unsigned char>('_')] = 63;
    return t;
  }();
  return table;
}

// ---- serializeJSON() -----------------------------------------------------------

// Bytes that are escaped in JSON strings: '"', '\\' and the control
// characters below U+0020. DEL and all other bytes are written as they are,
// as jsonlite does.
inline bool needs_escape(unsigned char c) { return c < 0x20 || c == '"' || c == '\\'; }

constexpr const char* kBytesError = "strings with \"bytes\" encoding cannot be written";

// Writes the decimal digits of v at p and returns their end.
char* write_int(char* p, int v) {
  unsigned u = v < 0 ? 0u - static_cast<unsigned>(v) : static_cast<unsigned>(v);
  char digits[12];
  int k = 0;
  do {
    digits[k++] = static_cast<char>('0' + u % 10);
    u /= 10;
  } while (u);
  if (v < 0) *p++ = '-';
  while (k) *p++ = digits[--k];
  return p;
}

// Fixed notation with at most `digits` decimals and no trailing zeros, with
// the rounding of jsonlite (the same function as in glaze_writer.cpp).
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
    if (frac >= pow10[digits]) { frac = 0; ++whole; }
  }
  if (digits == 0) {
    diff = value - whole;
    if (diff > 0.5 || (diff == 0.5 && (whole & 1))) ++whole;
    frac = 0;
  }
  char* p = out;
  if (negative) *p++ = '-';
  int length = static_cast<int>(write_int(p, whole) - out);
  if (frac != 0) {
    char text[16];
    int n = std::snprintf(text, sizeof text, "%0*u", digits, static_cast<unsigned>(frac));
    while (n > 0 && text[n - 1] == '0') --n;
    out[length++] = '.';
    std::memcpy(out + length, text, static_cast<size_t>(n));
    length += n;
  }
  return length;
}

// snprintf(), which format_general() uses outside Windows, writes the
// decimal separator of the C locale in force, which
// libraries can change; whatever stands where the point belongs becomes one
// point.
int point_as_decimal_separator(char* buf, int len) {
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

class serializer {
 public:
  // `digits` is NA_INTEGER for 15 significant digits; `indent` is
  // NA_INTEGER for compact output, otherwise the number of spaces per
  // level, or of tabs if it is negative.
  serializer(int digits, bool signif, int indent)
      : digits_(digits), signif_(signif), pretty_(indent != NA_INTEGER),
        unit_(indent == NA_INTEGER ? 0 : (indent < 0 ? -indent : indent)),
        pad_char_(indent != NA_INTEGER && indent < 0 ? '\t' : ' ') {}

  std::string& text() { return out_; }

  // A node of the tree that .serialize_tree() builds in R:
  // NULL is {}; a list of class "glazelite_scalar" is the string in it; a
  // list of class "glazelite_base64" is the base64 text of the raw vector in
  // it; another list is an object if it has names and an array otherwise;
  // an atomic vector is an array of its values, whatever its attributes.
  void value(SEXP x, int indent) {
    switch (TYPEOF(x)) {
      case NILSXP:
        out_ += "{}";
        return;
      case LGLSXP:
      case INTSXP:
      case REALSXP:
      case STRSXP:
        atomic(x);
        return;
      case VECSXP:
        break;
      default:
        throw std::runtime_error("serializeJSON(): unexpected node in the serialized tree");
    }
    SEXP cls = Rf_getAttrib(x, R_ClassSymbol);
    if (cls != R_NilValue) {
      const char* name = TYPEOF(cls) == STRSXP && XLENGTH(cls) > 0 ? CHAR(STRING_ELT(cls, 0)) : "";
      if (std::strcmp(name, "glazelite_scalar") == 0 && XLENGTH(x) == 1 &&
          TYPEOF(VECTOR_ELT(x, 0)) == STRSXP && XLENGTH(VECTOR_ELT(x, 0)) == 1) {
        string(STRING_ELT(VECTOR_ELT(x, 0), 0));
        return;
      }
      if (std::strcmp(name, "glazelite_base64") == 0 && XLENGTH(x) == 1 &&
          TYPEOF(VECTOR_ELT(x, 0)) == RAWSXP) {
        base64(VECTOR_ELT(x, 0));
        return;
      }
      throw std::runtime_error("serializeJSON(): unexpected node in the serialized tree");
    }
    SEXP names = Rf_getAttrib(x, R_NamesSymbol);
    const R_xlen_t n = XLENGTH(x);
    const bool object = names != R_NilValue;
    if (object && (TYPEOF(names) != STRSXP || XLENGTH(names) != n)) {
      throw std::runtime_error("serializeJSON(): invalid names in the serialized tree");
    }
    if (n == 0) {
      out_ += object ? "{}" : "[]";
      return;
    }
    out_ += object ? '{' : '[';
    const int inner = indent + unit_;
    for (R_xlen_t i = 0; i < n; ++i) {
      if (i) out_ += ',';
      if (pretty_) newline(inner);
      if (object) {
        string(STRING_ELT(names, i));
        out_ += pretty_ ? ": " : ":";
      }
      value(VECTOR_ELT(x, i), inner);
    }
    if (pretty_) newline(indent);
    out_ += object ? '}' : ']';
  }

 private:
  std::string out_;
  int digits_;
  bool signif_;
  bool pretty_;
  int unit_;
  char pad_char_;
  R_xlen_t since_check_ = 0;

  void newline(int indent) {
    out_ += '\n';
    out_.append(static_cast<size_t>(indent), pad_char_);
  }

  void tick() {
    if (++since_check_ >= (1 << 20)) {
      since_check_ = 0;
      glazelite::check_interrupt();
    }
  }

  // ALTREP vectors (such as compact sequences) are read element by element,
  // which never allocates; other vectors through their data pointer.
  void atomic(SEXP x) {
    const R_xlen_t n = XLENGTH(x);
    const char* separator = pretty_ ? ", " : ",";
    const bool altrep = ALTREP(x) != 0;
    out_ += '[';
    switch (TYPEOF(x)) {
      case LGLSXP: {
        const int* p = altrep ? nullptr : LOGICAL_RO(x);
        for (R_xlen_t i = 0; i < n; ++i) {
          if (i) out_ += separator;
          const int v = p ? p[i] : LOGICAL_ELT(x, i);
          out_ += v == NA_LOGICAL ? "null" : v ? "true" : "false";
          tick();
        }
        break;
      }
      case INTSXP: {
        const int* p = altrep ? nullptr : INTEGER_RO(x);
        for (R_xlen_t i = 0; i < n; ++i) {
          if (i) out_ += separator;
          const int v = p ? p[i] : INTEGER_ELT(x, i);
          if (v == NA_INTEGER) {
            out_ += "\"NA\"";
          } else {
            char buf[16];
            out_.append(buf, static_cast<size_t>(write_int(buf, v) - buf));
          }
          tick();
        }
        break;
      }
      case REALSXP: {
        const double* p = altrep ? nullptr : REAL_RO(x);
        for (R_xlen_t i = 0; i < n; ++i) {
          if (i) out_ += separator;
          real(p ? p[i] : REAL_ELT(x, i));
          tick();
        }
        break;
      }
      default:
        for (R_xlen_t i = 0; i < n; ++i) {
          if (i) out_ += separator;
          string(STRING_ELT(x, i));
          tick();
        }
        break;
    }
    out_ += ']';
  }

  // jsonlite's num_to_char() with its default `na`: strings for the values
  // that JSON has no number for.
  void real(double v) {
    if (!std::isfinite(v)) {
      out_ += R_IsNA(v) ? "\"NA\"" : std::isnan(v) ? "\"NaN\"" : v > 0 ? "\"Inf\"" : "\"-Inf\"";
      return;
    }
    char buf[64];
    int len;
    const double a = std::fabs(v);
    if (digits_ == NA_INTEGER) {
      len = glazelite::format_general(buf, sizeof buf, 15, v);
    } else if (signif_) {
      len = glazelite::format_general(buf, sizeof buf, digits_ > 17 ? 17 : digits_, v);
    } else if (digits_ > -1 && digits_ < 10 && a < 2147483647.0 && a > 1e-5) {
      len = format_fixed(v, buf, digits_);
    } else {
      const double significant = std::ceil(std::fmin(17.0, std::fmax(1.0, std::log10(a)) + digits_));
      len = glazelite::format_general(buf, sizeof buf, static_cast<int>(significant), v);
    }
    if (len < 0 || len >= static_cast<int>(sizeof buf)) throw std::runtime_error("serializeJSON(): could not format a number");
    out_.append(buf, static_cast<size_t>(point_as_decimal_separator(buf, len)));
  }

  // The strings come from enc2utf8(): ASCII, UTF-8, or marked as "bytes".
  void string(SEXP s) {
    if (s == NA_STRING) {
      out_ += "null";
      return;
    }
    const char* p = CHAR(s);
    const size_t n = static_cast<size_t>(LENGTH(s));
    if (Rf_getCharCE(s) == CE_BYTES) {
      for (size_t i = 0; i < n; ++i) {
        if (static_cast<unsigned char>(p[i]) >= 0x80) throw std::runtime_error(kBytesError);
      }
    }
    out_ += '"';
    size_t start = 0;
    for (size_t i = 0; i < n; ++i) {
      const unsigned char c = static_cast<unsigned char>(p[i]);
      if (!needs_escape(c)) continue;
      out_.append(p + start, i - start);
      start = i + 1;
      switch (c) {
        case '"': out_ += "\\\""; break;
        case '\\': out_ += "\\\\"; break;
        case '\b': out_ += "\\b"; break;
        case '\f': out_ += "\\f"; break;
        case '\n': out_ += "\\n"; break;
        case '\r': out_ += "\\r"; break;
        case '\t': out_ += "\\t"; break;
        default: {
          static const char hex[] = "0123456789abcdef";
          const char esc[6] = {'\\', 'u', '0', '0', hex[c >> 4], hex[c & 15]};
          out_.append(esc, 6);
        }
      }
    }
    out_.append(p + start, n - start);
    out_ += '"';
  }

  // The base64 text as a JSON string, with its line breaks escaped.
  void base64(SEXP raw) {
    const size_t n = static_cast<size_t>(XLENGTH(raw));
    const size_t at = out_.size();
    out_.resize(at + base64_length(n, false, 2) + 2);
    char* begin = &out_[at];
    *begin = '"';
    char* end = base64_encode(RAW(raw), n, begin + 1, false, "\\n");
    *end++ = '"';
    out_.resize(at + static_cast<size_t>(end - begin));
  }
};

}  // namespace

// The bytes of a raw vector or of the one string of a character vector.
static const unsigned char* input_bytes(SEXP input, R_xlen_t& n) {
  if (TYPEOF(input) == RAWSXP) {
    n = XLENGTH(input);
    return RAW(input);
  }
  if (TYPEOF(input) == STRSXP && XLENGTH(input) == 1 && STRING_ELT(input, 0) != NA_STRING) {
    SEXP s = STRING_ELT(input, 0);
    n = LENGTH(s);
    return reinterpret_cast<const unsigned char*>(CHAR(s));
  }
  Rf_error("%s", "input must be a raw vector or one string");
  return nullptr;  // not reached
}

// base64_enc() and base64url_enc().
extern "C" SEXP glazelite_base64_encode(SEXP input, SEXP url_safe) {
  R_xlen_t length_in = 0;
  const unsigned char* in = input_bytes(input, length_in);
  const bool url = Rf_asLogical(url_safe) == TRUE;
  const size_t n = static_cast<size_t>(length_in);
  const size_t length = base64_length(n, url, 1);
  if (length > static_cast<size_t>(INT_MAX)) {
    Rf_error("%s", "the base64 text would be longer than the longest R string (2^31 - 1 bytes)");
  }
  char* buffer = R_alloc(length + 1, 1);
  char* end = base64_encode(in, n, buffer, url);
  SEXP text = PROTECT(Rf_mkCharLenCE(buffer, static_cast<int>(end - buffer), CE_NATIVE));
  SEXP out = PROTECT(Rf_allocVector(STRSXP, 1));
  SET_STRING_ELT(out, 0, text);
  UNPROTECT(2);
  return out;
}

// base64_dec() with jsonlite's rules: bytes outside the alphabet are
// skipped, the number of the others must be a multiple of four (none gives
// an empty result), every group of four gives three bytes, and only the
// padding of the last group shortens the result.
//
// With `url_safe`, base64url_dec() of one string that is all ASCII: '-' and
// '_' count as '+' and '/', and the padding that the number of characters
// other than CR and LF calls for is added, as jsonlite's R code does. Text
// with other bytes gives NULL, and the R code handles it.
extern "C" SEXP glazelite_base64_decode(SEXP input, SEXP url_safe) {
  R_xlen_t n = 0;
  const unsigned char* in = input_bytes(input, n);
  const bool url = Rf_asLogical(url_safe) == TRUE;
  const unsigned char* table = url ? url_decoder().value : decoder().value;
  R_xlen_t padding = 0;
  if (url) {
    R_xlen_t chars = 0;
    for (R_xlen_t i = 0; i < n; ++i) {
      const unsigned char c = in[i];
      if (c >= 0x80) return R_NilValue;
      if (c != '\r' && c != '\n') ++chars;
    }
    padding = chars % 4 ? 4 - chars % 4 : 0;
  }
  R_xlen_t count = 0;
  unsigned char last[4] = {0, 0, 0, 0};
  for (R_xlen_t i = 0; i < n; ++i) {
    if (table[in[i]] != 0x80) last[count++ & 3] = in[i];
  }
  for (R_xlen_t i = 0; i < padding; ++i) last[count++ & 3] = '=';
  if (count == 0) return Rf_allocVector(RAWSXP, 0);
  if (count % 4) Rf_error("%s", "Error in base64 decode");
  R_xlen_t length = count / 4 * 3;
  if (last[2] == '=') length -= 2;
  else if (last[3] == '=') length -= 1;
  SEXP out = PROTECT(Rf_allocVector(RAWSXP, length));
  unsigned char* dst = RAW(out);
  unsigned char* const dst_end = dst + length;
  unsigned block = 0;
  int filled = 0;
  for (R_xlen_t i = 0; i < n + padding; ++i) {
    const unsigned char v = i < n ? table[in[i]] : 0;
    if (v == 0x80) continue;
    block = (block << 6) | v;
    if (++filled == 4) {
      const unsigned char bytes[3] = {static_cast<unsigned char>(block >> 16),
                                      static_cast<unsigned char>(block >> 8),
                                      static_cast<unsigned char>(block)};
      for (int k = 0; k < 3 && dst < dst_end; ++k) *dst++ = bytes[k];
      block = 0;
      filled = 0;
    }
  }
  UNPROTECT(1);
  return out;
}

// The JSON text of the tree that serializeJSON() builds.
extern "C" SEXP glazelite_serialize_json(SEXP tree, SEXP digits, SEXP signif, SEXP indent) {
  const int d = Rf_asInteger(digits);
  const bool s = Rf_asLogical(signif) == TRUE;
  const int i = Rf_asInteger(indent);
  return glazelite::guarded([&]() -> SEXP {
    serializer writer(d, s, i);
    writer.value(tree, 0);
    std::string& text = writer.text();
    if (text.size() > static_cast<size_t>(INT_MAX)) {
      throw std::runtime_error("the serialized JSON would be longer than the longest R string (2^31 - 1 bytes)");
    }
    SEXP out = PROTECT(Rf_allocVector(STRSXP, 1));
    SET_STRING_ELT(out, 0, Rf_mkCharLenCE(text.data(), static_cast<int>(text.size()), CE_UTF8));
    UNPROTECT(1);
    return out;
  });
}
