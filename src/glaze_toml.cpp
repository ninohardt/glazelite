#include "glazelite.h"

#ifndef GLAZELITE_NO_BACKEND  // see glazelite.h and no_backend.cpp

// Reading TOML. Glaze parses the text into a tree of tables, arrays and
// scalars; that tree is written as JSON text in memory, and the JSON reader
// builds the R object from it. A TOML document therefore gives the R object
// that fromJSON() gives for the same data, by construction.
//
// Glaze cannot read TOML dates and times into such a tree. A pass over the
// text (toml_scanner) finds them before Glaze reads it, checks them, and
// puts a string in their place that carries the value behind a marker; the R
// code turns those strings into Date and POSIXct once the object is built.
// The pass follows the structure of the document (statements, strings,
// arrays, inline tables) and leaves the contents of keys, numbers and strings
// for Glaze to check.

#include <glaze/json/generic.hpp>
#include <glaze/toml.hpp>
#include <glaze/util/glaze_fast_float.hpp>
#include <glaze/util/zmij.hpp>

#include <algorithm>
#include <cmath>
#include <cstdint>
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <stdexcept>
#include <string>
#include <string_view>

namespace {

[[noreturn]] void toml_error(size_t line, const char* what) {
  throw std::runtime_error("invalid TOML at line " + std::to_string(line) + ": " + what);
}

inline bool is_digit(char c) noexcept { return c >= '0' && c <= '9'; }

inline bool is_hex(char c) noexcept {
  return is_digit(c) || (c >= 'a' && c <= 'f') || (c >= 'A' && c <= 'F');
}

// Whether the bytes are UTF-8 as RFC 3629 defines it: no overlong forms, no
// surrogates, nothing above U+10FFFF. Sets `line` to the line of the first
// offending byte.
bool valid_utf8(const char* p, const char* e, size_t& line) noexcept {
  line = 1;
  while (p < e) {
    const unsigned char c = static_cast<unsigned char>(*p);
    if (c < 0x80) {
      if (c == '\n') ++line;
      ++p;
      continue;
    }
    size_t n;
    unsigned char lo = 0x80, hi = 0xBF;  // allowed range of the second byte
    if (c >= 0xC2 && c <= 0xDF) n = 1;
    else if (c == 0xE0) { n = 2; lo = 0xA0; }
    else if (c == 0xED) { n = 2; hi = 0x9F; }
    else if (c >= 0xE1 && c <= 0xEF) n = 2;
    else if (c == 0xF0) { n = 3; lo = 0x90; }
    else if (c >= 0xF1 && c <= 0xF3) n = 3;
    else if (c == 0xF4) { n = 3; hi = 0x8F; }
    else return false;
    if (static_cast<size_t>(e - p) <= n) return false;
    const unsigned char second = static_cast<unsigned char>(p[1]);
    if (second < lo || second > hi) return false;
    for (size_t i = 2; i <= n; ++i) {
      if ((static_cast<unsigned char>(p[i]) & 0xC0) != 0x80) return false;
    }
    p += n + 1;
  }
  return true;
}

// Days from 1970-01-01 to a date of the proleptic Gregorian calendar.
int64_t days_from_civil(int64_t y, unsigned m, unsigned d) noexcept {
  y -= m <= 2;
  const int64_t era = (y >= 0 ? y : y - 399) / 400;
  const unsigned yoe = static_cast<unsigned>(y - era * 400);
  const unsigned doy = (153 * (m > 2 ? m - 3 : m + 9) + 2) / 5 + d - 1;
  const unsigned doe = yoe * 365 + yoe / 4 - yoe / 100 + doy;
  return era * 146097 + static_cast<int64_t>(doe) - 719468;
}

unsigned days_in_month(unsigned y, unsigned m) noexcept {
  static const unsigned char days[] = {31, 28, 31, 30, 31, 30, 31, 31, 30, 31, 30, 31};
  if (m == 2 && (y % 4 == 0 && (y % 100 != 0 || y % 400 == 0))) return 29;
  return days[m - 1];
}

// Reads two digits at `p`; -1 when they are not there.
int two_digits(const char* p, const char* e) noexcept {
  if (e - p < 2 || !is_digit(p[0]) || !is_digit(p[1])) return -1;
  return (p[0] - '0') * 10 + (p[1] - '0');
}

// A TOML date or time. `kind`: 'd' a date; 't' a date and time with an
// offset; 'l' a date and time without one; 'c' a time of day alone. `value`
// counts days for 'd' and seconds for 't' and 'l', both from 1970-01-01; a
// date and time without an offset is counted as if it were UTC.
struct toml_stamp {
  char kind = 0;
  double value = 0;
};

// Reads the time of day at `p`: HH:MM, HH:MM:SS or HH:MM:SS.fraction (TOML
// 1.1 lets the seconds be left out). Returns the seconds since midnight and
// moves `p` behind the time, or returns a negative number.
double parse_clock(const char*& p, const char* e) noexcept {
  const int h = two_digits(p, e);
  if (h < 0 || h > 23 || e - p < 3 || p[2] != ':') return -1;
  const int m = two_digits(p + 3, e);
  if (m < 0 || m > 59) return -1;
  p += 5;
  double seconds = h * 3600.0 + m * 60.0;
  if (p < e && *p == ':') {
    const int s = two_digits(p + 1, e);
    if (s < 0 || s > 60) return -1;  // 60 is a leap second
    p += 3;
    seconds += s;
    if (p < e && *p == '.') {
      const char* const digits = p + 1;
      const char* q = digits;
      while (q < e && is_digit(*q)) ++q;
      if (q == digits) return -1;
      // Not strtod(): it expects the decimal separator of the C locale that
      // is in force, which R code and loaded libraries can change. A double
      // holds fewer than 20 digits of a fraction, so the first 30 are read;
      // the buffer is on the stack because this function must not throw. It
      // ends with a zero byte, which from_chars<true> relies on.
      char text[2 + 30 + 1] = {'0', '.'};
      const size_t used = std::min<size_t>(static_cast<size_t>(q - digits), 30);
      std::memcpy(text + 2, digits, used);
      double fraction = 0;
      const auto res = glz::from_chars<true>(text, text + 2 + used, fraction);
      if (res.ec != std::errc{}) return -1;
      seconds += fraction;
      p = q;
    }
  }
  return seconds;
}

// Reads the whole of [s, e) as a date or time. False when it is not one.
bool parse_stamp(const char* s, const char* e, toml_stamp& out) noexcept {
  const char* p = s;
  if (e - s >= 3 && s[2] == ':') {
    out.kind = 'c';
    return parse_clock(p, e) >= 0 && p == e;
  }
  if (e - s < 10 || !is_digit(s[0]) || !is_digit(s[1]) || !is_digit(s[2]) || !is_digit(s[3]) ||
      s[4] != '-' || s[7] != '-')
    return false;
  const unsigned year = static_cast<unsigned>((s[0] - '0') * 1000 + (s[1] - '0') * 100 +
                                               (s[2] - '0') * 10 + (s[3] - '0'));
  const int month = two_digits(s + 5, e);
  const int day = two_digits(s + 8, e);
  if (month < 1 || month > 12 || day < 1 ||
      static_cast<unsigned>(day) > days_in_month(year, static_cast<unsigned>(month)))
    return false;
  const double days = static_cast<double>(
      days_from_civil(year, static_cast<unsigned>(month), static_cast<unsigned>(day)));
  p = s + 10;
  if (p == e) {
    out.kind = 'd';
    out.value = days;
    return true;
  }
  if (*p != 'T' && *p != 't' && *p != ' ') return false;
  ++p;
  const double clock = parse_clock(p, e);
  if (clock < 0) return false;
  out.value = days * 86400.0 + clock;
  if (p == e) {
    out.kind = 'l';
    return true;
  }
  out.kind = 't';
  if (*p == 'Z' || *p == 'z') return p + 1 == e;
  if (*p != '+' && *p != '-') return false;
  const int oh = two_digits(p + 1, e);
  if (oh < 0 || oh > 23 || e - p < 6 || p[3] != ':') return false;
  const int om = two_digits(p + 4, e);
  if (om < 0 || om > 59 || p + 6 != e) return false;
  const double offset = oh * 3600.0 + om * 60.0;
  out.value += *p == '+' ? -offset : offset;
  return true;
}

// Copies a TOML document and replaces each date and each date with a time by
// a basic string: the marker, the kind, the value as a number, the marker,
// and the text as it was written. A time of day alone becomes a plain string.
class toml_scanner {
 public:
  toml_scanner(const char* begin, const char* end, char marker)
      : p_(begin), e_(end), marker_(marker) {
    out_.reserve(static_cast<size_t>(end - begin) + 64);
  }

  std::string run() {
    for (;;) {
      blanks();
      if (p_ == e_) break;
      const char c = *p_;
      if (c == '\n' || c == '\r') {
        newline();
        continue;
      }
      if (c == '#') {
        comment();
        continue;
      }
      if (c == '[') {
        header();
      } else {
        key();
        expect('=', "expected '=' after a key");
        value();
      }
      end_of_statement();
    }
    return std::move(out_);
  }

  // Whether the document held a date that was replaced.
  bool stamps() const noexcept { return stamps_; }

 private:
  static constexpr unsigned kMaxDepth = 400;

  [[noreturn]] void fail(const char* what) const { toml_error(line_, what); }

  void copy() { out_ += *p_++; }

  void blanks() {
    while (p_ < e_ && (*p_ == ' ' || *p_ == '\t')) copy();
  }

  void newline() {
    if (*p_ == '\r') {
      if (e_ - p_ < 2 || p_[1] != '\n') fail("a carriage return without a line feed");
      copy();
    }
    copy();
    ++line_;
  }

  // Up to the end of the line, which is left in place.
  void comment() {
    while (p_ < e_ && *p_ != '\n' && *p_ != '\r') copy();
  }

  // Blanks, line ends and comments, as arrays and inline tables allow them.
  void filler() {
    for (;;) {
      blanks();
      if (p_ == e_) return;
      if (*p_ == '\n' || *p_ == '\r') newline();
      else if (*p_ == '#') comment();
      else return;
    }
  }

  void expect(char c, const char* what) {
    blanks();
    if (p_ == e_ || *p_ != c) fail(what);
    copy();
  }

  void end_of_statement() {
    flush_newlines();
    blanks();
    if (p_ < e_ && *p_ == '#') comment();
    if (p_ == e_) return;
    if (*p_ != '\n' && *p_ != '\r') fail("expected the end of the line");
    newline();
  }

  // [table] or [[array of tables]].
  void header() {
    copy();
    const bool array = p_ < e_ && *p_ == '[';
    if (array) copy();
    key();
    expect(']', "expected ']' after a table name");
    if (array) {
      if (p_ == e_ || *p_ != ']') fail("expected ']]' after the name of an array of tables");
      copy();
    }
  }

  // A key, which may have several parts joined by dots.
  void key() {
    for (unsigned parts = 1;; ++parts) {
      if (parts > kMaxDepth) fail("a key has too many parts");
      blanks();
      if (p_ == e_) fail("a key is missing");
      if (*p_ == '"') {
        basic_string();
      } else if (*p_ == '\'') {
        literal_string();
      } else {
        const char* const start = p_;
        while (p_ < e_ && std::strchr(" \t.=]\r\n#\"'", *p_) == nullptr) copy();
        if (p_ == start) fail("a key is missing");
      }
      blanks();
      if (p_ == e_ || *p_ != '.') return;
      copy();
    }
  }

  void value() {
    blanks();
    if (p_ == e_) fail("a value is missing");
    switch (*p_) {
      case '"':
        if (e_ - p_ >= 3 && p_[1] == '"' && p_[2] == '"') multiline_basic_string();
        else basic_string();
        break;
      case '\'':
        if (e_ - p_ >= 3 && p_[1] == '\'' && p_[2] == '\'') multiline_literal_string();
        else literal_string();
        break;
      case '[':
        array();
        break;
      case '{':
        inline_table();
        break;
      default:
        scalar();
    }
  }

  void array() {
    if (++depth_ > kMaxDepth) fail("arrays and tables are nested too deeply");
    copy();
    for (;;) {
      filler();
      if (p_ == e_) fail("an array is not closed");
      if (*p_ == ']') break;
      value();
      flush_newlines();
      filler();
      if (p_ == e_) fail("an array is not closed");
      if (*p_ == ']') break;
      if (*p_ != ',') fail("expected ',' or ']' in an array");
      copy();
    }
    copy();
    --depth_;
  }

  void inline_table() {
    if (++depth_ > kMaxDepth) fail("arrays and tables are nested too deeply");
    copy();
    for (;;) {
      filler();
      if (p_ == e_) fail("an inline table is not closed");
      if (*p_ == '}') break;
      key();
      expect('=', "expected '=' after a key");
      value();
      held_filler();
      if (p_ == e_) fail("an inline table is not closed");
      if (*p_ == '}') break;
      if (*p_ != ',') fail("expected ',' or '}' in an inline table");
      copy();
      flush_newlines();
    }
    copy();
    --depth_;
  }

  // TOML 1.1 allows line ends and comments anywhere between the parts of an
  // inline table. Glaze at the bundled commit rejects them between a value
  // and the ',' or '}' after it. There the comments are dropped and the line
  // ends are held back until the next place that takes them, so that the
  // lines of the document keep their numbers.
  void held_filler() {
    for (;;) {
      blanks();
      if (p_ == e_) return;
      if (*p_ == '\n' || *p_ == '\r') {
        if (*p_ == '\r') {
          if (e_ - p_ < 2 || p_[1] != '\n') fail("a carriage return without a line feed");
          ++p_;
        }
        ++p_;
        ++line_;
        ++held_;
      } else if (*p_ == '#') {
        while (p_ < e_ && *p_ != '\n' && *p_ != '\r') ++p_;
      } else {
        return;
      }
    }
  }

  void flush_newlines() {
    out_.append(held_, '\n');
    held_ = 0;
  }

  // A value that is not a string, an array or a table: a number, a boolean,
  // a date or a time. Glaze checks all of them except dates and times.
  void scalar() {
    const auto plain = [](char c) noexcept {
      return is_digit(c) || (c >= 'a' && c <= 'z') || (c >= 'A' && c <= 'Z') || c == '+' ||
             c == '-' || c == '.' || c == '_' || c == ':';
    };
    const char* const start = p_;
    while (p_ < e_ && plain(*p_)) ++p_;
    if (p_ == start) fail("a value is missing or not valid");
    const bool dated = p_ - start >= 5 && is_digit(start[0]) && is_digit(start[1]) &&
                       is_digit(start[2]) && is_digit(start[3]) && start[4] == '-';
    // One space may stand between a date and its time.
    if (dated && p_ - start == 10 && e_ - p_ >= 4 && p_[0] == ' ' && is_digit(p_[1]) &&
        is_digit(p_[2]) && p_[3] == ':') {
      ++p_;
      while (p_ < e_ && plain(*p_)) ++p_;
    }
    const char* const stop = p_;
    const size_t n = static_cast<size_t>(stop - start);
    const bool timed = n >= 3 && is_digit(start[0]) && is_digit(start[1]) && start[2] == ':';
    if (dated || timed) {
      toml_stamp stamp;
      if (!parse_stamp(start, stop, stamp)) fail("not a valid date or time");
      out_ += '"';
      if (stamp.kind != 'c') {
        if (marker_ == 0) fail("dates cannot be read from this document, because it spells "
                               "every control character from U+0001 to U+0008 as an escape");
        // Not with printf, which follows the locale of the session.
        char number[64];
        char* const number_end = glz::to_chars(number, stamp.value);
        marker();
        out_ += stamp.kind;
        out_.append(number, number_end);
        marker();
        stamps_ = true;
      }
      out_.append(start, stop);
      out_ += '"';
    } else {
      out_.append(start, stop);
    }
  }

  void marker() {
    out_ += "\\u000";
    out_ += static_cast<char>('0' + marker_);
  }

  // Copies an escape sequence of a basic string. TOML 1.1 has \xHH for the
  // code point U+00HH; Glaze at the bundled commit writes the byte HH
  // instead, so it is passed on as \u00HH.
  void escape() {
    if (e_ - p_ >= 4 && p_[1] == 'x' && is_hex(p_[2]) && is_hex(p_[3])) {
      out_ += "\\u00";
      out_ += p_[2];
      out_ += p_[3];
      p_ += 4;
      return;
    }
    copy();
    if (p_ == e_) return;
    if (*p_ == '\n') ++line_;
    copy();
  }

  void basic_string() {
    copy();
    for (;;) {
      if (p_ == e_ || *p_ == '\n' || *p_ == '\r') fail("a string is not closed");
      if (*p_ == '"') break;
      if (*p_ == '\\') escape();
      else copy();
    }
    copy();
  }

  void literal_string() {
    copy();
    for (;;) {
      if (p_ == e_ || *p_ == '\n' || *p_ == '\r') fail("a string is not closed");
      if (*p_ == '\'') break;
      copy();
    }
    copy();
  }

  // The number of quote characters `q` in a row at p_, up to five. Three end
  // a multi-line string; with four or five, the first one or two belong to
  // the string.
  size_t quotes(char q) const noexcept {
    size_t n = 0;
    while (n < 5 && p_ + n < e_ && p_[n] == q) ++n;
    return n;
  }

  void multiline_basic_string() {
    const size_t first_line = line_;
    out_.append(p_, 3);
    p_ += 3;
    for (;;) {
      if (p_ == e_) {
        line_ = first_line;  // name the line on which the string begins
        fail("a multi-line string is not closed");
      }
      if (*p_ == '"') {
        const size_t n = quotes('"');
        if (n >= 3) {
          // Glaze at the bundled commit rejects a quote right before the
          // closing delimiter; the escaped form means the same.
          for (size_t i = 3; i < n; ++i) out_ += "\\\"";
          out_ += "\"\"\"";
          p_ += n;
          return;
        }
        out_.append(p_, n);
        p_ += n;
      } else if (*p_ == '\\') {
        escape();
      } else if (crlf()) {
        ++p_;  // a line end in the string is "\n", however the file ends its lines
      } else {
        if (*p_ == '\n') ++line_;
        copy();
      }
    }
  }

  bool crlf() const noexcept { return *p_ == '\r' && e_ - p_ >= 2 && p_[1] == '\n'; }

  void multiline_literal_string() {
    const char* const start = p_;
    const size_t first_line = line_;
    p_ += 3;
    for (;;) {
      if (p_ == e_) {
        line_ = first_line;
        fail("a multi-line string is not closed");
      }
      if (*p_ == '\'') {
        const size_t n = quotes('\'');
        if (n >= 3) {
          p_ += n;
          if (n == 3) {
            for (const char* q = start; q < p_; ++q) {
              if (*q != '\r' || q[1] != '\n') out_ += *q;
            }
          } else {
            // A quote right before the closing delimiter, which Glaze at the
            // bundled commit rejects and a literal string cannot escape:
            // write the string as a multi-line basic string instead.
            out_ += "\"\"\"";
            for (const char* q = start + 3; q < p_ - 3; ++q) {
              if (*q == '\r' && q[1] == '\n') continue;
              if (*q == '\\' || *q == '"') out_ += '\\';
              out_ += *q;
            }
            out_ += "\"\"\"";
          }
          return;
        }
        p_ += n;
      } else {
        if (*p_ == '\n') ++line_;
        ++p_;
      }
    }
  }

  const char* p_;
  const char* e_;
  char marker_;  // a control character from 1 to 8, or 0 when none is free
  std::string out_;
  size_t line_ = 1;
  unsigned depth_ = 0;
  size_t held_ = 0;  // line ends that held_filler() has not passed on yet
  bool stamps_ = false;
};

// The control character that marks dates: the first from U+0001 to U+0008
// that the document does not spell as an escape sequence. Written out, these
// characters are not allowed in TOML, so no string of the document can then
// begin with the marker. U+0008 has a fourth spelling, "\\b". Returns 0 when
// all eight are spelled.
char free_marker(std::string_view text) noexcept {
  char u4[] = "\\u0000", u8[] = "\\U00000000", x2[] = "\\x00";
  const auto spelled = [&](const char* s) { return text.find(s) != std::string_view::npos; };
  for (char c = 1; c <= 8; ++c) {
    const char digit = static_cast<char>('0' + c);
    u4[5] = digit;
    u8[9] = digit;
    x2[3] = digit;
    if (!spelled(u4) && !spelled(u8) && !spelled(x2) && !(c == 8 && spelled("\\b"))) return c;
  }
  return 0;
}

void json_value(std::string& out, const glz::generic_i64& v, unsigned depth) {
  // The JSON reader stops at 1000 levels.
  if (depth > 900) throw std::runtime_error("invalid TOML: tables and arrays are nested too deeply");
  if (v.is_object()) {
    out += '{';
    bool first = true;
    for (const auto& [key, member] : v.get_object()) {
      if (!first) out += ',';
      first = false;
      glazelite::append_json_string(out, key, "TOML");
      out += ':';
      json_value(out, member, depth + 1);
    }
    out += '}';
  } else if (v.is_array()) {
    out += '[';
    bool first = true;
    for (const auto& element : v.get_array()) {
      if (!first) out += ',';
      first = false;
      json_value(out, element, depth + 1);
    }
    out += ']';
  } else if (v.is_string()) {
    glazelite::append_json_string(out, v.get<std::string>(), "TOML");
  } else if (v.is_boolean()) {
    out += v.get<bool>() ? "true" : "false";
  } else if (v.holds<int64_t>()) {
    out += std::to_string(v.get<int64_t>());
  } else if (v.holds<double>()) {
    glazelite::append_json_double(out, v.get<double>());
  } else {
    out += "null";  // TOML has no null; kept for completeness
  }
}

bool toml_flag(SEXP x, const char* name) {
  if (TYPEOF(x) != LGLSXP || XLENGTH(x) != 1 || LOGICAL(x)[0] == NA_LOGICAL)
    throw std::runtime_error(std::string(name) + " must be TRUE or FALSE");
  return LOGICAL(x)[0] != 0;
}

// ---- dates in the R object ---------------------------------------------------
//
// The JSON reader returns each date as the string that toml_scanner wrote:
// the marker, a letter for the kind, the value as a number, the marker again,
// and the text as the document had it. The kinds are 'd' for a date, 't' for
// a date with a time and an offset and 'l' for one without an offset; the
// number counts days for 'd' and seconds for the others, from 1970-01-01.

double stamp_number(const char* s) {
  double value = NA_REAL;
  const char* const end = s + std::strlen(s);
  const auto res = glz::from_chars<true>(s + 2, end, value);
  return res.ec == std::errc{} ? value : NA_REAL;
}

// A new vector of `n` dates, or of `n` dates with a time.
SEXP stamp_values(R_xlen_t n, bool dates) {
  SEXP out = PROTECT(Rf_allocVector(REALSXP, n));
  if (dates) {
    Rf_setAttrib(out, R_ClassSymbol, Rf_mkString("Date"));
  } else {
    SEXP cls = PROTECT(Rf_allocVector(STRSXP, 2));
    SET_STRING_ELT(cls, 0, Rf_mkChar("POSIXct"));
    SET_STRING_ELT(cls, 1, Rf_mkChar("POSIXt"));
    Rf_setAttrib(out, R_ClassSymbol, cls);
    // Rf_install() can allocate, so it must not run while the string is
    // unprotected; the order in which arguments are evaluated is not fixed.
    SEXP tzone = Rf_install("tzone");
    SEXP utc = PROTECT(Rf_mkString("UTC"));
    Rf_setAttrib(out, tzone, utc);
    UNPROTECT(2);
  }
  UNPROTECT(1);
  return out;
}

// The dates of an array of two or more dimensions: a list for each dimension
// but the last, and a vector of dates for the last. `offset` is the place of
// the first element of this part in `x` and `stride` the distance between
// its elements along dimension `level`.
SEXP stamp_nested(SEXP x, const int* dim, int dims, int level, R_xlen_t offset, R_xlen_t stride,
                  bool dates) {
  const R_xlen_t n = dim[level];
  if (level == dims - 1) {
    SEXP out = PROTECT(stamp_values(n, dates));
    for (R_xlen_t j = 0; j < n; ++j) {
      SEXP s = STRING_ELT(x, offset + j * stride);
      REAL(out)[j] = s == NA_STRING ? NA_REAL : stamp_number(CHAR(s));
    }
    UNPROTECT(1);
    return out;
  }
  SEXP out = PROTECT(Rf_allocVector(VECSXP, n));
  for (R_xlen_t i = 0; i < n; ++i)
    SET_VECTOR_ELT(out, i, stamp_nested(x, dim, dims, level + 1, offset + i * stride, stride * n, dates));
  UNPROTECT(1);
  return out;
}

// What a character vector of the result becomes: itself when it holds no
// date; a Date or a POSIXct vector when it holds only dates of one sort, a
// missing value staying missing; and otherwise the same vector with each
// date as its text, because a vector has one type.
SEXP stamp_vector(SEXP x, char mark) {
  const R_xlen_t n = XLENGTH(x);
  bool any = false, all = true, days = false, times = false;
  for (R_xlen_t i = 0; i < n; ++i) {
    SEXP s = STRING_ELT(x, i);
    if (s == NA_STRING) continue;
    const char* const c = CHAR(s);
    if (c[0] == mark && c[0] != '\0') {
      any = true;
      (c[1] == 'd' ? days : times) = true;
    } else {
      all = false;
    }
  }
  if (!any) return x;
  SEXP dim = Rf_getAttrib(x, R_DimSymbol);
  const int dims = dim == R_NilValue ? 0 : Rf_length(dim);
  if (all && !(days && times) && dims == 0) {
    SEXP out = PROTECT(stamp_values(n, days));
    for (R_xlen_t i = 0; i < n; ++i) {
      SEXP s = STRING_ELT(x, i);
      REAL(out)[i] = s == NA_STRING ? NA_REAL : stamp_number(CHAR(s));
    }
    SEXP names = Rf_getAttrib(x, R_NamesSymbol);
    if (names != R_NilValue) Rf_setAttrib(out, R_NamesSymbol, names);
    UNPROTECT(1);
    return out;
  }
  if (all && !(days && times) && dims >= 2 && TYPEOF(dim) == INTSXP) {
    // A date has no matrix form: an array of arrays of dates is a list with
    // one vector of dates for each inner array, at any depth.
    return stamp_nested(x, INTEGER(dim), dims, 0, 0, 1, days);
  }
  SEXP out = PROTECT(Rf_shallow_duplicate(x));
  for (R_xlen_t i = 0; i < n; ++i) {
    SEXP s = STRING_ELT(x, i);
    if (s == NA_STRING) continue;
    const char* const c = CHAR(s);
    if (c[0] != mark || c[0] == '\0') continue;
    const char* const second = std::strchr(c + 1, mark);
    if (second != nullptr) SET_STRING_ELT(out, i, Rf_mkCharCE(second + 1, CE_UTF8));
  }
  UNPROTECT(1);
  return out;
}

// Replaces the dates in every character vector of the list `x`, at any
// depth. The list is the one the reader has just built, so it is changed in
// place; its attributes, as those of a data frame, stay.
void stamp_list(SEXP x, char mark) {
  const R_xlen_t n = XLENGTH(x);
  for (R_xlen_t i = 0; i < n; ++i) {
    SEXP item = VECTOR_ELT(x, i);
    if (TYPEOF(item) == VECSXP) {
      stamp_list(item, mark);
    } else if (TYPEOF(item) == STRSXP) {
      SEXP changed = stamp_vector(item, mark);
      if (changed != item) SET_VECTOR_ELT(x, i, changed);
    }
  }
}

// The R object for the TOML text `input`.
SEXP toml_object(std::string_view input, bool sv, bool sdf, bool sm, bool ndf) {
  // A byte-order mark at the start is allowed and skipped.
  if (input.size() >= 3 && std::memcmp(input.data(), "\xEF\xBB\xBF", 3) == 0) input.remove_prefix(3);
  size_t line = 1;
  if (!valid_utf8(input.data(), input.data() + input.size(), line))
    toml_error(line, "the text is not valid UTF-8");

  const char mark = free_marker(input);
  std::string json;
  bool stamps = false;
  {
    toml_scanner scanner(input.data(), input.data() + input.size(), mark);
    const std::string toml = scanner.run();
    stamps = scanner.stamps();
    // The root of a TOML document is a table. Reading into the table type
    // and not into the variant keeps Glaze from choosing the type of the
    // document by its first character.
    glz::generic_i64 document;
    document.data = glz::generic_i64::object_t{};
    const glz::error_ctx ec = glz::read_toml(document.get_object(), toml);
    if (ec) {
      size_t at = 1;
      const size_t stop = std::min(ec.count, toml.size());
      for (size_t i = 0; i < stop; ++i) at += toml[i] == '\n';
      // Glaze names the kind of error, as in "syntax_error".
      std::string what = glz::format_error(ec);
      std::replace(what.begin(), what.end(), '_', ' ');
      toml_error(at, what.c_str());
    }
    json.reserve(toml.size() + toml.size() / 2);
    json_value(json, document, 0);
  }
  SEXP out = PROTECT(glazelite::read_generated_json(json, sv, sdf, sm, ndf));
  if (stamps && TYPEOF(out) == VECSXP) stamp_list(out, mark);
  UNPROTECT(1);
  return out;
}

}  // namespace

bool glazelite::valid_utf8_text(const char* p, const char* e, size_t& line) noexcept {
  return valid_utf8(p, e, line);
}

void glazelite::append_json_string(std::string& out, std::string_view s, const char* format) {
  if (s.find('\0') != std::string_view::npos)
    throw std::runtime_error(std::string("the ") + format +
                             " document has a string or a key with the character U+0000, "
                             "which R strings cannot hold");
  out += '"';
  for (const char ch : s) {
    const unsigned char c = static_cast<unsigned char>(ch);
    if (c == '"' || c == '\\') {
      out += '\\';
      out += ch;
    } else if (c < 0x20) {
      char buf[8];
      std::snprintf(buf, sizeof(buf), "\\u%04x", static_cast<unsigned>(c));
      out += buf;
    } else {
      out += ch;
    }
  }
  out += '"';
}

void glazelite::append_json_double(std::string& out, double d) {
  if (std::isnan(d)) {
    out += "-N";  // see direct_parser::allow_nonfinite() in glaze_reader.cpp
  } else if (std::isinf(d)) {
    out += d > 0 ? "-I" : "-J";
  } else {
    char buf[64];
    char* const end = glz::to_chars(buf, d);
    char* const exponent = std::find_if(buf, end, [](char c) { return c == 'e' || c == 'E'; });
    const bool point = std::find(buf, exponent, '.') != exponent;
    out.append(buf, exponent);
    if (!point) out += ".0";
    out.append(exponent, end);
  }
}

// fromTOML(): `txt` is one string.

extern "C" SEXP glazelite_from_toml(SEXP txt, SEXP simplify_vector, SEXP simplify_data_frame,
                                    SEXP simplify_matrix, SEXP nested_data_frame) {
  return glazelite::guarded([&]() -> SEXP {
    const bool sv = toml_flag(simplify_vector, "simplifyVector");
    const bool sdf = toml_flag(simplify_data_frame, "simplifyDataFrame");
    const bool sm = toml_flag(simplify_matrix, "simplifyMatrix");
    const bool ndf = toml_flag(nested_data_frame, "nestedDataFrame");
    if (TYPEOF(txt) != STRSXP || XLENGTH(txt) != 1 || STRING_ELT(txt, 0) == NA_STRING)
      throw std::runtime_error("txt must be one TOML string");
    SEXP s = STRING_ELT(txt, 0);
    if (Rf_getCharCE(s) == CE_BYTES)
      throw std::runtime_error("txt is marked as bytes; TOML text must be UTF-8");
    const char* const utf8 = Rf_translateCharUTF8(s);
    return toml_object(std::string_view(utf8, std::strlen(utf8)), sv, sdf, sm, ndf);
  });
}

// readTOML(): `path` is one string. The file is read here, as read_json()
// reads one, so that R makes no copy of its bytes.
extern "C" SEXP glazelite_read_toml(SEXP path, SEXP simplify_vector, SEXP simplify_data_frame,
                                    SEXP simplify_matrix, SEXP nested_data_frame) {
  return glazelite::guarded([&]() -> SEXP {
    const bool sv = toml_flag(simplify_vector, "simplifyVector");
    const bool sdf = toml_flag(simplify_data_frame, "simplifyDataFrame");
    const bool sm = toml_flag(simplify_matrix, "simplifyMatrix");
    const bool ndf = toml_flag(nested_data_frame, "nestedDataFrame");
    std::string content;
    try {
      content = glazelite::read_file(path);
    } catch (const std::runtime_error& e) {
      if (std::strncmp(e.what(), "cannot open file", 16) == 0) throw;
      throw std::runtime_error("cannot read the TOML file");
    }
    return toml_object(content, sv, sdf, sm, ndf);
  });
}

#endif  // GLAZELITE_NO_BACKEND
