#ifndef GLAZELITE_JSON_TREE_H
#define GLAZELITE_JSON_TREE_H

// The text of the JSON writer as a tree, for the writers of other formats
// (glaze_toml_write.cpp, glaze_yaml_write.cpp). The writer runs with the
// option `toml` or `yaml` (see struct options in glaze_writer.cpp), so the
// text is compact JSON in which a value that JSON cannot carry is '@' and a
// literal of the other format.

#include <cstdint>
#include <stdexcept>
#include <string>
#include <string_view>
#include <vector>

namespace glazelite {

struct json_node {
  enum class type : uint8_t { missing, literal, string, array, table };
  type t = type::missing;
  std::string_view key;         // in a table: the JSON string of the key, without its quotes
  std::string_view text;        // literal: the token; string: the JSON string without its quotes
  bool marked = false;          // literal: the token came with '@'
  std::vector<json_node> kids;  // the items of an array or the members of a table
};

// Reads the text of the JSON writer. The text is ours, so it is compact and
// well formed; every step is checked all the same. `format` names the format
// that is written, for the message about an object that is nested too deeply.
class json_tree_reader {
 public:
  json_tree_reader(const char* p, const char* e, const char* format) : p_(p), e_(e), format_(format) {}

  json_node run() {
    json_node root = value(0);
    if (p_ != e_) bad();
    return root;
  }

 private:
  [[noreturn]] static void bad() { throw std::runtime_error("internal error: unexpected text from the JSON writer"); }

  std::string_view string() {
    if (p_ == e_ || *p_ != '"') bad();
    const char* const start = ++p_;
    while (p_ < e_ && *p_ != '"') {
      if (*p_ == '\\' && ++p_ == e_) bad();
      ++p_;
    }
    if (p_ >= e_) bad();
    const std::string_view out(start, static_cast<size_t>(p_ - start));
    ++p_;
    return out;
  }

  json_node value(unsigned depth) {
    if (depth > 1000)
      throw std::runtime_error(std::string("the object is nested too deeply for ") + format_);
    json_node n;
    if (p_ == e_) bad();
    if (*p_ == '{') {
      n.t = json_node::type::table;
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
      n.t = json_node::type::array;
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
      n.t = json_node::type::string;
      n.text = string();
      return n;
    }
    const char* const start = p_;
    while (p_ < e_ && *p_ != ',' && *p_ != ']' && *p_ != '}') ++p_;
    std::string_view token(start, static_cast<size_t>(p_ - start));
    if (token.empty()) bad();
    if (token == "null") return n;  // a missing value
    n.t = json_node::type::literal;
    if (token.front() == '@') {  // a literal of the other format
      token.remove_prefix(1);
      n.marked = true;
    }
    n.text = token;
    return n;
  }

  const char* p_;
  const char* e_;
  const char* format_;
};

// The value of the four hexadecimal digits at `p`, as in the escape \uXXXX.
inline unsigned json_code_unit(const char* p) {
  unsigned unit = 0;
  for (int i = 0; i < 4; ++i) {
    const char c = p[i];
    const int digit = (c >= '0' && c <= '9') ? c - '0'
                    : (c >= 'a' && c <= 'f') ? c - 'a' + 10
                    : (c >= 'A' && c <= 'F') ? c - 'A' + 10 : -1;
    if (digit < 0) throw std::runtime_error("internal error: unexpected text from the JSON writer");
    unit = unit * 16 + static_cast<unsigned>(digit);
  }
  return unit;
}

}  // namespace glazelite

#endif
