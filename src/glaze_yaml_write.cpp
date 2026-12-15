#include "glazelite.h"
#include "json_tree.h"

#ifndef GLAZELITE_NO_BACKEND  // see glazelite.h and no_backend.cpp

// toYAML(): an R object as YAML text.
//
// The JSON writer walks the R object, so that a list, a data frame, a factor
// or a matrix means for YAML what it means for toJSON(). It runs with the
// option `yaml` (see struct options in glaze_writer.cpp) and writes compact
// JSON in which the values that JSON cannot carry are '@' and a literal:
// inf, -inf, nan, a date and a date with a time. json_tree.h reads that text
// into a tree and this file lays the tree out as YAML.
//
// The layout has one rule for each kind of value and does not depend on the
// length of anything:
//   * a mapping is a block, one "key: value" for each line;
//   * a sequence of single values is one line, "[1, 2, 3]";
//   * any other sequence is a block, one "- item" for each line;
//   * a string is one line: plain where every YAML reader takes the text
//     for a string, and in double quotes with escapes otherwise.
// Glaze's own YAML writer is not used: it does not quote a string such as
// "yes", which a YAML 1.1 reader takes for a boolean.

#include <algorithm>
#include <climits>
#include <cstdint>
#include <cstring>
#include <stdexcept>
#include <string>
#include <string_view>
#include <vector>

namespace {

using node = glazelite::json_node;

// fromYAML() reads sequences and mappings to this depth (Glaze's limit, see
// glaze_yaml.cpp), and toYAML() writes none that it could not read back.
constexpr size_t kMaxDepth = 64;

bool is_single(const node& n) {
  return n.t == node::type::missing || n.t == node::type::literal || n.t == node::type::string;
}

// A value that is written within a line: a single value, an empty mapping
// or sequence, and a sequence of single values.
bool is_inline(const node& n) {
  if (is_single(n)) return true;
  if (n.kids.empty()) return true;
  return n.t == node::type::array && std::all_of(n.kids.begin(), n.kids.end(), is_single);
}

bool ascii_alpha(unsigned char c) { return (c >= 'a' && c <= 'z') || (c >= 'A' && c <= 'Z'); }

// Whether the text, compared without regard to case, is a word that a YAML
// 1.1 or 1.2 reader, or a lenient one, takes for null, a boolean or a float.
bool reserved_word(std::string_view s) {
  static constexpr std::string_view words[] = {"null", "true", "false", "yes", "no",  "on",
                                               "off",  "y",    "n",     "inf", "nan", "infinity"};
  if (s.size() > 8) return false;
  char lower[8];
  for (size_t i = 0; i < s.size(); ++i) {
    const char c = s[i];
    lower[i] = (c >= 'A' && c <= 'Z') ? static_cast<char>(c - 'A' + 'a') : c;
  }
  const std::string_view folded(lower, s.size());
  return std::any_of(std::begin(words), std::end(words), [&](std::string_view w) { return w == folded; });
}

// The characters beyond ASCII that are written as an escape: the controls
// U+0080 to U+009F, among them the line end U+0085, the line ends U+2028 and
// U+2029, the byte order mark U+FEFF, and U+FFFE and U+FFFF. Returns the
// code point when one starts at `p`, and 0 otherwise.
unsigned escaped_beyond_ascii(const char* p, const char* e) {
  const unsigned char a = static_cast<unsigned char>(p[0]);
  if (a == 0xC2 && e - p >= 2) {
    const unsigned char b = static_cast<unsigned char>(p[1]);
    if (b >= 0x80 && b <= 0x9F) return b;
  } else if (a == 0xE2 && e - p >= 3) {
    const unsigned char b = static_cast<unsigned char>(p[1]), c = static_cast<unsigned char>(p[2]);
    if (b == 0x80 && (c == 0xA8 || c == 0xA9)) return 0x2000u + c - 0x80u;
  } else if (a == 0xEF && e - p >= 3) {
    const unsigned char b = static_cast<unsigned char>(p[1]), c = static_cast<unsigned char>(p[2]);
    if (b == 0xBB && c == 0xBF) return 0xFEFF;
    if (b == 0xBF && (c == 0xBE || c == 0xBF)) return 0xFFC0u + c - 0x80u;
  }
  return 0;
}

// Whether a string is written without quotes. `json` is the JSON string
// without its quotes. The rule is narrower than YAML's, so that the text is
// a string for every reader and in every place, also inside "[ ]":
//   * it starts with a letter, '_', '/' or a character beyond ASCII (a
//     digit, a sign or a dot could start a number, and the rest are
//     indicators of the format);
//   * it holds letters, digits, single characters beyond ASCII, spaces and
//     _ - . / + @ ( ) = $ % ^ ; < > ! * & ~ | ' only (no ':', '#' or '?',
//     which PyYAML does not take inside "[ ]", no brackets, braces or
//     commas, no tab, and nothing that JSON escapes);
//   * it does not end with a space, and no-break space is not in it;
//   * it is none of the words that some reader takes for another type, and
//     does not start with such a word and a character beyond ASCII.
bool plain(std::string_view json) {
  if (json.empty()) return false;
  const unsigned char first = static_cast<unsigned char>(json.front());
  if (!(ascii_alpha(first) || first == '_' || first == '/' || first >= 0x80)) return false;
  if (json.back() == ' ') return false;
  const char* p = json.data();
  const char* const e = p + json.size();
  for (; p < e; ++p) {
    const unsigned char c = static_cast<unsigned char>(*p);
    if (c >= 0x80) {
      if (escaped_beyond_ascii(p, e)) return false;
      if (c == 0xC2 && e - p >= 2 && static_cast<unsigned char>(p[1]) == 0xA0) return false;
      continue;
    }
    if (ascii_alpha(c) || (c >= '0' && c <= '9')) continue;
    switch (c) {
      case ' ': case '_': case '-': case '.': case '/': case '+': case '@': case '(': case ')':
      case '=': case '$': case '%': case '^': case ';': case '<': case '>': case '!':
      case '*': case '&': case '~': case '|': case '\'':
        continue;
      default:
        return false;
    }
  }
  if (reserved_word(json)) return false;
  // The yaml package (2.3.10) takes such a word for the whole value when a
  // character beyond ASCII follows it: it reads "Noël" as FALSE.
  size_t ascii = 0;
  while (ascii < json.size() && static_cast<unsigned char>(json[ascii]) < 0x80) ++ascii;
  return ascii == json.size() || !reserved_word(json.substr(0, ascii));
}

class yaml_writer {
 public:
  std::string run(const node& root) {
    if (is_inline(root)) {
      inline_value(root);
      out_ += '\n';
    } else if (root.t == node::type::table) {
      members(root, 0, false);
    } else {
      items(root, 0, false);
    }
    return out_;
  }

 private:
  // One step of the way to the value being written, for messages.
  struct step {
    std::string_view key;  // a member of a mapping
    size_t index = 0;      // an item of a sequence, from 1; 0 for a member
  };

  void pad(size_t indent) { out_.append(indent, ' '); }

  void deeper() {
    if (steps_.size() >= kMaxDepth)
      throw std::runtime_error("the object is nested more than " + std::to_string(kMaxDepth) +
                               " levels deep at " + where() + ", and fromYAML() reads no more");
  }

  // The members of a mapping, one for each line, indented by `indent`. With
  // `first_inline` the first one continues the line that is being written.
  void members(const node& table, size_t indent, bool first_inline) {
    unique_keys(table);
    deeper();
    steps_.push_back({});
    for (size_t i = 0; i < table.kids.size(); ++i) {
      const node& kid = table.kids[i];
      steps_.back().key = kid.key;
      if (i || !first_inline) pad(indent);
      // Also a key beyond the 1024 characters that YAML allows before ':'.
      // The form for it, "? key" with ": value" on the next line, is not
      // used: the bundled Glaze reads it wrongly in a mapping that is an
      // item of a sequence ("- ? k" gives the keys "k" and "").
      string(kid.key);
      out_ += ':';
      if (is_inline(kid)) {
        out_ += ' ';
        inline_value(kid);
        out_ += '\n';
      } else {
        out_ += '\n';
        if (kid.t == node::type::table) members(kid, indent + 2, false);
        else items(kid, indent + 2, false);
      }
    }
    steps_.pop_back();
  }

  // The items of a sequence, one "- item" for each line. A mapping or a
  // sequence that is an item starts on the line of its dash.
  void items(const node& array, size_t indent, bool first_inline) {
    deeper();
    steps_.push_back({});
    for (size_t i = 0; i < array.kids.size(); ++i) {
      const node& kid = array.kids[i];
      steps_.back().index = i + 1;
      if (i || !first_inline) pad(indent);
      out_ += "- ";
      if (is_inline(kid)) {
        inline_value(kid);
        out_ += '\n';
      } else if (kid.t == node::type::table) {
        members(kid, indent + 2, true);
      } else {
        items(kid, indent + 2, true);
      }
    }
    steps_.pop_back();
  }

  void inline_value(const node& v) {
    switch (v.t) {
      case node::type::missing:
        out_ += "null";
        break;
      case node::type::literal:
        literal(v);
        break;
      case node::type::string:
        string(v.text);
        break;
      case node::type::array:
        deeper();  // a level like any other, also when it is empty
        out_ += '[';
        for (size_t i = 0; i < v.kids.size(); ++i) {
          if (i) out_ += ", ";
          inline_value(v.kids[i]);
        }
        out_ += ']';
        break;
      case node::type::table:
        deeper();
        out_ += "{}";  // only an empty one is written within a line
        break;
    }
  }

  void literal(const node& v) {
    const std::string_view t = v.text;
    if (v.marked) {
      if (t == "inf") out_ += ".inf";
      else if (t == "-inf") out_ += "-.inf";
      else if (t == "nan") out_ += ".nan";
      else out_ += t;  // a date, or a date with a time
      return;
    }
    // A float in exponent form gets a decimal point and a sign of the
    // exponent, "1.0e+20", which a YAML 1.1 reader needs to see a number.
    const bool number = !t.empty() && (t.front() == '-' || (t.front() >= '0' && t.front() <= '9'));
    const size_t exp = number ? t.find_first_of("eE") : std::string_view::npos;
    if (exp == std::string_view::npos) {
      out_ += t;  // true, false, an integer, a float without an exponent
      return;
    }
    const std::string_view mantissa = t.substr(0, exp);
    out_ += mantissa;
    if (mantissa.find('.') == std::string_view::npos) out_ += ".0";
    out_ += 'e';
    std::string_view digits = t.substr(exp + 1);
    if (digits.empty()) throw std::runtime_error("internal error: unexpected text from the JSON writer");
    if (digits.front() != '-' && digits.front() != '+') out_ += '+';
    out_ += digits;
  }

  // A string or a key. `json` is the JSON string without its quotes.
  void string(std::string_view json) {
    if (plain(json)) {
      out_ += json;
      return;
    }
    // In double quotes. JSON's escapes mean the same in YAML, with three
    // differences: JSON may escape '/', it writes a character beyond U+FFFF
    // as two escapes, and it lets some characters stand that YAML readers
    // take for a line end or do not accept.
    static const char hex[] = "0123456789ABCDEF";
    const auto escape = [&](unsigned code) {
      out_ += code > 0xFFFF ? "\\U" : "\\u";
      for (int shift = code > 0xFFFF ? 28 : 12; shift >= 0; shift -= 4) out_ += hex[(code >> shift) & 15];
    };
    out_ += '"';
    const char* p = json.data();
    const char* const e = p + json.size();
    while (p < e) {
      const unsigned char c = static_cast<unsigned char>(*p);
      if (c >= 0x80) {
        const unsigned code = escaped_beyond_ascii(p, e);
        if (code) {
          escape(code);
          p += code < 0x800 ? 2 : 3;
        } else {
          out_ += *p++;
        }
      } else if (c == 0x7f) {
        out_ += "\\u007F";
        ++p;
      } else if (c != '\\') {
        out_ += *p++;
      } else if (e - p >= 2 && p[1] == '/') {
        out_ += '/';
        p += 2;
      } else if (e - p >= 6 && p[1] == 'u') {
        unsigned unit = glazelite::json_code_unit(p + 2);
        p += 6;
        if (unit >= 0xD800 && unit <= 0xDBFF && e - p >= 6 && p[0] == '\\' && p[1] == 'u') {
          const unsigned low = glazelite::json_code_unit(p + 2);
          if (low >= 0xDC00 && low <= 0xDFFF) {
            unit = 0x10000 + ((unit - 0xD800) << 10) + (low - 0xDC00);
            p += 6;
          }
        }
        if (unit >= 0xD800 && unit <= 0xDFFF)
          throw std::runtime_error("a string holds half of a surrogate pair, which YAML cannot write");
        escape(unit);
      } else if (e - p >= 2) {
        out_.append(p, 2);  // \" \\ \b \f \n \r \t
        p += 2;
      } else {
        throw std::runtime_error("internal error: unexpected text from the JSON writer");
      }
    }
    out_ += '"';
  }

  // YAML allows a key once in a mapping; an R list may hold a name twice.
  void unique_keys(const node& table) {
    const size_t n = table.kids.size();
    if (n < 2) return;
    std::string_view twice;
    bool found = false;
    if (n <= 8) {
      for (size_t i = 1; i < n && !found; ++i) {
        for (size_t j = 0; j < i; ++j) {
          if (table.kids[i].key == table.kids[j].key) {
            twice = table.kids[i].key;
            found = true;
            break;
          }
        }
      }
    } else {
      std::vector<std::string_view> keys;
      keys.reserve(n);
      for (const node& kid : table.kids) keys.push_back(kid.key);
      std::sort(keys.begin(), keys.end());
      const auto at = std::adjacent_find(keys.begin(), keys.end());
      if (at != keys.end()) {
        twice = *at;
        found = true;
      }
    }
    if (!found) return;
    throw std::runtime_error("the name " + quoted(twice) + " occurs twice in " + where() +
                             ", and YAML allows a key once in a mapping");
  }

  // A key in double quotes, for a message.
  std::string quoted(std::string_view json) {
    std::string text = "\"";
    text += json;
    text += '"';
    return text;
  }

  // The place of the value being written, such as `rows[2].id`.
  std::string where() const {
    if (steps_.empty()) return "the object";
    std::string path = "`";
    for (const step& s : steps_) {
      if (s.index) {
        path += '[';
        path += std::to_string(s.index);
        path += ']';
      } else {
        if (path.size() > 1) path += '.';
        path += s.key;
      }
    }
    path += '`';
    return path;
  }

  std::string out_;
  std::vector<step> steps_;
};

}  // namespace

// toYAML(): `opts` is what .yaml_options() returns.
extern "C" SEXP glazelite_to_yaml(SEXP x, SEXP opts) {
  bool replaced = false;
  SEXP result = glazelite::guarded([&]() -> SEXP {
    const std::string json = glazelite::write_generated_json(x, opts, replaced);
    const node root = glazelite::json_tree_reader(json.data(), json.data() + json.size(), "YAML").run();
    const std::string yaml = yaml_writer().run(root);
    // The JSON writer takes R's word for the encoding of a string. YAML
    // text is UTF-8 here, and fromYAML() refuses anything else.
    size_t line = 0;
    if (!glazelite::valid_utf8_text(yaml.data(), yaml.data() + yaml.size(), line))
      throw std::runtime_error("a string or a name is not valid UTF-8, which YAML text must be "
                               "(line " + std::to_string(line) + " of the text)");
    if (yaml.size() > static_cast<size_t>(INT_MAX))
      throw std::runtime_error("the YAML text exceeds R's string-size limit");
    return Rf_ScalarString(Rf_mkCharLenCE(yaml.data(), static_cast<int>(yaml.size()), CE_UTF8));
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
