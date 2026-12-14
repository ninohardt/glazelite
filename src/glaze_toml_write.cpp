#include "glazelite.h"

#ifndef GLAZELITE_NO_BACKEND  // see glazelite.h and no_backend.cpp

// toTOML(): an R object as TOML text.
//
// The JSON writer walks the R object, so that a list, a data frame, a factor
// or a matrix means for TOML what it means for toJSON(). It runs with the
// option `toml` (see struct options in glaze_writer.cpp) and writes compact
// JSON in which the values that JSON cannot carry are '@' and the TOML
// literal: dates, dates with a time, inf, -inf and nan. This file reads that
// text into a tree and lays the tree out as TOML.
//
// TOML wants the plain values of a table before its sections. There are two
// layouts (argument `layout` of toTOML()).
//
// "ordered" keeps the order of the members, so that fromTOML() returns the
// list that was written. Within one table:
//   * a member that is a table, or an array of tables, and that has no plain
//     value after it is a section: "[a.b]" or "[[a.b]]";
//   * one that a plain value follows is written before that value, a table
//     with dotted keys ("b.c = 1") and an array of tables as an array of
//     inline tables.
//
// "sections" writes the plain values of a table first and then every table
// and every array of tables as a section, each group in its order.

#include <algorithm>
#include <climits>
#include <cstdint>
#include <cstring>
#include <stdexcept>
#include <string>
#include <string_view>
#include <vector>

namespace {

struct node {
  enum class type : uint8_t { missing, literal, string, array, table };
  type t = type::missing;
  std::string_view key;    // in a table: the JSON string of the key, without its quotes
  std::string_view text;   // literal: the token; string: the JSON string without its quotes
  std::vector<node> kids;  // the items of an array or the members of a table
};

// Reads the text of the JSON writer. The text is ours, so it is compact and
// well formed; every step is checked all the same.
class tree_reader {
 public:
  tree_reader(const char* p, const char* e) : p_(p), e_(e) {}

  node run() {
    node root = value(0);
    if (p_ != e_) bad();
    return root;
  }

 private:
  [[noreturn]] static void bad() { throw std::runtime_error("internal error: unexpected text from the JSON writer"); }

  std::string_view string() {
    if (p_ == e_ || *p_ != '"') bad();
    const char* const start = ++p_;
    while (p_ < e_ && *p_ != '"') {
      if (*p_ == '\\') ++p_;
      ++p_;
    }
    if (p_ >= e_) bad();
    const std::string_view out(start, static_cast<size_t>(p_ - start));
    ++p_;
    return out;
  }

  node value(unsigned depth) {
    if (depth > 1000) throw std::runtime_error("the object is nested too deeply for TOML");
    node n;
    if (p_ == e_) bad();
    if (*p_ == '{') {
      n.t = node::type::table;
      ++p_;
      if (p_ < e_ && *p_ == '}') { ++p_; return n; }
      for (;;) {
        const std::string_view key = string();
        if (p_ == e_ || *p_ != ':') bad();
        ++p_;
        n.kids.push_back(value(depth + 1));
        n.kids.back().key = key;
        if (p_ == e_) bad();
        if (*p_ == '}') { ++p_; return n; }
        if (*p_ != ',') bad();
        ++p_;
      }
    }
    if (*p_ == '[') {
      n.t = node::type::array;
      ++p_;
      if (p_ < e_ && *p_ == ']') { ++p_; return n; }
      for (;;) {
        n.kids.push_back(value(depth + 1));
        if (p_ == e_) bad();
        if (*p_ == ']') { ++p_; return n; }
        if (*p_ != ',') bad();
        ++p_;
      }
    }
    if (*p_ == '"') {
      n.t = node::type::string;
      n.text = string();
      return n;
    }
    const char* const start = p_;
    while (p_ < e_ && *p_ != ',' && *p_ != ']' && *p_ != '}') ++p_;
    std::string_view token(start, static_cast<size_t>(p_ - start));
    if (token.empty()) bad();
    if (token == "null") return n;  // a missing value
    n.t = node::type::literal;
    if (token.front() == '@') token.remove_prefix(1);  // a TOML literal
    n.text = token;
    return n;
  }

  const char* p_;
  const char* e_;
};

bool is_table(const node& n) { return n.t == node::type::table; }

bool is_table_array(const node& n) {
  return n.t == node::type::array && !n.kids.empty() &&
         std::all_of(n.kids.begin(), n.kids.end(), is_table);
}

// A member that is written as "key = value" on a line of its own.
bool is_plain(const node& n) { return !is_table(n) && !is_table_array(n); }

int hex_digit(char c) {
  if (c >= '0' && c <= '9') return c - '0';
  if (c >= 'a' && c <= 'f') return c - 'a' + 10;
  if (c >= 'A' && c <= 'F') return c - 'A' + 10;
  return -1;
}

class toml_writer {
 public:
  explicit toml_writer(bool sections_first) : sections_first_(sections_first) {}

  std::string run(const node& root) {
    if (root.t == node::type::array && root.kids.empty()) return out_;  // list()
    if (!is_table(root))
      throw std::runtime_error("the top level of a TOML document is a table: x must be a named list");
    body(root, std::string());
    return out_;
  }

 private:
  // The members of a table, whose sections are named `path`.
  void body(const node& table, const std::string& path) {
    unique_keys(table, path);
    size_t sections = 0;  // "ordered": the first member that is written as a section
    if (!sections_first_) {
      for (size_t i = 0; i < table.kids.size(); ++i) {
        if (is_plain(table.kids[i])) sections = i + 1;
      }
    }
    for (size_t i = 0; i < table.kids.size(); ++i) {
      const node& kid = table.kids[i];
      if (sections_first_ ? is_plain(kid) : i < sections) line(key(kid.key), kid, path);
    }
    for (size_t i = sections; i < table.kids.size(); ++i) {
      const node& kid = table.kids[i];
      if (sections_first_ && is_plain(kid)) continue;
      const std::string name = path.empty() ? key(kid.key) : path + "." + key(kid.key);
      if (is_table(kid)) {
        // A table that consists of sections needs no header of its own.
        const bool lines = kid.kids.empty() ||
                           std::any_of(kid.kids.begin(), kid.kids.end(), is_plain);
        if (lines) header("[", name, "]");
        body(kid, name);
      } else {
        for (const node& item : kid.kids) {
          header("[[", name, "]]");
          body(item, name);
        }
      }
    }
  }

  // "name = value", where a table becomes one line for each of its members.
  // `path` only serves the error for a missing value.
  void line(const std::string& name, const node& v, const std::string& path) {
    if (is_table(v)) {
      if (v.kids.empty()) {
        out_ += name;
        out_ += " = {}\n";
        return;
      }
      unique_keys(v, path.empty() ? name : path + "." + name);
      for (const node& kid : v.kids) line(name + "." + key(kid.key), kid, path);
      return;
    }
    where_ = path.empty() ? name : path + "." + name;
    out_ += name;
    out_ += " = ";
    if (is_table_array(v)) {
      out_ += "[\n";
      for (const node& item : v.kids) {
        out_ += "  ";
        value(item);
        out_ += ",\n";
      }
      out_ += "]\n";
    } else {
      value(v);
      out_ += '\n';
    }
  }

  void header(const char* open, const std::string& name, const char* close) {
    if (!out_.empty()) out_ += '\n';
    out_ += open;
    out_ += name;
    out_ += close;
    out_ += '\n';
  }

  // A value within a line.
  void value(const node& v) {
    switch (v.t) {
      case node::type::missing:
        throw std::runtime_error("TOML has no missing value, and `" + where_ +
                                 "` holds one (NA or NULL). Only a data frame may have "
                                 "missing values: such a cell is left out of its row");
      case node::type::literal:
        out_ += v.text;
        break;
      case node::type::string:
        string(v.text);
        break;
      case node::type::array:
        out_ += '[';
        for (size_t i = 0; i < v.kids.size(); ++i) {
          if (i) out_ += ", ";
          value(v.kids[i]);
        }
        out_ += ']';
        break;
      case node::type::table:
        if (v.kids.empty()) {
          out_ += "{}";
          break;
        }
        unique_keys(v, where_);
        out_ += "{ ";
        for (size_t i = 0; i < v.kids.size(); ++i) {
          if (i) out_ += ", ";
          out_ += key(v.kids[i].key);
          out_ += " = ";
          value(v.kids[i]);
        }
        out_ += " }";
        break;
    }
  }

  // A key as TOML writes it: bare where the format allows it.
  std::string key(std::string_view json) {
    const bool bare = !json.empty() && std::all_of(json.begin(), json.end(), [](char c) {
      return (c >= 'a' && c <= 'z') || (c >= 'A' && c <= 'Z') || (c >= '0' && c <= '9') ||
             c == '_' || c == '-';
    });
    if (bare) return std::string(json);
    std::string quoted;
    quoted.swap(out_);
    string(json);
    quoted.swap(out_);
    return quoted;
  }

  // A JSON string, without its quotes, as a TOML basic string. The two
  // differ in three points: JSON may escape '/', it writes a character
  // beyond U+FFFF as two escapes, and it lets U+007F stand.
  void string(std::string_view json) {
    out_ += '"';
    const char* p = json.data();
    const char* const e = p + json.size();
    while (p < e) {
      const char c = *p;
      if (c == 0x7f) {
        out_ += "\\u007F";
        ++p;
      } else if (c != '\\') {
        out_ += c;
        ++p;
      } else if (e - p >= 2 && p[1] == '/') {
        out_ += '/';
        p += 2;
      } else if (e - p >= 6 && p[1] == 'u') {
        unsigned unit = code_unit(p + 2);
        p += 6;
        if (unit >= 0xD800 && unit <= 0xDBFF && e - p >= 6 && p[0] == '\\' && p[1] == 'u') {
          const unsigned low = code_unit(p + 2);
          if (low >= 0xDC00 && low <= 0xDFFF) {
            unit = 0x10000 + ((unit - 0xD800) << 10) + (low - 0xDC00);
            p += 6;
          }
        }
        if (unit >= 0xD800 && unit <= 0xDFFF)
          throw std::runtime_error("a string holds half of a surrogate pair, which TOML cannot write");
        static const char digits[] = "0123456789ABCDEF";
        out_ += unit > 0xFFFF ? "\\U" : "\\u";
        for (int shift = unit > 0xFFFF ? 28 : 12; shift >= 0; shift -= 4) out_ += digits[(unit >> shift) & 15];
      } else if (e - p >= 2) {
        out_.append(p, 2);  // \" \\ \b \f \n \r \t mean the same in TOML
        p += 2;
      } else {
        throw std::runtime_error("internal error: unexpected text from the JSON writer");
      }
    }
    out_ += '"';
  }

  static unsigned code_unit(const char* p) {
    unsigned unit = 0;
    for (int i = 0; i < 4; ++i) {
      const int digit = hex_digit(p[i]);
      if (digit < 0) throw std::runtime_error("internal error: unexpected text from the JSON writer");
      unit = unit * 16 + static_cast<unsigned>(digit);
    }
    return unit;
  }

  // TOML allows a key once in a table; an R list may hold a name twice.
  void unique_keys(const node& table, const std::string& path) {
    if (table.kids.size() < 2) return;
    std::vector<std::string_view> keys;
    keys.reserve(table.kids.size());
    for (const node& kid : table.kids) keys.push_back(kid.key);
    std::sort(keys.begin(), keys.end());
    const auto twice = std::adjacent_find(keys.begin(), keys.end());
    if (twice == keys.end()) return;
    throw std::runtime_error("the name " + key(*twice) + " occurs twice in " +
                             (path.empty() ? std::string("the list") : "`" + path + "`") +
                             ", and TOML allows a key once in a table");
  }

  const bool sections_first_;
  std::string out_;
  std::string where_;  // the member being written, for the error for a missing value
};

}  // namespace

// toTOML(): `opts` is what .toml_options() returns, `sections` whether the
// layout is "sections".
extern "C" SEXP glazelite_to_toml(SEXP x, SEXP opts, SEXP sections) {
  bool replaced = false;
  SEXP result = glazelite::guarded([&]() -> SEXP {
    if (TYPEOF(sections) != LGLSXP || XLENGTH(sections) != 1 || LOGICAL(sections)[0] == NA_LOGICAL)
      throw std::runtime_error("invalid layout");
    const bool sections_first = LOGICAL(sections)[0] != 0;
    const std::string json = glazelite::write_generated_json(x, opts, replaced);
    const node root = tree_reader(json.data(), json.data() + json.size()).run();
    const std::string toml = toml_writer(sections_first).run(root);
    // The JSON writer takes R's word for the encoding of a string. TOML text
    // is UTF-8, and fromTOML() refuses anything else.
    size_t line = 0;
    if (!glazelite::valid_utf8_text(toml.data(), toml.data() + toml.size(), line))
      throw std::runtime_error("a string or a name is not valid UTF-8, which TOML text must be "
                               "(line " + std::to_string(line) + " of the text)");
    if (toml.size() > static_cast<size_t>(INT_MAX))
      throw std::runtime_error("the TOML text exceeds R's string-size limit");
    return Rf_ScalarString(Rf_mkCharLenCE(toml.data(), static_cast<int>(toml.size()), CE_UTF8));
  });
  if (replaced) {
    PROTECT(result);
    Rf_warning("%s",
               "the row names were written in place of the data frame column "
               "named '_row'; rename that column to keep it");
    UNPROTECT(1);
  }
  return result;
}

#endif  // GLAZELITE_NO_BACKEND
