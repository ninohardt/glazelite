#include "glazelite.h"

#ifndef GLAZELITE_NO_BACKEND  // see glazelite.h and no_backend.cpp

// Reading YAML. Glaze parses the text into a tree of mappings, sequences and
// scalars; that tree is written as JSON text in memory, and the JSON reader
// builds the R object from it. A YAML document therefore gives the R object
// that fromJSON() gives for the same data, by construction.
//
// Three things are done here because Glaze does not do them:
//   * A stream of several documents is an error. Glaze reads the first one
//     and drops the rest without a word.
//   * A key that a mapping gives twice is kept twice, so that the JSON reader
//     applies its own rule (the last value wins) and the caller is warned.
//     Glaze fills an ordinary map, in which the first value wins silently.
//   * The text is checked to be UTF-8, and a byte order mark is skipped.

#include <glaze/json/generic.hpp>
#include <glaze/yaml.hpp>

#include <algorithm>
#include <cstdint>
#include <cstring>
#include <stdexcept>
#include <string>
#include <string_view>
#include <tuple>
#include <utility>
#include <vector>

namespace {

[[noreturn]] void yaml_error(size_t line, const std::string& what) {
  throw std::runtime_error("invalid YAML at line " + std::to_string(line) + ": " + what);
}

// The map of Glaze's dynamic value, replaced by one that never merges: every
// write adds an entry, so a key that the document repeats is there as often
// as the document has it, in the order of the document.
template <class T>
struct keep_all_map {
  using key_type = std::string;
  using mapped_type = T;
  using value_type = std::pair<std::string, T>;
  using storage = std::vector<value_type>;
  using iterator = typename storage::iterator;
  using const_iterator = typename storage::const_iterator;

  storage items;

  iterator begin() noexcept { return items.begin(); }
  iterator end() noexcept { return items.end(); }
  const_iterator begin() const noexcept { return items.begin(); }
  const_iterator end() const noexcept { return items.end(); }
  bool empty() const noexcept { return items.empty(); }
  std::size_t size() const noexcept { return items.size(); }
  void clear() noexcept { items.clear(); }

  // The last entry with this key. Glaze's YAML reader does not look keys up;
  // the search is linear.
  iterator find(std::string_view key) {
    for (std::size_t i = items.size(); i-- > 0;) {
      if (items[i].first == key) return items.begin() + static_cast<std::ptrdiff_t>(i);
    }
    return items.end();
  }
  const_iterator find(std::string_view key) const {
    for (std::size_t i = items.size(); i-- > 0;) {
      if (items[i].first == key) return items.begin() + static_cast<std::ptrdiff_t>(i);
    }
    return items.end();
  }
  bool contains(std::string_view key) const { return find(key) != end(); }

  std::pair<iterator, bool> insert(value_type&& v) {
    items.push_back(std::move(v));
    return {items.end() - 1, true};
  }
  template <class K, class... A> std::pair<iterator, bool> emplace(K&& key, A&&... args) {
    items.emplace_back(std::piecewise_construct, std::forward_as_tuple(std::forward<K>(key)),
                       std::forward_as_tuple(std::forward<A>(args)...));
    return {items.end() - 1, true};
  }
  template <class K, class... A> std::pair<iterator, bool> try_emplace(K&& key, A&&... args) {
    return emplace(std::forward<K>(key), std::forward<A>(args)...);
  }
  template <class K> T& operator[](K&& key) {
    items.emplace_back(std::piecewise_construct, std::forward_as_tuple(std::forward<K>(key)),
                       std::forward_as_tuple());
    return items.back().second;
  }
  iterator erase(iterator at) { return items.erase(at); }
};

using yaml_value = glz::generic_json<glz::num_mode::i64, keep_all_map>;

// ---- the documents of a stream -----------------------------------------------

struct yaml_stream {
  size_t documents = 0;
  size_t second_line = 0;  // the line on which the second document begins
  // Where the text behind the "..." lines that come before the first document
  // begins, and how many lines lie before that place. Such lines end nothing
  // and belong to no document (production 211 of YAML 1.2.2). Not behind a
  // directive, which needs a document: that stays an error.
  size_t lead = 0;
  size_t lead_lines = 0;
};

// Counts the documents of the text. A line that begins with "---" or "..."
// and goes on with a blank or ends there is a document marker wherever it
// stands: YAML forbids such a line inside every scalar (production 206 of
// YAML 1.2.2), so the lines can be looked at one by one.
yaml_stream count_documents(const char* p, const char* const e) noexcept {
  yaml_stream out;
  const char* const begin = p;
  size_t line = 1;
  bool open = false;  // inside a document
  bool directive = false;  // a directive stands before the first document
  const auto begin_document = [&]() {
    if (++out.documents == 2) out.second_line = line;
    open = true;
  };
  while (p < e) {
    const char* stop = p;
    while (stop < e && *stop != '\n' && *stop != '\r') ++stop;
    bool lead = false;
    const bool marker = stop - p >= 3 && p[0] == p[1] && p[1] == p[2] && (p[0] == '-' || p[0] == '.') &&
                        (stop - p == 3 || p[3] == ' ' || p[3] == '\t');
    if (marker && p[0] == '-') {
      begin_document();
    } else if (marker) {
      open = false;
      // Only a comment may follow the marker on its line; with anything else
      // the line is left to Glaze, which rejects it.
      const char* q = p + 3;
      while (q < stop && (*q == ' ' || *q == '\t')) ++q;
      lead = out.documents == 0 && !directive && (q == stop || *q == '#');
    } else if (!open) {
      // Outside a document: empty lines, comments and directives do not begin
      // one; anything else does.
      const char* q = p;
      while (q < stop && (*q == ' ' || *q == '\t')) ++q;
      if (q < stop && *q != '#' && *p != '%') begin_document();
      if (*p == '%') directive = true;
    }
    p = stop;
    if (p < e) {
      p += (*p == '\r' && e - p >= 2 && p[1] == '\n') ? 2 : 1;
      ++line;
    }
    if (lead) {
      out.lead = static_cast<size_t>(p - begin);
      out.lead_lines = line - 1;
    }
  }
  return out;
}

// ---- the tree as JSON text ----------------------------------------------------

// Writes the tree and takes note of the keys that a mapping gives more than
// once.
class json_writer {
 public:
  explicit json_writer(std::string& out) : out_(out) {}

  void write(const yaml_value& v) { value(v, 0); }

  // How many keys are given more than once, each counted once for its
  // mapping, and where the first of them is, as in "servers[2].port".
  size_t repeated() const noexcept { return repeated_; }
  const std::string& first_repeated() const noexcept { return first_; }

 private:
  struct step {
    const std::string* key;  // nullptr for a position in a sequence
    size_t index;
  };

  void value(const yaml_value& v, unsigned depth) {
    // An alias adds a level without the parser going deeper, so the tree can
    // be deeper than Glaze lets the text nest. The JSON reader stops at 1000.
    if (depth > 900)
      throw std::runtime_error("invalid YAML: sequences and mappings are nested too deeply");
    if (const auto* const object = std::get_if<yaml_value::object_t>(&v.data)) {
      const auto& items = object->items;
      if (items.size() > 1) repeats(items);
      out_ += '{';
      for (size_t i = 0; i < items.size(); ++i) {
        if (i != 0) out_ += ',';
        glazelite::append_json_string(out_, items[i].first, "YAML");
        out_ += ':';
        path_.push_back({&items[i].first, 0});
        value(items[i].second, depth + 1);
        path_.pop_back();
      }
      out_ += '}';
    } else if (const auto* const array = std::get_if<yaml_value::array_t>(&v.data)) {
      out_ += '[';
      for (size_t i = 0; i < array->size(); ++i) {
        if (i != 0) out_ += ',';
        path_.push_back({nullptr, i});
        value((*array)[i], depth + 1);
        path_.pop_back();
      }
      out_ += ']';
    } else if (v.is_string()) {
      glazelite::append_json_string(out_, v.template get<std::string>(), "YAML");
    } else if (v.is_boolean()) {
      out_ += v.template get<bool>() ? "true" : "false";
    } else if (v.template holds<int64_t>()) {
      out_ += std::to_string(v.template get<int64_t>());
    } else if (v.template holds<double>()) {
      glazelite::append_json_double(out_, v.template get<double>());
    } else {
      out_ += "null";
    }
  }

  // Looks for keys that the mapping gives more than once.
  template <class Items> void repeats(const Items& items) {
    const size_t n = items.size();
    size_t found = 0;
    size_t first = n;  // the entry that repeats a key first
    if (n <= 16) {
      for (size_t i = 1; i < n; ++i) {
        bool seen = false, counted = false;
        for (size_t j = 0; j < i && !counted; ++j) {
          if (items[j].first != items[i].first) continue;
          counted = seen;  // the third and later ones are the same key again
          seen = true;
        }
        if (seen && !counted) {
          ++found;
          if (first == n) first = i;
        }
      }
    } else {
      std::vector<std::pair<std::string_view, size_t>> keys;
      keys.reserve(n);
      for (size_t i = 0; i < n; ++i) keys.emplace_back(items[i].first, i);
      std::sort(keys.begin(), keys.end());
      for (size_t i = 0; i < n;) {
        size_t j = i + 1;
        while (j < n && keys[j].first == keys[i].first) ++j;
        if (j - i > 1) {
          ++found;
          first = std::min(first, keys[i + 1].second);  // sorted by position within a key
        }
        i = j;
      }
    }
    if (found == 0) return;
    if (repeated_ == 0) {
      path_.push_back({&items[first].first, 0});
      first_ = path();
      path_.pop_back();
    }
    repeated_ += found;
  }

  std::string path() const {
    std::string out;
    for (const step& s : path_) {
      if (s.key == nullptr) {
        out += '[';
        out += std::to_string(s.index + 1);
        out += ']';
      } else {
        if (!out.empty()) out += '.';
        out += *s.key;
      }
    }
    return out;
  }

  std::string& out_;
  std::vector<step> path_;
  size_t repeated_ = 0;
  std::string first_;
};

// A warning cannot be raised while C++ objects are alive: with
// options(warn = 2) it leaves the function with a jump. The text waits here
// until the call is over.
char pending_warning[512];

void note_repeated_keys(size_t count, std::string where) {
  // Not more of a long key than fits, and no part of a character.
  if (where.size() > 200) {
    size_t cut = 200;
    while (cut > 0 && (static_cast<unsigned char>(where[cut]) & 0xC0) == 0x80) --cut;
    where.resize(cut);
    where += "...";
  }
  if (count == 1) {
    std::snprintf(pending_warning, sizeof(pending_warning),
                  "the YAML document gives a key more than once: '%s'. The last value is kept.",
                  where.c_str());
  } else {
    std::snprintf(pending_warning, sizeof(pending_warning),
                  "the YAML document gives %.0f keys more than once, the first is '%s'. "
                  "The last value of each is kept.",
                  static_cast<double>(count), where.c_str());
  }
}

bool yaml_flag(SEXP x, const char* name) {
  if (TYPEOF(x) != LGLSXP || XLENGTH(x) != 1 || LOGICAL(x)[0] == NA_LOGICAL)
    throw std::runtime_error(std::string(name) + " must be TRUE or FALSE");
  return LOGICAL(x)[0] != 0;
}

// The R object for the YAML text `input`, which ends with a zero byte behind
// its last character.
SEXP yaml_object(std::string_view input, bool sv, bool sdf, bool sm, bool ndf) {
  // A byte order mark at the start is allowed and skipped.
  if (input.size() >= 3 && std::memcmp(input.data(), "\xEF\xBB\xBF", 3) == 0) input.remove_prefix(3);
  size_t line = 1;
  if (!glazelite::valid_utf8_text(input.data(), input.data() + input.size(), line))
    yaml_error(line, "the text is not valid UTF-8");

  const yaml_stream stream = count_documents(input.data(), input.data() + input.size());
  if (stream.documents > 1)
    throw std::runtime_error("the YAML text holds " + std::to_string(stream.documents) +
                             " documents, and one is read; the second begins at line " +
                             std::to_string(stream.second_line));
  // Glaze reads "..." at the start as an empty document and stops there, so
  // the text behind such lines would be lost.
  input.remove_prefix(stream.lead);

  std::string json;
  {
    yaml_value document;
    const glz::error_ctx ec = glz::read_yaml(document, input);
    if (ec) {
      size_t at = 1 + stream.lead_lines;
      const size_t stop = std::min(ec.count, input.size());
      for (size_t i = 0; i < stop; ++i) at += input[i] == '\n';
      // Glaze names the kind of error, as in "syntax_error".
      std::string what = glz::format_error(ec);
      if (what == "exceeded_max_recursive_depth") {
        what = "sequences and mappings are nested more than " +
               std::to_string(glz::yaml::max_yaml_recursive_depth) + " levels deep";
      } else {
        std::replace(what.begin(), what.end(), '_', ' ');
      }
      yaml_error(at, what);
    }
    json.reserve(input.size() + input.size() / 2);
    json_writer writer(json);
    writer.write(document);
    if (writer.repeated() != 0) note_repeated_keys(writer.repeated(), writer.first_repeated());
  }
  return glazelite::read_generated_json(json, sv, sdf, sm, ndf);
}

// Runs `f` as glazelite::guarded() does and then gives the warning that it
// left, if any.
template <class F> SEXP with_warning(F&& f) {
  pending_warning[0] = '\0';
  SEXP out = glazelite::guarded(std::forward<F>(f));
  if (pending_warning[0] != '\0') {
    PROTECT(out);
    Rf_warning("%s", pending_warning);
    UNPROTECT(1);
  }
  return out;
}

}  // namespace

// fromYAML(): `txt` is one string.
extern "C" SEXP glazelite_from_yaml(SEXP txt, SEXP simplify_vector, SEXP simplify_data_frame,
                                    SEXP simplify_matrix, SEXP nested_data_frame) {
  return with_warning([&]() -> SEXP {
    const bool sv = yaml_flag(simplify_vector, "simplifyVector");
    const bool sdf = yaml_flag(simplify_data_frame, "simplifyDataFrame");
    const bool sm = yaml_flag(simplify_matrix, "simplifyMatrix");
    const bool ndf = yaml_flag(nested_data_frame, "nestedDataFrame");
    if (TYPEOF(txt) != STRSXP || XLENGTH(txt) != 1 || STRING_ELT(txt, 0) == NA_STRING)
      throw std::runtime_error("txt must be one YAML string");
    SEXP s = STRING_ELT(txt, 0);
    if (Rf_getCharCE(s) == CE_BYTES)
      throw std::runtime_error("txt is marked as bytes; YAML text must be UTF-8");
    const char* const utf8 = Rf_translateCharUTF8(s);
    return yaml_object(std::string_view(utf8, std::strlen(utf8)), sv, sdf, sm, ndf);
  });
}

// readYAML(): `path` is one string. The file is read here, as read_json()
// reads one, so that R makes no copy of its bytes.
extern "C" SEXP glazelite_read_yaml(SEXP path, SEXP simplify_vector, SEXP simplify_data_frame,
                                    SEXP simplify_matrix, SEXP nested_data_frame) {
  return with_warning([&]() -> SEXP {
    const bool sv = yaml_flag(simplify_vector, "simplifyVector");
    const bool sdf = yaml_flag(simplify_data_frame, "simplifyDataFrame");
    const bool sm = yaml_flag(simplify_matrix, "simplifyMatrix");
    const bool ndf = yaml_flag(nested_data_frame, "nestedDataFrame");
    std::string content;
    try {
      content = glazelite::read_file(path);
    } catch (const std::runtime_error& e) {
      if (std::strncmp(e.what(), "cannot open file", 16) == 0) throw;
      throw std::runtime_error("cannot read the YAML file");
    }
    return yaml_object(content, sv, sdf, sm, ndf);
  });
}

#endif  // GLAZELITE_NO_BACKEND
