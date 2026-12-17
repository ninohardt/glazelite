#include "glazelite.h"

#ifndef GLAZELITE_NO_BACKEND  // see glazelite.h and no_backend.cpp

#include <Rversion.h>

#include <glaze/core/read.hpp>
#include <glaze/json/minify.hpp>
#include <glaze/json/prettify.hpp>
#include <glaze/util/glaze_fast_float.hpp>
#include <glaze/util/parse.hpp>

#include <algorithm>
#include <bit>
#include <climits>
#include <cmath>
#include <cstdint>
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <fstream>
#include <iterator>
#include <memory>
#include <stdexcept>
#include <string>
#include <string_view>
#include <unordered_map>
#include <unordered_set>
#include <vector>

namespace {

inline bool is_json_space(char c) noexcept {
  return glz::whitespace_table[static_cast<uint8_t>(c)];
}

// Fast non-cryptographic 64-bit hash for short string interning (<= 64 bytes).
GLZ_ALWAYS_INLINE uint64_t fast_hash(const char* s, size_t n) noexcept {
  uint64_t h = 0x9e3779b97f4a7c15ULL ^ (n * 0xbf58476d1ce4e5b9ULL);
  size_t i = 0;
  for (; i + 8 <= n; i += 8) {
    uint64_t w;
    std::memcpy(&w, s + i, 8);
    h ^= w;
    h *= 0x94d049bb133111ebULL;
    h ^= h >> 31;
  }
  if (i < n) {
    uint64_t tail = 0;
    std::memcpy(&tail, s + i, n - i);
    h ^= tail;
    h *= 0x94d049bb133111ebULL;
    h ^= h >> 31;
  }
  return h ? h : 1ULL;
}

// Small direct-mapped cache of R CHARSXP objects for keys and repeated short
// strings. All cached CHARSXPs live inside a single PROTECTed STRSXP, so R's
// GC keeps them alive for the duration of one parse call.
class charsxp_cache {
 public:
  static constexpr size_t kSlots = 1024;
  static constexpr size_t kMask = kSlots - 1;
  static constexpr size_t kMaxCachedLen = 64;

  charsxp_cache() {
    vec_ = PROTECT(Rf_allocVector(STRSXP, static_cast<R_xlen_t>(kSlots)));
    std::memset(hashes_, 0, sizeof(hashes_));
  }

  charsxp_cache(const charsxp_cache&) = delete;
  charsxp_cache& operator=(const charsxp_cache&) = delete;

  ~charsxp_cache() { UNPROTECT(1); }

  GLZ_ALWAYS_INLINE SEXP intern(const char* s, size_t n) {
    bool hit = false;
    return intern_tracked(s, n, hit);
  }

  GLZ_ALWAYS_INLINE SEXP intern_tracked(const char* s, size_t n, bool& hit) {
    if (n == 0) { hit = true; return R_BlankString; }
    if (n > static_cast<size_t>(INT_MAX)) [[unlikely]]
      throw std::runtime_error("JSON string is too long for R");
    if (n <= kMaxCachedLen) [[likely]] {
      const uint64_t h = fast_hash(s, n);
      const size_t slot = static_cast<size_t>(h) & kMask;
      if (hashes_[slot] == h && lens_[slot] == n &&
          std::memcmp(ptrs_[slot], s, n) == 0) [[likely]] {
        hit = true;
        return sexps_[slot];
      }
      hit = false;
      SEXP c = Rf_mkCharLenCE(s, static_cast<int>(n), CE_UTF8);
      SET_STRING_ELT(vec_, static_cast<R_xlen_t>(slot), c);
      hashes_[slot] = h;
      lens_[slot] = static_cast<uint32_t>(n);
      ptrs_[slot] = CHAR(c);
      sexps_[slot] = c;
      return c;
    }
    hit = false;
    return Rf_mkCharLenCE(s, static_cast<int>(n), CE_UTF8);
  }

  static GLZ_ALWAYS_INLINE SEXP mkchar_direct(const char* s, size_t n) {
    if (n == 0) return R_BlankString;
    if (n > static_cast<size_t>(INT_MAX)) [[unlikely]]
      throw std::runtime_error("JSON string is too long for R");
    return Rf_mkCharLenCE(s, static_cast<int>(n), CE_UTF8);
  }

 private:
  SEXP vec_;
  uint64_t hashes_[kSlots];
  const char* ptrs_[kSlots];
  uint32_t lens_[kSlots];
  SEXP sexps_[kSlots];
};

// Direct-mapped cache of STRSXP `names` attributes for small JSON objects
// (1..16 keys). Sharing an immutable STRSXP across homogeneous JSON records
// relies on R's standard reference-counting copy-on-modify semantics via
// Rf_setAttrib() and eliminates thousands of STRSXP allocations on nested lists.
class names_cache {
 public:
  static constexpr size_t kSlots = 64;
  static constexpr size_t kMask = kSlots - 1;
  static constexpr size_t kMaxKeys = 16;

  names_cache() {
    holder_ = PROTECT(Rf_allocVector(VECSXP, static_cast<R_xlen_t>(kSlots)));
    std::memset(hashes_, 0, sizeof(hashes_));
    std::memset(lens_, 0, sizeof(lens_));
  }

  names_cache(const names_cache&) = delete;
  names_cache& operator=(const names_cache&) = delete;

  ~names_cache() { UNPROTECT(1); }

  GLZ_ALWAYS_INLINE SEXP get_or_make(const SEXP* keys, size_t n) {
    uint64_t h = 0x517cc1b727220a95ULL ^ n;
    for (size_t i = 0; i < n; ++i) {
      h ^= reinterpret_cast<uintptr_t>(keys[i]);
      h *= 0x94d049bb133111ebULL;
      h ^= h >> 31;
    }
    if (h == 0) h = 1;
    const size_t slot = static_cast<size_t>(h) & kMask;
    if (hashes_[slot] == h && lens_[slot] == n) [[likely]] {
      const SEXP* cached = key_ptrs_[slot];
      bool eq = true;
      for (size_t i = 0; i < n; ++i) {
        if (cached[i] != keys[i]) { eq = false; break; }
      }
      if (eq) [[likely]] return sexps_[slot];
    }
    SEXP names = Rf_allocVector(STRSXP, static_cast<R_xlen_t>(n));
    for (size_t i = 0; i < n; ++i) {
      SET_STRING_ELT(names, static_cast<R_xlen_t>(i), keys[i]);
      key_ptrs_[slot][i] = keys[i];
    }
    SET_VECTOR_ELT(holder_, static_cast<R_xlen_t>(slot), names);
    hashes_[slot] = h;
    lens_[slot] = static_cast<uint8_t>(n);
    sexps_[slot] = names;
    return names;
  }

 private:
  SEXP holder_;
  uint64_t hashes_[kSlots];
  uint8_t lens_[kSlots];
  SEXP sexps_[kSlots];
  SEXP key_ptrs_[kSlots][kMaxKeys];
};

// Reusable GC-protected stack of (key, value) SEXPs so building R lists and
// objects needs only two PROTECT slots for the entire parse, regardless of
// size or nesting depth, and allocates each final R vector at its exact size.
class sexp_stack {
 public:
  sexp_stack() {
    cap_ = 4096;
    PROTECT_WITH_INDEX(vals_ = Rf_allocVector(VECSXP, cap_), &vals_idx_);
    PROTECT_WITH_INDEX(keys_ = R_NilValue, &keys_idx_);
  }

  sexp_stack(const sexp_stack&) = delete;
  sexp_stack& operator=(const sexp_stack&) = delete;

  ~sexp_stack() { UNPROTECT(2); }

  R_xlen_t sp() const noexcept { return sp_; }

  void restore(R_xlen_t base) noexcept {
    // Release references above base so intermediate objects can be collected.
    for (R_xlen_t i = base; i < sp_; ++i) {
      SET_VECTOR_ELT(vals_, i, R_NilValue);
    }
    sp_ = base;
  }

  // `v` (and `k`) are not yet reachable from a protected object when they are
  // pushed, so they are protected while the stack allocates.
  GLZ_ALWAYS_INLINE void push_val(SEXP v) {
    if (sp_ == cap_) [[unlikely]] make_room(R_NilValue, v, false);
    SET_VECTOR_ELT(vals_, sp_, v);
    ++sp_;
  }

  GLZ_ALWAYS_INLINE void push_kv(SEXP k, SEXP v) {
    if (sp_ == cap_ || keys_ == R_NilValue) [[unlikely]] make_room(k, v, true);
    SET_STRING_ELT(keys_, sp_, k);
    SET_VECTOR_ELT(vals_, sp_, v);
    ++sp_;
  }

  GLZ_ALWAYS_INLINE void set_val(R_xlen_t idx, SEXP v) noexcept {
    SET_VECTOR_ELT(vals_, idx, v);
  }

  GLZ_ALWAYS_INLINE SEXP key_at(R_xlen_t idx) const noexcept {
    return STRING_ELT(keys_, idx);
  }

  GLZ_ALWAYS_INLINE SEXP val_at(R_xlen_t idx) const noexcept {
    return VECTOR_ELT(vals_, idx);
  }

  // Pops [base, sp_) into a fresh VECSXP of exact length.
  SEXP pop_list(R_xlen_t base) {
    const R_xlen_t n = sp_ - base;
    SEXP out = PROTECT(Rf_allocVector(VECSXP, n));
    for (R_xlen_t i = 0; i < n; ++i) {
      SET_VECTOR_ELT(out, i, VECTOR_ELT(vals_, base + i));
      SET_VECTOR_ELT(vals_, base + i, R_NilValue);
    }
    sp_ = base;
    UNPROTECT(1);
    return out;
  }

  // Pops [base, sp_) into a fresh named VECSXP using a shared/cached names STRSXP.
  SEXP pop_object_with_names(R_xlen_t base, SEXP names) {
    const R_xlen_t n = sp_ - base;
    SEXP out = PROTECT(Rf_allocVector(VECSXP, n));
    for (R_xlen_t i = 0; i < n; ++i) {
      SET_VECTOR_ELT(out, i, VECTOR_ELT(vals_, base + i));
      SET_VECTOR_ELT(vals_, base + i, R_NilValue);
    }
    Rf_setAttrib(out, R_NamesSymbol, names);
    sp_ = base;
    UNPROTECT(1);
    return out;
  }

  // Pops [base, sp_) into a fresh named VECSXP of exact length.
  SEXP pop_object(R_xlen_t base) {
    const R_xlen_t n = sp_ - base;
    SEXP out = PROTECT(Rf_allocVector(VECSXP, n));
    SEXP names = PROTECT(Rf_allocVector(STRSXP, n));
    for (R_xlen_t i = 0; i < n; ++i) {
      SET_STRING_ELT(names, i, STRING_ELT(keys_, base + i));
      SET_VECTOR_ELT(out, i, VECTOR_ELT(vals_, base + i));
      SET_VECTOR_ELT(vals_, base + i, R_NilValue);
    }
    Rf_setAttrib(out, R_NamesSymbol, names);
    sp_ = base;
    UNPROTECT(2);
    return out;
  }

 private:
  void make_room(SEXP k, SEXP v, bool with_keys) {
    PROTECT(k);
    PROTECT(v);
    if (sp_ == cap_) grow();
    if (with_keys && keys_ == R_NilValue) ensure_keys();
    UNPROTECT(2);
  }

  void ensure_keys() {
    REPROTECT(keys_ = Rf_allocVector(STRSXP, cap_), keys_idx_);
  }

  void grow() {
    if (cap_ > R_XLEN_T_MAX / 2)
      throw std::runtime_error("JSON container is too large for R");
    const R_xlen_t next = cap_ * 2;
    REPROTECT(vals_ = Rf_xlengthgets(vals_, next), vals_idx_);
    if (keys_ != R_NilValue) {
      REPROTECT(keys_ = Rf_xlengthgets(keys_, next), keys_idx_);
    }
    cap_ = next;
  }

  SEXP vals_;
  SEXP keys_;
  PROTECT_INDEX vals_idx_;
  PROTECT_INDEX keys_idx_;
  R_xlen_t cap_ = 0;
  R_xlen_t sp_ = 0;
};

struct stack_guard {
  sexp_stack& s;
  R_xlen_t base;
  bool active = true;
  stack_guard(sexp_stack& stack) noexcept : s(stack), base(stack.sp()) {}
  void release() noexcept { active = false; }
  ~stack_guard() { if (active) s.restore(base); }
};

// Growable GC-protected STRSXP for atomic string vectors and matrix strings.
class protected_str_vec {
 public:
  explicit protected_str_vec(R_xlen_t initial_cap = 0) {
    PROTECT_WITH_INDEX(vec_ = initial_cap > 0 ? Rf_allocVector(STRSXP, initial_cap) : R_NilValue,
                       &idx_);
    cap_ = initial_cap;
  }

  protected_str_vec(const protected_str_vec&) = delete;
  protected_str_vec& operator=(const protected_str_vec&) = delete;

  ~protected_str_vec() { UNPROTECT(1); }

  void ensure(R_xlen_t need) {
    if (need <= cap_) return;
    R_xlen_t next = cap_ == 0 ? 16 : cap_;
    while (next < need) {
      if (next > R_XLEN_T_MAX / 2) { next = need; break; }
      next *= 2;
    }
    if (vec_ == R_NilValue) {
      REPROTECT(vec_ = Rf_allocVector(STRSXP, next), idx_);
    } else {
      REPROTECT(vec_ = Rf_xlengthgets(vec_, next), idx_);
    }
    cap_ = next;
  }

  // `s` may be a new CHARSXP that nothing else references yet.
  GLZ_ALWAYS_INLINE void set(R_xlen_t i, SEXP s) {
    if (i >= cap_) [[unlikely]] {
      PROTECT(s);
      ensure(i + 1);
      UNPROTECT(1);
    }
    SET_STRING_ELT(vec_, i, s);
  }

  void fill_na(R_xlen_t from, R_xlen_t to) {
    if (from >= to) return;
    ensure(to);
    for (R_xlen_t i = from; i < to; ++i) SET_STRING_ELT(vec_, i, NA_STRING);
  }

  SEXP finalize(R_xlen_t len) {
    if (vec_ == R_NilValue) return Rf_allocVector(STRSXP, len);
    if (cap_ == len) return vec_;
    REPROTECT(vec_ = Rf_xlengthgets(vec_, len), idx_);
    cap_ = len;
    return vec_;
  }

  // For a vector that is used as a reusable buffer: returns a fresh STRSXP
  // holding the first `len` elements and leaves the buffer to be overwritten.
  // The elements stay referenced by the buffer while the result is allocated.
  // A buffer that one long array has grown is given up, so that it does not
  // keep that memory for the rest of the parse.
  // Kept out of line: inlined, it slowed the number paths of parse_atomic_array().
  GLZ_NO_INLINE SEXP copy_out(R_xlen_t len) {
    SEXP out = Rf_allocVector(STRSXP, len);
    for (R_xlen_t i = 0; i < len; ++i) SET_STRING_ELT(out, i, STRING_ELT(vec_, i));
    if (cap_ > kKeepCap) {
      PROTECT(out);
      REPROTECT(vec_ = Rf_allocVector(STRSXP, kKeepCap), idx_);
      cap_ = kKeepCap;
      UNPROTECT(1);
    }
    return out;
  }

  SEXP raw() const noexcept { return vec_; }

  static constexpr R_xlen_t kKeepCap = 1024;

 private:
  SEXP vec_;
  PROTECT_INDEX idx_;
  R_xlen_t cap_ = 0;
};

// Uninitialized growable buffer for POD types (int, double), avoiding the
// zero-fill cost of std::vector::resize() when writing directly via pointer.
template <class T>
class raw_vec {
 public:
  raw_vec() = default;
  raw_vec(const raw_vec&) = delete;
  raw_vec& operator=(const raw_vec&) = delete;
  ~raw_vec() { std::free(data_); }

  T* data() noexcept { return data_; }
  const T* data() const noexcept { return data_; }
  size_t size() const noexcept { return size_; }
  size_t capacity() const noexcept { return cap_; }
  void clear() noexcept { size_ = 0; }
  void set_size(size_t n) noexcept { size_ = n; }

  void reserve(size_t need) {
    if (need <= cap_) return;
    size_t next = cap_ ? cap_ : 16;
    while (next < need) next *= 2;
    T* p = static_cast<T*>(std::realloc(data_, next * sizeof(T)));
    if (!p) throw std::bad_alloc();
    data_ = p;
    cap_ = next;
  }

  void assign(size_t n, T val) {
    reserve(n);
    for (size_t i = 0; i < n; ++i) data_[i] = val;
    size_ = n;
  }

  GLZ_ALWAYS_INLINE void push_back(T val) {
    if (size_ == cap_) [[unlikely]] reserve(cap_ ? cap_ * 2 : 16);
    data_[size_++] = val;
  }

 private:
  T* data_ = nullptr;
  size_t size_ = 0;
  size_t cap_ = 0;
};

// The warnings that jsonlite gives for a "_row" field (see row_field_names()).
// R warnings must wait until glazelite::guarded() has returned, so the parser
// only notes them here; read_guarded() gives them.
struct row_field_warnings {
  bool coerced = false;
  bool duplicated = false;
};
row_field_warnings row_warnings;

// A whole number as R's as.character() writes an integer.
SEXP int_charsxp(int v) {
  char buf[16];
  std::snprintf(buf, sizeof buf, "%d", v);
  return Rf_mkChar(buf);
}

// `x`, a character vector, as make.unique(x) returns it: the second and
// later occurrences of a name get ".1", ".2", ... appended, skipping names
// that are in use. `x` must be protected; the result is not.
SEXP make_unique_names(SEXP x) {
  const R_xlen_t n = XLENGTH(x);
  SEXP out = PROTECT(Rf_allocVector(STRSXP, n));
  std::unordered_set<std::string> used;
  std::unordered_map<std::string, int> next;  // the first count to try
  used.reserve(static_cast<size_t>(n) * 2);
  for (R_xlen_t i = 0; i < n; ++i) used.emplace(CHAR(STRING_ELT(x, i)));
  std::unordered_set<std::string> seen;
  for (R_xlen_t i = 0; i < n; ++i) {
    SEXP s = STRING_ELT(x, i);
    std::string name(CHAR(s));
    if (seen.insert(name).second) {
      SET_STRING_ELT(out, i, s);
      continue;
    }
    int& cnt = next.try_emplace(name, 1).first->second;
    std::string candidate;
    for (;; ++cnt) {
      candidate = name + "." + std::to_string(cnt);
      if (used.find(candidate) == used.end()) break;
    }
    ++cnt;
    used.insert(candidate);
    SET_STRING_ELT(out, i, Rf_mkCharLenCE(candidate.data(), static_cast<int>(candidate.size()), CE_UTF8));
  }
  UNPROTECT(1);
  return out;
}

// The row names that jsonlite makes of a "_row" column `rn` of a data frame
// with `n` rows: doubles are truncated to integers (NA outside R's integer
// range); missing values become "NA_1", "NA_2", ...; duplicated names are
// made unique for strings and replaced by 1, 2, ... otherwise, with a
// warning; logical values become strings. `rn` must be protected; the
// result is not.
SEXP row_field_names(SEXP rn, R_xlen_t n) {
  int nprot = 0;
  SEXP v = rn;
  if (TYPEOF(v) == REALSXP) {
    v = PROTECT(Rf_allocVector(INTSXP, n));
    ++nprot;
    const double* d = REAL(rn);
    int* o = INTEGER(v);
    for (R_xlen_t i = 0; i < n; ++i) {
      const double x = d[i];
      if (ISNAN(x)) {
        o[i] = NA_INTEGER;
      } else if (x >= 2147483648.0 || x <= -2147483648.0) {
        o[i] = NA_INTEGER;
        row_warnings.coerced = true;
      } else {
        o[i] = static_cast<int>(x);
      }
    }
  }
  const bool is_str = TYPEOF(v) == STRSXP;
  R_xlen_t missing = 0;
  for (R_xlen_t i = 0; i < n; ++i) {
    if (is_str ? STRING_ELT(v, i) == NA_STRING
               : (TYPEOF(v) == INTSXP ? INTEGER(v)[i] == NA_INTEGER : LOGICAL(v)[i] == NA_LOGICAL)) {
      ++missing;
    }
  }
  if (missing) {
    // jsonlite replaces missing values in the vector, which makes numbers
    // and logical values strings.
    SEXP s = PROTECT(Rf_allocVector(STRSXP, n));
    ++nprot;
    R_xlen_t k = 0;
    for (R_xlen_t i = 0; i < n; ++i) {
      SEXP el;
      if (is_str) {
        el = STRING_ELT(v, i);
      } else if (TYPEOF(v) == INTSXP) {
        el = INTEGER(v)[i] == NA_INTEGER ? NA_STRING : int_charsxp(INTEGER(v)[i]);
      } else {
        const int b = LOGICAL(v)[i];
        el = b == NA_LOGICAL ? NA_STRING : Rf_mkChar(b ? "TRUE" : "FALSE");
      }
      if (el == NA_STRING) {
        const std::string name = "NA_" + std::to_string(++k);
        el = Rf_mkChar(name.c_str());
      }
      SET_STRING_ELT(s, i, el);
    }
    v = s;
  }
  bool dup = false;
  if (TYPEOF(v) == STRSXP) {
    std::unordered_set<std::string_view> seen;
    seen.reserve(static_cast<size_t>(n) * 2);
    for (R_xlen_t i = 0; i < n && !dup; ++i) {
      SEXP el = STRING_ELT(v, i);
      dup = !seen.emplace(CHAR(el), static_cast<size_t>(LENGTH(el))).second;
    }
    if (dup) {
      v = PROTECT(make_unique_names(v));
      ++nprot;
    }
  } else {
    // Integers or logical values without missing ones.
    const int* values = TYPEOF(v) == INTSXP ? INTEGER(v) : LOGICAL(v);
    std::unordered_set<int> seen;
    seen.reserve(static_cast<size_t>(n) * 2);
    for (R_xlen_t i = 0; i < n && !dup; ++i) dup = !seen.insert(values[i]).second;
    if (dup) {
      // seq_len(n), as jsonlite sets it.
      v = PROTECT(Rf_allocVector(INTSXP, n));
      ++nprot;
      for (R_xlen_t i = 0; i < n; ++i) INTEGER(v)[i] = static_cast<int>(i + 1);
    } else if (TYPEOF(v) == LGLSXP) {
      // row.names<- makes logical values strings.
      SEXP s = PROTECT(Rf_allocVector(STRSXP, n));
      ++nprot;
      for (R_xlen_t i = 0; i < n; ++i) SET_STRING_ELT(s, i, Rf_mkChar(values[i] ? "TRUE" : "FALSE"));
      v = s;
    }
  }
  if (dup) row_warnings.duplicated = true;
  UNPROTECT(nprot);
  return v;
}

// Runs `f` as glazelite::guarded() does and then gives the warnings that the
// parser noted for "_row" fields.
template <class F>
SEXP read_guarded(F&& f) {
  row_warnings = row_field_warnings();
  SEXP out = glazelite::guarded(std::forward<F>(f));
  if (row_warnings.coerced || row_warnings.duplicated) [[unlikely]] {
    const row_field_warnings noted = row_warnings;
    row_warnings = row_field_warnings();
    PROTECT(out);
    if (noted.coerced) Rf_warning("%s", "NAs introduced by coercion to integer range");
    if (noted.duplicated)
      Rf_warning("%s", "Duplicate names in \"_row\" field. Data frames must have unique row names.");
    UNPROTECT(1);
  }
  return out;
}

// Zero-DOM single-pass JSON parser writing directly into R objects, built on
// Glaze's fast_float, UTF-8 validation, and Unicode escape primitives.
class direct_parser {
 public:
  // As in jsonlite, simplify_data_frame works without simplify_vector: the
  // columns of a data frame are then simplified as if simplify_vector were
  // set (see frame_scope), and the values outside data frames are not.
  // `bigint_as_char`: integers beyond +-2^53 that fit a 64-bit integer are
  // read as their text, as jsonlite's bigint_as_char = TRUE does.
  direct_parser(bool simplify_vector, bool simplify_data_frame, bool simplify_matrix,
                bool nested_data_frame, bool bigint_as_char = false)
      : vector_(simplify_vector),
        frame_(simplify_data_frame),
        matrix_(simplify_vector && simplify_matrix),
        matrix_req_(simplify_matrix),
        nested_frame_(nested_data_frame),
        bigint_(bigint_as_char) {
    // After the members that protect something, and released before them.
    PROTECT_WITH_INDEX(memo_vals_ = R_NilValue, &memo_idx_);
  }

  direct_parser(const direct_parser&) = delete;
  direct_parser& operator=(const direct_parser&) = delete;

  ~direct_parser() { UNPROTECT(1); }

  SEXP parse_document(const char* data, size_t len) {
    it_ = data;
    end_ = data + len;
    skip_ws();
    if (it_ >= end_) throw std::runtime_error("invalid JSON input");
    SEXP result = PROTECT(parse_value(0));
    skip_ws();
    if (it_ != end_) {
      UNPROTECT(1);
      throw std::runtime_error("invalid JSON input");
    }
    UNPROTECT(1);
    return result;
  }

  struct line_rec {
    const char* ptr;
    size_t len;
  };

  // Parses NDJSON lines directly into a data frame, atomic vector, matrix, or
  // list without constructing an intermediate DOM.
  SEXP parse_ndjson(SEXP lines) {
    const R_xlen_t nlines = XLENGTH(lines);
    std::vector<line_rec> recs;
    recs.reserve(static_cast<size_t>(nlines));
    for (R_xlen_t i = 0; i < nlines; ++i) {
      SEXP s = STRING_ELT(lines, i);
      if (s == NA_STRING) continue;
      if (Rf_getCharCE(s) == CE_BYTES)
        throw std::runtime_error("strings with \"bytes\" encoding cannot be parsed as JSON");
      const char* raw = CHAR(s);
      const char* text = Rf_translateCharUTF8(s);
      const size_t len = (text == raw) ? static_cast<size_t>(Rf_length(s)) : std::strlen(text);
      const char* p = text;
      const char* e = text + len;
      while (p < e && is_json_space(*p)) ++p;
      if (p == e) continue;
      recs.push_back({p, static_cast<size_t>(e - p)});
    }
    return parse_ndjson_records(recs);
  }

  // Splits a mutable NDJSON file buffer in place and parses the records
  // directly, without creating an R string per line. Lines end with LF, CR LF
  // or a lone CR, which is how readLines() splits them. Every record is
  // NUL-terminated, which the number parser relies on. A UTF-8 byte-order
  // mark at the start of the file is skipped; `at_file_start` is false for
  // the later pages of a file that is read page by page.
  SEXP parse_ndjson_buffer(std::string& content, bool at_file_start = true) {
    std::vector<line_rec> recs;
    char* p = content.data();
    char* const end = p + content.size();
    if (at_file_start && end - p >= 3 && std::memcmp(p, "\xEF\xBB\xBF", 3) == 0) p += 3;
    // Adds the line [first, last). `*last` is a line end or the terminator
    // of the buffer, so it can be overwritten with NUL.
    auto add_line = [&recs](char* first, char* last) {
      *last = '\0';
      while (first < last && is_json_space(*first)) ++first;
      if (first < last) recs.push_back({first, static_cast<size_t>(last - first)});
    };
    // Most files have no CR at all: look once, not once per line.
    const bool has_cr = p < end && std::memchr(p, '\r', static_cast<size_t>(end - p)) != nullptr;
    while (p < end) {
      char* nl = static_cast<char*>(std::memchr(p, '\n', static_cast<size_t>(end - p)));
      char* const segment_end = nl ? nl : end;
      char* start = p;
      if (has_cr) {
        while (char* cr = static_cast<char*>(
                   std::memchr(start, '\r', static_cast<size_t>(segment_end - start)))) {
          add_line(start, cr);
          start = cr + 1;
        }
      }
      add_line(start, segment_end);
      p = nl ? (nl + 1) : end;
    }
    records_seen_ = recs.size();
    return parse_ndjson_records(recs);
  }

  // Records that came before the ones being parsed, for error messages when
  // a file is read page by page.
  void set_record_base(size_t n) { record_base_ = n; }

  // Makes the parser read "-I", "-J" and "-N" as Inf, -Inf and NaN. JSON has
  // no such numbers; the TOML and YAML readers write them so for the floats
  // inf and nan when they hand a document over as JSON text (see
  // glaze_toml.cpp and glaze_yaml.cpp).
  void allow_nonfinite() { nonfinite_ = true; }
  // Keeps a "_row" field of records as a column instead of making it the row
  // names, as the TOML and YAML readers did before jsonlite's rule was
  // adopted for JSON.
  void keep_row_field() { row_names_ = false; }
  // Number of records in the buffer that parse_ndjson_buffer() last split.
  size_t records_seen() const { return records_seen_; }

  SEXP parse_ndjson_records(const std::vector<line_rec>& recs) {
    if (recs.empty()) return R_NilValue;

    // Fast path: NDJSON of objects -> direct data frame.
    if (frame_ && recs[0].ptr[0] == '{') {
      SEXP df = parse_ndjson_frame(recs);
      if (df != R_NilValue) return df;
    }

    // Fast path: NDJSON of scalars -> direct atomic vector.
    if (vector_ && recs[0].ptr[0] != '{' && recs[0].ptr[0] != '[') {
      SEXP vec = parse_ndjson_atomic(recs);
      if (vec != R_NilValue) return vec;
    }

    // Fast path: NDJSON of arrays -> direct matrix.
    if (matrix_ && recs[0].ptr[0] == '[' && all_valid(recs)) {
      // Combine into a synthetic array buffer for matrix simplification. The
      // records were validated one by one above: joined text can be a valid
      // array even when single lines are not ("[1,2],[3" and "4]").
      size_t total = 2;
      for (const auto& r : recs) total += r.len + 1;
      std::string joined;
      joined.reserve(total);
      joined.push_back('[');
      for (size_t i = 0; i < recs.size(); ++i) {
        if (i) joined.push_back(',');
        joined.append(recs[i].ptr, recs[i].len);
      }
      joined.push_back(']');
      it_ = joined.data();
      end_ = it_ + joined.size();
      ++it_;  // past '['
      SEXP m = parse_matrix(joined.data(), 0);
      if (m != R_NilValue && it_ == end_) return m;
    }

    // Generic fallback: parse each record into a VECSXP list.
    const size_t n = recs.size();
    SEXP out = PROTECT(Rf_allocVector(VECSXP, static_cast<R_xlen_t>(n)));
    for (size_t i = 0; i < n; ++i) {
      it_ = recs[i].ptr;
      end_ = it_ + recs[i].len;
      try {
        SEXP v = parse_value(1);
        skip_ws();
        if (it_ != end_) throw std::runtime_error("trailing");
        SET_VECTOR_ELT(out, static_cast<R_xlen_t>(i), v);
      } catch (const glazelite::interrupted&) {
        UNPROTECT(1);
        throw;
      } catch (const std::runtime_error& e) {
        UNPROTECT(1);
        if (std::strstr(e.what(), "\\u0000") || std::strstr(e.what(), "too deep") ||
            std::strstr(e.what(), "too long"))
          throw;
        throw std::runtime_error("invalid JSON in record " + std::to_string(record_base_ + i + 1));
      }
      tick();
    }
    UNPROTECT(1);
    return out;
  }

 private:
  template <class Records> static bool all_valid(const Records& recs);

  bool vector_;
  bool frame_;
  bool matrix_;
  // simplifyMatrix as given, for the values inside data frames.
  bool matrix_req_;
  // Whether a field of objects becomes a data frame column. If not, it is a
  // list column with one named list per record.
  bool nested_frame_;
  bool bigint_;

  // Inside a data frame, values are simplified as jsonlite simplifies the
  // columns of one: with simplifyVector on and simplifyMatrix as given. The
  // flags are restored however the data frame attempt ends.
  struct frame_scope {
    direct_parser& p;
    const bool vector;
    const bool matrix;
    explicit frame_scope(direct_parser& parser)
        : p(parser), vector(parser.vector_), matrix(parser.matrix_) {
      p.vector_ = true;
      p.matrix_ = p.matrix_req_;
    }
    frame_scope(const frame_scope&) = delete;
    frame_scope& operator=(const frame_scope&) = delete;
    ~frame_scope() {
      p.vector_ = vector;
      p.matrix_ = matrix;
    }
  };

  // Integers read as text under bigint_as_char, by their position in the
  // vector, column or matrix being built. The text points into the input,
  // which outlives the parse.
  using big_list = std::vector<std::pair<R_xlen_t, std::string_view>>;
  // For parse_atomic_array(), which does not recurse.
  big_list big_atomic_;

  static constexpr double kBigintLimit = 9007199254740992.0;  // 2^53

  // Whether the number [start, stop), read as the double `dv`, is one that
  // jsonlite's bigint_as_char returns as text: written without fraction or
  // exponent, beyond +-2^53, and within the range of a signed 64-bit
  // integer (-2^63 itself is not, as in jsonlite's YAJL).
  static GLZ_NO_INLINE bool bigint_text(const char* start, const char* stop, double dv) noexcept {
    if (!(dv >= kBigintLimit || dv <= -kBigintLimit)) return false;
    const char* p = start;
    if (p < stop && *p == '-') ++p;
    const size_t digits = static_cast<size_t>(stop - p);
    if (digits < 16 || digits > 19) return false;
    uint64_t v = 0;
    for (; p < stop; ++p) {
      const unsigned d = static_cast<unsigned char>(*p - '0');
      if (d > 9) return false;
      v = v * 10 + d;
    }
    return v > 9007199254740992ULL && v <= 9223372036854775807ULL;
  }

  // `x`, a double vector that nothing protects yet, as the character vector
  // that jsonlite gives for numbers next to integers read as text: whole
  // numbers in R's integer range as integers, other numbers as R's
  // as.character() writes doubles, and the integers in `bigs` as their text.
  // `pos` maps a position in `bigs` to one in `x`. (A whole number written
  // with a fraction or exponent, such as 1e5 or 100000.0, is a double in
  // jsonlite and may be written as "1e+05" there.)
  template <class Pos>
  static SEXP bigs_to_strings(SEXP x, const big_list& bigs, Pos pos) {
    PROTECT(x);
    SEXP out = PROTECT(Rf_coerceVector(x, STRSXP));
    const double* values = REAL(x);
    const R_xlen_t n = XLENGTH(x);
    for (R_xlen_t i = 0; i < n; ++i) {
      const double v = values[i];
      if (!ISNAN(v) && v == std::trunc(v) && std::fabs(v) <= static_cast<double>(INT_MAX)) {
        char text[16];
        const int len = std::snprintf(text, sizeof(text), "%d", static_cast<int>(v));
        SET_STRING_ELT(out, i, Rf_mkCharLenCE(text, len, CE_UTF8));
      }
    }
    for (const auto& b : bigs) {
      SET_STRING_ELT(out, pos(b.first),
                     Rf_mkCharLenCE(b.second.data(), static_cast<int>(b.second.size()), CE_UTF8));
    }
    UNPROTECT(2);
    return out;
  }
  static SEXP bigs_to_strings(SEXP x, const big_list& bigs) {
    return bigs_to_strings(x, bigs, [](R_xlen_t i) { return i; });
  }
  const char* it_ = nullptr;
  const char* end_ = nullptr;
  size_t ticks_ = 0;
  size_t record_base_ = 0;
  size_t records_seen_ = 0;
  bool nonfinite_ = false;
  bool row_names_ = true;
  std::string str_buf_;
  raw_vec<int> tmp_ints_;
  raw_vec<double> tmp_reals_;
  // String counterpart of the two buffers above, for arrays below the top
  // level: a document with many short string arrays would otherwise allocate
  // and protect a growable vector for each of them.
  protected_str_vec tmp_strs_{64};
  charsxp_cache cache_;
  names_cache names_cache_;
  sexp_stack stack_;

  // Arrays of records that had to be read more than once while an enclosing
  // array of records was still being tried as a data frame, with their
  // results. The enclosing array may be read again as well, and without this
  // every level of such nesting doubled the work: 22 levels took seconds.
  // The keys point into the input, which outlives the parser.
  // `vector`: simplifyVector when the result was made. A result made inside a
  // data frame, where it is on, is not reused outside one where it is off.
  struct memo_entry {
    const char* end;
    R_xlen_t slot;
    bool vector;
  };
  std::unordered_map<const char*, memo_entry> memo_;
  SEXP memo_vals_ = R_NilValue;
  PROTECT_INDEX memo_idx_ = 0;
  R_xlen_t memo_n_ = 0;
  // Number of arrays of records that are being tried as a data frame.
  unsigned df_active_ = 0;
  struct df_attempt {
    unsigned& n;
    explicit df_attempt(unsigned& count) : n(count) { ++n; }
    df_attempt(const df_attempt&) = delete;
    df_attempt& operator=(const df_attempt&) = delete;
    ~df_attempt() { --n; }
  };

  GLZ_NO_INLINE void memo_store(const char* array_start, SEXP value) {
    if (!memo_.try_emplace(array_start, memo_entry{it_, memo_n_, vector_}).second) return;
    PROTECT(value);
    if (memo_vals_ == R_NilValue) {
      REPROTECT(memo_vals_ = Rf_allocVector(VECSXP, 16), memo_idx_);
    } else if (memo_n_ == XLENGTH(memo_vals_)) {
      REPROTECT(memo_vals_ = Rf_xlengthgets(memo_vals_, memo_n_ * 2), memo_idx_);
    }
    SET_VECTOR_ELT(memo_vals_, memo_n_, value);
    ++memo_n_;
    UNPROTECT(1);
  }

  // The rest of parse_array() for an array of records inside another one
  // that could not be read in one pass: `value` is its data frame, or
  // R_NilValue when it has to be read as a list.
  GLZ_NO_INLINE SEXP parse_records_again(const char* array_start, unsigned depth, SEXP value) {
    if (value == R_NilValue) {
      it_ = array_start + 1;
      value = parse_generic_list(depth);
    }
    memo_store(array_start, value);
    return value;
  }

  GLZ_ALWAYS_INLINE void tick() {
    if ((++ticks_ & 65535) == 0) glazelite::check_interrupt();
  }

  GLZ_ALWAYS_INLINE void skip_ws() noexcept {
    if (it_ < end_ && !glz::whitespace_table[static_cast<uint8_t>(*it_)]) [[likely]] return;
    while (it_ < end_ && glz::whitespace_table[static_cast<uint8_t>(*it_)]) ++it_;
  }

  [[noreturn]] static void syntax_error() {
    throw std::runtime_error("invalid JSON input");
  }

  // Parses a JSON string starting at *it_ == '"'.
  // Sets `out` to the unescaped UTF-8 view (either directly inside the input
  // buffer when no escapes exist, or inside `str_buf_`) and `was_raw` to true
  // when no backslash escape was present.
  GLZ_ALWAYS_INLINE void parse_string(std::string_view& out, bool& was_raw) {
    ++it_;  // skip opening '"'
    const char* const start = it_;

    // Fast SWAR scan for printable ASCII without '"', '\\', control chars, or
    // non-ASCII bytes. Handles 99%+ of keys and strings with zero copying.
    while (end_ - it_ >= 8) {
      uint64_t w;
      std::memcpy(&w, it_, 8);
      if (w & 0x8080808080808080ULL) [[unlikely]] break;
      const uint64_t ctrl = ~(w + 0x6060606060606060ULL) & 0x8080808080808080ULL;
      const uint64_t q = w ^ 0x2222222222222222ULL;
      const uint64_t quote = (q - 0x0101010101010101ULL) & ~q & 0x8080808080808080ULL;
      const uint64_t b = w ^ 0x5C5C5C5C5C5C5C5CULL;
      const uint64_t bslash = (b - 0x0101010101010101ULL) & ~b & 0x8080808080808080ULL;
      const uint64_t mask = ctrl | quote | bslash;
      if (!mask) {
        it_ += 8;
        continue;
      }
      if constexpr (std::endian::native == std::endian::little) {
        it_ += (std::countr_zero(mask) >> 3);
      } else {
        it_ += (std::countl_zero(mask) >> 3);
      }
      if (*it_ == '"') [[likely]] {
        out = std::string_view(start, static_cast<size_t>(it_ - start));
        was_raw = true;
        ++it_;
        return;
      }
      break;
    }

    // Byte tail or non-ASCII / escape slow path.
    while (it_ < end_) {
      const unsigned char c = static_cast<unsigned char>(*it_);
      if (c == '"') [[likely]] {
        out = std::string_view(start, static_cast<size_t>(it_ - start));
        was_raw = true;
        ++it_;
        return;
      }
      if (c == '\\' || c >= 0x80) [[unlikely]] {
        parse_string_slow(start, out, was_raw);
        return;
      }
      if (c < 0x20) [[unlikely]] syntax_error();
      ++it_;
    }
    syntax_error();
  }

  void parse_string_slow(const char* start, std::string_view& out, bool& was_raw) {
    // If we stopped on non-ASCII (not '\\'), scan for '"' or '\\' first so
    // unescaped UTF-8 strings still stay zero-copy!
    if (*it_ != '\\') {
      while (it_ < end_) {
        const unsigned char c = static_cast<unsigned char>(*it_);
        if (c == '"') {
          const size_t n = static_cast<size_t>(it_ - start);
          if (!glz::validate_utf8(start, n)) syntax_error();
          out = std::string_view(start, n);
          was_raw = true;
          ++it_;
          return;
        }
        if (c == '\\') break;
        if (c < 0x20) syntax_error();
        ++it_;
      }
      if (it_ >= end_) syntax_error();
    }

    // Contains at least one escape: decode into str_buf_.
    was_raw = false;
    str_buf_.clear();
    const char* seg_start = start;
    bool seg_non_ascii = false;
    // Check if prefix [start, it_) had non-ASCII bytes.
    for (const char* p = start; p < it_; ++p) {
      if (static_cast<unsigned char>(*p) >= 0x80) { seg_non_ascii = true; break; }
    }

    while (it_ < end_) {
      const unsigned char c = static_cast<unsigned char>(*it_);
      if (c == '"') {
        if (it_ > seg_start) {
          const size_t n = static_cast<size_t>(it_ - seg_start);
          if (seg_non_ascii && !glz::validate_utf8(seg_start, n)) syntax_error();
          str_buf_.append(seg_start, n);
        }
        ++it_;
        out = str_buf_;
        return;
      }
      if (c == '\\') {
        if (it_ > seg_start) {
          const size_t n = static_cast<size_t>(it_ - seg_start);
          if (seg_non_ascii && !glz::validate_utf8(seg_start, n)) syntax_error();
          str_buf_.append(seg_start, n);
        }
        ++it_;
        if (it_ >= end_) syntax_error();
        const unsigned char esc = static_cast<unsigned char>(*it_);
        if (esc == 'u') {
          ++it_;
          char utf8[4];
          char* dst = utf8;
          const auto decoded = glz::handle_unicode_code_point(it_, dst, end_);
          if (decoded.written == 0) syntax_error();
          if (decoded.written == 1 && utf8[0] == '\0')
            throw std::runtime_error("JSON strings containing \\u0000 cannot be represented in R");
          str_buf_.append(utf8, decoded.written);
        } else {
          const char mapped = glz::char_unescape_table[esc];
          if (mapped == 0) syntax_error();
          str_buf_.push_back(mapped);
          ++it_;
        }
        seg_start = it_;
        seg_non_ascii = false;
        continue;
      }
      if (c < 0x20) syntax_error();
      if (c >= 0x80) seg_non_ascii = true;
      ++it_;
    }
    syntax_error();
  }

  // Matches literal "true", "false", "null".
  GLZ_ALWAYS_INLINE void match_true() {
    if (end_ - it_ < 4 || std::memcmp(it_, "true", 4) != 0) [[unlikely]] syntax_error();
    it_ += 4;
  }
  GLZ_ALWAYS_INLINE void match_false() {
    if (end_ - it_ < 5 || std::memcmp(it_, "false", 5) != 0) [[unlikely]] syntax_error();
    it_ += 5;
  }
  GLZ_ALWAYS_INLINE void match_null() {
    if (end_ - it_ < 4 || std::memcmp(it_, "null", 4) != 0) [[unlikely]] syntax_error();
    it_ += 4;
  }

  enum class num_status : uint8_t { err, integer, real };

  // Fast double parser using Glaze's null-terminated fast_float adapter.
  // All inputs (R CHARSXP, std::string file buffer) are NUL-terminated at end_.
  GLZ_ALWAYS_INLINE bool parse_double_fast(double& out) noexcept {
    const auto res = glz::from_chars<true>(it_, end_, out);
    if (res.ec != std::errc{} || res.ptr > end_) [[unlikely]] return number_slow(it_, end_, out);
    it_ = res.ptr;
    return true;
  }

  // The path for a number that fast_float rejected, kept out of the fast
  // paths. It is either a valid JSON number beyond the range of a double,
  // such as 1e400 or 1e-400, for which fast_float sets the value to what
  // strtod() gives (an infinity or zero) and `ptr` past the number, as
  // jsonlite reads it; or a token of allow_nonfinite(). Moves `p` past it.
  // With `big`, an integer beyond the range is noted as for bigint_as_char,
  // at index `index` of the vector being read.
  [[gnu::cold]] GLZ_NO_INLINE bool number_slow(const char*& p, const char* e, double& out,
                                 bool big = false, R_xlen_t index = 0) {
    const auto res = glz::from_chars<true>(p, e, out);
    if (res.ec == std::errc::result_out_of_range && res.ptr <= e) {
      if (big && bigint_text(p, res.ptr, out)) {
        big_atomic_.emplace_back(index, std::string_view(p, static_cast<size_t>(res.ptr - p)));
      }
      p = res.ptr;
      return true;
    }
    return parse_nonfinite(p, e, out);
  }

  // The tokens of allow_nonfinite(). They begin like a negative number, so
  // that they arrive wherever a number is read, and no number parser accepts
  // them, so that they cost nothing unless a number has already failed.
  static bool nonfinite_value(char c, double& out) noexcept {
    switch (c) {
      case 'I': out = R_PosInf; return true;
      case 'J': out = R_NegInf; return true;
      case 'N': out = R_NaN; return true;
      default: return false;
    }
  }

  // Reads such a token at `p` and moves `p` past it.
  bool parse_nonfinite(const char*& p, const char* e, double& out) const noexcept {
    if (!nonfinite_ || e - p < 2 || p[0] != '-' || !nonfinite_value(p[1], out)) return false;
    p += 2;
    return true;
  }

  // Fast integer parser. Returns integer if it's a valid JSON integer fitting
  // R's int range [INT_MIN+1, INT_MAX]; returns real (without advancing it_)
  // if decimal/exponent/out-of-range; returns err on malformed JSON number.
  GLZ_ALWAYS_INLINE num_status try_parse_int(int& out) noexcept {
    const char* p = it_;
    bool neg = false;
    if (p < end_ && *p == '-') {
      neg = true;
      ++p;
    }
    if (p >= end_) return num_status::err;
    const unsigned char d0 = static_cast<unsigned char>(*p - '0');
    if (d0 > 9) {
      // Not an integer; a token of allow_nonfinite() is left for the caller's
      // path for doubles.
      double ignored = 0.0;
      return nonfinite_ && neg && nonfinite_value(*p, ignored) ? num_status::real : num_status::err;
    }
    ++p;
    uint64_t val = d0;
    if (d0 == 0) {
      if (p < end_ && static_cast<unsigned char>(*p - '0') <= 9) return num_status::err;
    } else {
      while (p < end_) {
        const unsigned char d = static_cast<unsigned char>(*p - '0');
        if (d > 9) break;
        val = val * 10 + d;
        ++p;
        if (val > static_cast<uint64_t>(INT_MAX)) return num_status::real;
      }
    }
    if (p < end_ && (*p == '.' || *p == 'e' || *p == 'E')) {
      return num_status::real;
    }
    out = neg ? -static_cast<int>(val) : static_cast<int>(val);
    it_ = p;
    return num_status::integer;
  }

  // Parses any JSON number as either R int or double, matching Glaze's
  // generic_i64 rules (including integer exponents like 1e2 -> 100L).
  GLZ_ALWAYS_INLINE num_status parse_number(int& out_int, double& out_dbl) noexcept {
    const num_status st = try_parse_int(out_int);
    if (st == num_status::integer) [[likely]] return num_status::integer;
    if (st == num_status::err) [[unlikely]] return num_status::err;

    // Check for integer with non-negative exponent (e.g. 1e2 -> 100L) when no '.'.
    const char* const start = it_;
    if (!parse_double_fast(out_dbl)) [[unlikely]] return num_status::err;
    // If the token contained no '.' and has an exact R integer value, match
    // glz::generic_i64 (which parses `1e2` as int64_t, while `1.0` stays double).
    const char* const stop = it_;
    bool has_dot = false;
    bool has_exp = false;
    for (const char* q = start; q < stop; ++q) {
      if (*q == '.') { has_dot = true; break; }
      if (*q == 'e' || *q == 'E') has_exp = true;
    }
    if (!has_dot && has_exp) {
      if (out_dbl >= static_cast<double>(INT_MIN + 1) &&
          out_dbl <= static_cast<double>(INT_MAX) &&
          std::trunc(out_dbl) == out_dbl) {
        // Only treat positive/zero exponent as integer (1e-2 has fractional value,
        // 100e-2 has negative exponent which glz::atoi rejects -> double).
        const char* epos = start;
        while (epos < stop && *epos != 'e' && *epos != 'E') ++epos;
        if (epos + 1 < stop && epos[1] != '-') {
          out_int = static_cast<int>(out_dbl);
          return num_status::integer;
        }
      }
    }
    return num_status::real;
  }

  SEXP parse_value(unsigned depth) {
    if (depth > 1000) throw std::runtime_error("JSON nesting is too deep");
    skip_ws();
    if (it_ >= end_) syntax_error();
    switch (*it_) {
      case '"': {
        std::string_view sv;
        bool raw;
        parse_string(sv, raw);
        return Rf_ScalarString(cache_.intern(sv.data(), sv.size()));
      }
      case '{': return parse_object(depth);
      case '[': return parse_array(depth);
      case 't': match_true(); return Rf_ScalarLogical(1);
      case 'f': match_false(); return Rf_ScalarLogical(0);
      case 'n': match_null(); return R_NilValue;
      case '-':
      case '0': case '1': case '2': case '3': case '4':
      case '5': case '6': case '7': case '8': case '9': {
        int iv = 0;
        double dv = 0.0;
        const char* const start = it_;
        const num_status st = parse_number(iv, dv);
        if (st == num_status::integer) return Rf_ScalarInteger(iv);
        if (st == num_status::real) {
          if (bigint_ && bigint_text(start, it_, dv)) [[unlikely]] {
            return Rf_ScalarString(
                Rf_mkCharLenCE(start, static_cast<int>(it_ - start), CE_UTF8));
          }
          return Rf_ScalarReal(dv);
        }
        syntax_error();
      }
      default:
        syntax_error();
    }
  }

  SEXP parse_object(unsigned depth) {
    ++it_;  // skip '{'
    if (it_ >= end_) syntax_error();
    if (*it_ != '"') {
      skip_ws();
      if (it_ >= end_) syntax_error();
      if (*it_ == '}') {
        ++it_;
        SEXP out = PROTECT(Rf_allocVector(VECSXP, 0));
        SEXP names = PROTECT(Rf_allocVector(STRSXP, 0));
        Rf_setAttrib(out, R_NamesSymbol, names);
        UNPROTECT(2);
        return out;
      }
    }

    stack_guard guard(stack_);
    const R_xlen_t base = guard.base;
    // Every key is pushed onto the protected stack before its value is
    // parsed: parsing the value allocates, and nothing else keeps a new key
    // alive (the string cache is direct-mapped and may drop it). The first 16
    // keys are also kept here, for duplicate detection without hashing and
    // for sharing the names vector through names_cache_.
    SEXP local_keys[names_cache::kMaxKeys];
    size_t local_len = 0;
    std::unique_ptr<std::unordered_map<SEXP, R_xlen_t>> key_index;

    for (;;) {
      if (it_ >= end_ || *it_ != '"') {
        skip_ws();
        if (it_ >= end_ || *it_ != '"') syntax_error();
      }
      std::string_view ksv;
      bool raw;
      parse_string(ksv, raw);
      SEXP ksexp = cache_.intern(ksv.data(), ksv.size());

      // The slot of this key: an existing one when the key repeats (the last
      // value wins), otherwise a new one. No R allocation may happen between
      // intern() above and push_kv() below.
      R_xlen_t slot = -1;
      if (!key_index) [[likely]] {
        for (size_t j = 0; j < local_len; ++j) {
          if (local_keys[j] == ksexp) { slot = base + static_cast<R_xlen_t>(j); break; }
        }
        if (slot < 0) {
          if (local_len < names_cache::kMaxKeys) [[likely]] {
            local_keys[local_len++] = ksexp;
          } else {
            // More than 16 keys: index them by pointer from here on.
            key_index = std::make_unique<std::unordered_map<SEXP, R_xlen_t>>();
            key_index->reserve(64);
            for (size_t j = 0; j < local_len; ++j) {
              key_index->emplace(local_keys[j], base + static_cast<R_xlen_t>(j));
            }
          }
        }
      } else {
        auto found = key_index->find(ksexp);
        if (found != key_index->end()) slot = found->second;
      }
      if (slot < 0) {
        slot = stack_.sp();
        if (key_index) key_index->emplace(ksexp, slot);
        stack_.push_kv(ksexp, R_NilValue);
      }

      if (it_ < end_ && *it_ == ':') [[likely]] {
        ++it_;
      } else {
        skip_ws();
        if (it_ >= end_ || *it_ != ':') syntax_error();
        ++it_;
      }

      stack_.set_val(slot, parse_value(depth + 1));

      tick();
      if (it_ < end_ && *it_ == ',') [[likely]] { ++it_; continue; }
      if (it_ < end_ && *it_ == '}') { ++it_; break; }
      skip_ws();
      if (it_ >= end_) syntax_error();
      if (*it_ == ',') { ++it_; continue; }
      if (*it_ == '}') { ++it_; break; }
      syntax_error();
    }

    guard.release();
    if (!key_index) [[likely]] {
      SEXP names = names_cache_.get_or_make(local_keys, local_len);
      return stack_.pop_object_with_names(base, names);
    }
    return stack_.pop_object(base);
  }

  SEXP parse_array(unsigned depth) {
    const char* const array_start = it_;
    ++it_;  // skip '['
    skip_ws();
    if (it_ >= end_) syntax_error();
    if (*it_ == ']') {
      ++it_;
      return Rf_allocVector(VECSXP, 0);
    }

    if (vector_ || frame_) {
      SEXP specialized = R_NilValue;
      const char first = *it_;
      if (first == '{') {
        if (frame_) {
          if (!memo_.empty()) [[unlikely]] {
            if (const auto hit = memo_.find(array_start);
                hit != memo_.end() && hit->second.vector == vector_) {
              it_ = hit->second.end;
              return VECTOR_ELT(memo_vals_, hit->second.slot);
            }
          }
          bool again = false;
          specialized = parse_data_frame(array_start, depth, again);
          if (df_active_ != 0 && (again || specialized == R_NilValue)) [[unlikely]]
            return parse_records_again(array_start, depth, specialized);
        }
      } else if (first == '[') {
        if (matrix_) specialized = parse_matrix(array_start, depth);
      } else if (vector_) {
        specialized = parse_atomic_array(array_start, depth);
      }
      if (specialized != R_NilValue) return specialized;
      // Rewind to immediately after '[' and parse as generic list.
      it_ = array_start + 1;
    }

    return parse_generic_list(depth);
  }

  SEXP parse_generic_list(unsigned depth) {
    stack_guard guard(stack_);
    const R_xlen_t base = guard.base;
    for (;;) {
      SEXP val = parse_value(depth + 1);
      stack_.push_val(val);
      tick();
      skip_ws();
      if (it_ >= end_) syntax_error();
      if (*it_ == ',') { ++it_; continue; }
      if (*it_ == ']') { ++it_; break; }
      syntax_error();
    }
    guard.release();
    return stack_.pop_list(base);
  }

  // -------------------------------------------------------------------------
  // Direct Atomic Vector Parser: [1.5, 2.5, ...] / [1, 2, ...] / ["a", ...]
  // -------------------------------------------------------------------------
  SEXP parse_atomic_array(const char* /*array_start*/, unsigned depth) {
    if (depth + 1 > 1000) return R_NilValue;
    enum class mode : uint8_t { all_null, integer, real, lgl, str };
    mode m = mode::all_null;
    size_t null_count = 0;

    // Reuse member buffers across nested arrays to avoid per-array malloc/free
    // (safe because parse_atomic_array never recurses).
    raw_vec<int>& ints = tmp_ints_;
    raw_vec<double>& reals = tmp_reals_;
    ints.clear();
    reals.clear();
    const bool big = bigint_;
    if (big) big_atomic_.clear();
    // The top-level array is built in place at its estimated size; nested
    // arrays collect their strings in tmp_strs_ and copy them out at the end.
    std::unique_ptr<protected_str_vec> own_strs;
    protected_str_vec* strs = nullptr;
    R_xlen_t str_len = 0;

    const size_t top_hint = (depth == 0 && end_ > it_)
        ? std::min<size_t>(static_cast<size_t>(end_ - it_) / 12u + 16u, 2097152u)
        : 16u;

    // Phase 1: determine initial non-null scalar type.
    for (;;) {
      skip_ws();
      if (it_ >= end_) return R_NilValue;
      const char c = *it_;
      if (c == 'n') {
        if (end_ - it_ < 4 || std::memcmp(it_, "null", 4) != 0) return R_NilValue;
        it_ += 4;
        ++null_count;
      } else if (c == '-' || (c >= '0' && c <= '9')) {
        int iv = 0;
        double dv = 0.0;
        const char* const start = it_;
        const num_status st = parse_number(iv, dv);
        if (st == num_status::err) return R_NilValue;
        if (st == num_status::integer) {
          m = mode::integer;
          if (ints.capacity() < top_hint) ints.reserve(std::max<size_t>(top_hint, null_count + 1));
          ints.assign(null_count, NA_INTEGER);
          ints.push_back(iv);
        } else {
          m = mode::real;
          if (reals.capacity() < top_hint) reals.reserve(std::max<size_t>(top_hint, null_count + 1));
          reals.assign(null_count, NA_REAL);
          if (big && bigint_text(start, it_, dv)) [[unlikely]] {
            big_atomic_.emplace_back(static_cast<R_xlen_t>(reals.size()),
                                     std::string_view(start, static_cast<size_t>(it_ - start)));
          }
          reals.push_back(dv);
        }
        break;
      } else if (c == 't' || c == 'f') {
        bool bv;
        if (c == 't') {
          if (end_ - it_ < 4 || std::memcmp(it_, "true", 4) != 0) return R_NilValue;
          it_ += 4;
          bv = true;
        } else {
          if (end_ - it_ < 5 || std::memcmp(it_, "false", 5) != 0) return R_NilValue;
          it_ += 5;
          bv = false;
        }
        m = mode::lgl;
        if (ints.capacity() < top_hint) ints.reserve(std::max<size_t>(top_hint, null_count + 1));
        ints.assign(null_count, NA_LOGICAL);
        ints.push_back(bv ? 1 : 0);
        break;
      } else if (c == '"') {
        std::string_view sv;
        bool raw;
        parse_string(sv, raw);
        m = mode::str;
        if (depth == 0) {
          own_strs = std::make_unique<protected_str_vec>(
              static_cast<R_xlen_t>(std::max<size_t>(top_hint, null_count + 1)));
          strs = own_strs.get();
        } else {
          strs = &tmp_strs_;
        }
        strs->fill_na(0, static_cast<R_xlen_t>(null_count));
        strs->set(static_cast<R_xlen_t>(null_count), cache_.intern(sv.data(), sv.size()));
        str_len = static_cast<R_xlen_t>(null_count + 1);
        break;
      } else {
        return R_NilValue;
      }

      if (it_ < end_ && *it_ == ',') [[likely]] { ++it_; continue; }
      if (it_ < end_ && *it_ == ']') return R_NilValue;
      skip_ws();
      if (it_ >= end_) return R_NilValue;
      if (*it_ == ',') { ++it_; continue; }
      if (*it_ == ']') {
        // Array of only nulls stays a list of NULL.
        return R_NilValue;
      }
      return R_NilValue;
    }

    // Consume separator after an element (fast path for compact JSON).
    auto next_elem = [&]() -> int {
      if (it_ < end_) [[likely]] {
        if (*it_ == ',') [[likely]] { ++it_; return 1; }
        if (*it_ == ']') { ++it_; return 0; }
      }
      skip_ws();
      if (it_ >= end_) return -1;
      if (*it_ == ',') { ++it_; return 1; }
      if (*it_ == ']') { ++it_; return 0; }
      return -1;
    };

    int cont = next_elem();
    if (cont < 0) return R_NilValue;

    // Tight specialized inner loop per type!
    if (m == mode::integer && cont > 0) {
      for (;;) {
        if (it_ >= end_) return R_NilValue;
        char c = *it_;
        if (glz::whitespace_table[static_cast<uint8_t>(c)]) [[unlikely]] {
          skip_ws();
          if (it_ >= end_) return R_NilValue;
          c = *it_;
        }
        if (c == '-' || (c >= '0' && c <= '9')) [[likely]] {
          int iv = 0;
          const num_status st = try_parse_int(iv);
          if (st == num_status::integer) [[likely]] {
            ints.push_back(iv);
          } else if (st == num_status::real) {
            double dv = 0.0;
            const char* const start = it_;
            const num_status st2 = parse_number(iv, dv);
            if (st2 == num_status::integer) {
              ints.push_back(iv);
            } else if (st2 == num_status::real) {
              // Promote INT -> REAL in place and jump into the REAL loop.
              m = mode::real;
              reals.reserve(std::max<size_t>(ints.size() * 2, top_hint));
              const int* ip = ints.data();
              double* rp = reals.data();
              const size_t n_int = ints.size();
              for (size_t i = 0; i < n_int; ++i)
                rp[i] = ip[i] == NA_INTEGER ? NA_REAL : static_cast<double>(ip[i]);
              reals.set_size(n_int);
              ints.clear();
              if (big && bigint_text(start, it_, dv)) [[unlikely]] {
                big_atomic_.emplace_back(static_cast<R_xlen_t>(n_int),
                                         std::string_view(start, static_cast<size_t>(it_ - start)));
              }
              reals.push_back(dv);
              cont = next_elem();
              if (cont < 0) return R_NilValue;
              break;
            } else {
              return R_NilValue;
            }
          } else {
            return R_NilValue;
          }
        } else if (c == 'n') {
          if (end_ - it_ < 4 || std::memcmp(it_, "null", 4) != 0) return R_NilValue;
          it_ += 4;
          ints.push_back(NA_INTEGER);
        } else {
          return R_NilValue;
        }
        tick();
        cont = next_elem();
        if (cont <= 0) {
          if (cont < 0) return R_NilValue;
          break;
        }
      }
    }

    if (m == mode::real && cont > 0) {
      // Keep cursor and buffer bounds in local registers for maximum throughput.
      const char* p = it_;
      const char* const e = end_;
      size_t count = reals.size();
      double* dst = reals.data();
      size_t cap = reals.capacity();
      for (;;) {
        if (count == cap) [[unlikely]] {
          reals.reserve(cap ? cap * 2 : 16);
          dst = reals.data();
          cap = reals.capacity();
        }
        if ((count & 65535) == 0) [[unlikely]] glazelite::check_interrupt();
        char c = *p;
        if (glz::whitespace_table[static_cast<uint8_t>(c)]) [[unlikely]] {
          do { ++p; } while (p < e && glz::whitespace_table[static_cast<uint8_t>(*p)]);
          if (p >= e) { it_ = p; return R_NilValue; }
          c = *p;
        }
        if (c == '-' || (c >= '0' && c <= '9')) [[likely]] {
          double dv = 0.0;
          const auto res = glz::from_chars<true>(p, e, dv);
          if (res.ec != std::errc{} || res.ptr > e) [[unlikely]] {
            if (!number_slow(p, e, dv, big, static_cast<R_xlen_t>(count))) { it_ = p; return R_NilValue; }
          } else {
            if (big && bigint_text(p, res.ptr, dv)) [[unlikely]] {
              big_atomic_.emplace_back(static_cast<R_xlen_t>(count),
                                       std::string_view(p, static_cast<size_t>(res.ptr - p)));
            }
            p = res.ptr;
          }
          dst[count++] = dv;
        } else if (c == 'n') {
          if (e - p < 4 || std::memcmp(p, "null", 4) != 0) { it_ = p; return R_NilValue; }
          p += 4;
          dst[count++] = NA_REAL;
        } else {
          it_ = p;
          return R_NilValue;
        }
        if (*p == ',') [[likely]] { ++p; continue; }
        if (*p == ']') { ++p; break; }
        while (p < e && glz::whitespace_table[static_cast<uint8_t>(*p)]) ++p;
        if (p >= e) { it_ = p; return R_NilValue; }
        if (*p == ',') { ++p; continue; }
        if (*p == ']') { ++p; break; }
        it_ = p;
        return R_NilValue;
      }
      it_ = p;
      reals.set_size(count);
    }

    if (m == mode::lgl && cont > 0) {
      for (;;) {
        skip_ws();
        if (it_ >= end_) return R_NilValue;
        const char c = *it_;
        if (c == 't') {
          if (end_ - it_ < 4 || std::memcmp(it_, "true", 4) != 0) return R_NilValue;
          it_ += 4;
          ints.push_back(1);
        } else if (c == 'f') {
          if (end_ - it_ < 5 || std::memcmp(it_, "false", 5) != 0) return R_NilValue;
          it_ += 5;
          ints.push_back(0);
        } else if (c == 'n') {
          if (end_ - it_ < 4 || std::memcmp(it_, "null", 4) != 0) return R_NilValue;
          it_ += 4;
          ints.push_back(NA_LOGICAL);
        } else {
          return R_NilValue;
        }
        tick();
        cont = next_elem();
        if (cont <= 0) {
          if (cont < 0) return R_NilValue;
          break;
        }
      }
    }

    if (m == mode::str && cont > 0) {
      for (;;) {
        skip_ws();
        if (it_ >= end_) return R_NilValue;
        const char c = *it_;
        if (c == '"') [[likely]] {
          std::string_view sv;
          bool raw;
          parse_string(sv, raw);
          strs->set(str_len++, cache_.intern(sv.data(), sv.size()));
        } else if (c == 'n') {
          if (end_ - it_ < 4 || std::memcmp(it_, "null", 4) != 0) return R_NilValue;
          it_ += 4;
          strs->set(str_len++, NA_STRING);
        } else {
          return R_NilValue;
        }
        tick();
        cont = next_elem();
        if (cont <= 0) {
          if (cont < 0) return R_NilValue;
          break;
        }
      }
    }

    switch (m) {
      case mode::integer: {
        const R_xlen_t n = static_cast<R_xlen_t>(ints.size());
        SEXP out = Rf_allocVector(INTSXP, n);
        if (n) std::memcpy(INTEGER(out), ints.data(), static_cast<size_t>(n) * sizeof(int));
        return out;
      }
      case mode::real: {
        const R_xlen_t n = static_cast<R_xlen_t>(reals.size());
        SEXP out = Rf_allocVector(REALSXP, n);
        if (n) std::memcpy(REAL(out), reals.data(), static_cast<size_t>(n) * sizeof(double));
        if (big && !big_atomic_.empty()) [[unlikely]] return bigs_to_strings(out, big_atomic_);
        return out;
      }
      case mode::lgl: {
        const R_xlen_t n = static_cast<R_xlen_t>(ints.size());
        SEXP out = Rf_allocVector(LGLSXP, n);
        if (n) std::memcpy(LOGICAL(out), ints.data(), static_cast<size_t>(n) * sizeof(int));
        return out;
      }
      case mode::str:
        return own_strs ? own_strs->finalize(str_len) : tmp_strs_.copy_out(str_len);
      default:
        return R_NilValue;
    }
  }

  // -------------------------------------------------------------------------
  // Direct Columnar Data Frame Parser: [{"a":1,"b":"x"}, ...]
  // -------------------------------------------------------------------------
  static bool is_empty_list(SEXP x) {
    return TYPEOF(x) == VECSXP && XLENGTH(x) == 0 && !Rf_isObject(x) &&
           Rf_getAttrib(x, R_NamesSymbol) == R_NilValue;
  }

  // What jsonlite does to the empty arrays in a list column: among data
  // frames they become data frames without rows or columns, and among atomic
  // vectors they become empty vectors of the type of the first one. A column
  // that holds anything else, NULL included, keeps its empty lists.
  static void fill_empty_lists(SEXP x) {
    const R_xlen_t n = XLENGTH(x);
    R_xlen_t n_empty = 0;
    bool all_frames = true;
    bool all_atomic = true;
    SEXP first = R_NilValue;
    for (R_xlen_t i = 0; i < n; ++i) {
      SEXP el = VECTOR_ELT(x, i);
      if (is_empty_list(el)) { ++n_empty; continue; }
      if (first == R_NilValue) first = el;
      if (all_frames && !Rf_inherits(el, "data.frame")) all_frames = false;
      if (all_atomic) {
        const SEXPTYPE t = TYPEOF(el);
        if (!(t == LGLSXP || t == INTSXP || t == REALSXP || t == STRSXP) ||
            Rf_getAttrib(el, R_DimSymbol) != R_NilValue) all_atomic = false;
      }
      if (!all_frames && !all_atomic) return;
    }
    if (n_empty == 0 || n_empty == n) return;
    SEXP fill;
    if (all_frames) {
      fill = PROTECT(Rf_allocVector(VECSXP, 0));
      SEXP names = PROTECT(Rf_allocVector(STRSXP, 0));
      Rf_setAttrib(fill, R_NamesSymbol, names);
      SEXP row_names = PROTECT(Rf_allocVector(INTSXP, 0));
      Rf_setAttrib(fill, R_RowNamesSymbol, row_names);
      SEXP cls = PROTECT(Rf_mkString("data.frame"));
      Rf_setAttrib(fill, R_ClassSymbol, cls);
      UNPROTECT(3);
    } else {
      fill = PROTECT(Rf_allocVector(TYPEOF(first), 0));
    }
    for (R_xlen_t i = 0; i < n; ++i) {
      if (is_empty_list(VECTOR_ELT(x, i))) SET_VECTOR_ELT(x, i, fill);
    }
    UNPROTECT(1);
  }

  // `list` is a column with one R value per record, for fields that hold
  // arrays, or objects next to other values. `frame` is a column of objects
  // only, which becomes a data frame of its own inside the outer one. Both
  // follow what jsonlite returns for such records.
  enum class col_kind : uint8_t { all_null, integer, real, lgl, str, list, frame };

  // The type of the scalars a column has held so far, apart from null.
  enum class scalar_class : uint8_t { none, number, lgl, str };

  struct df_builder;

  struct df_col {
    std::string key;
    bool key_is_raw = false;
    bool use_cache = true;
    // Set once a column turns out to be a list column in a way that what was
    // read cannot be converted to: it is one from then on, and from the start
    // in the second pass over the records.
    bool force_list = false;
    uint32_t cache_probes = 0;
    uint32_t cache_hits = 0;
    col_kind k = col_kind::all_null;
    scalar_class scalars = scalar_class::none;
    std::vector<int> ints;
    std::vector<double> reals;
    size_t str_slot = static_cast<size_t>(-1);
    SEXP str_vec = R_NilValue;
    R_xlen_t str_cap = 0;
    size_t list_slot = static_cast<size_t>(-1);
    SEXP list_vec = R_NilValue;
    R_xlen_t list_cap = 0;
    df_builder* sub = nullptr;  // owned by the builder this column belongs to
    R_xlen_t last_row = -1;
    // The rows of a column of doubles that hold an integer read as text
    // (bigint_as_char); the column becomes a character vector.
    big_list bigs;
  };

  struct df_builder {
    std::vector<df_col> cols;
    std::unordered_map<std::string_view, size_t> key_map;
    SEXP str_holders = R_NilValue;
    PROTECT_INDEX str_idx{};
    R_xlen_t str_holders_cap = 0;
    size_t next_str_slot = 0;
    static constexpr size_t kInitialRows = 16;

    // Nested frames. Only the outermost builder owns a place on R's
    // protection stack: a nested one keeps its vectors alive through a slot
    // of its parent's holder list, so that the number of protected values
    // does not grow with the number of columns.
    df_builder* parent = nullptr;
    df_builder* root;
    size_t parent_slot = 0;
    std::vector<std::unique_ptr<df_builder>> children;
    bool needs_restart = false;  // on the outermost builder only

    df_builder() : root(this) {
      str_holders_cap = 16;
      PROTECT_WITH_INDEX(str_holders = Rf_allocVector(VECSXP, str_holders_cap), &str_idx);
    }

    explicit df_builder(df_builder* up) : parent(up), root(up->root) {
      parent_slot = up->new_slot();
      str_holders_cap = 16;
      str_holders = Rf_allocVector(VECSXP, str_holders_cap);
      SET_VECTOR_ELT(up->str_holders, static_cast<R_xlen_t>(parent_slot), str_holders);
    }

    df_builder(const df_builder&) = delete;
    df_builder& operator=(const df_builder&) = delete;

    ~df_builder() { if (!parent) UNPROTECT(1); }

    // The old holder list stays protected until the new one has replaced it.
    void set_holders(SEXP h) {
      str_holders = h;
      if (parent) SET_VECTOR_ELT(parent->str_holders, static_cast<R_xlen_t>(parent_slot), h);
      else REPROTECT(h, str_idx);
    }

    size_t new_slot() {
      const size_t slot = next_str_slot++;
      if (static_cast<R_xlen_t>(slot) >= str_holders_cap) {
        str_holders_cap *= 2;
        set_holders(Rf_xlengthgets(str_holders, str_holders_cap));
      }
      return slot;
    }

    df_builder* add_child() {
      children.push_back(std::make_unique<df_builder>(this));
      return children.back().get();
    }

    size_t add_column(std::string_view key, bool is_raw) {
      const size_t idx = cols.size();
      // Preserve key_map string_view stability when cols reallocates by
      // rebuilding key_map only when cols capacity grows (rare: ~log2(ncol)).
      const bool will_realloc = (cols.size() == cols.capacity());
      cols.emplace_back();
      df_col& c = cols.back();
      c.key.assign(key.data(), key.size());
      c.key_is_raw = is_raw;
      if (will_realloc) {
        key_map.clear();
        key_map.reserve(cols.capacity() * 2);
        for (size_t j = 0; j < cols.size(); ++j) {
          key_map.emplace(std::string_view(cols[j].key), j);
        }
      } else {
        key_map.emplace(std::string_view(c.key), idx);
      }
      return idx;
    }

    void ensure_str_slot(df_col& c, R_xlen_t need) {
      if (c.str_vec == R_NilValue) {
        if (c.str_slot == static_cast<size_t>(-1)) c.str_slot = new_slot();
        const R_xlen_t cap = std::max<R_xlen_t>(need, kInitialRows);
        c.str_vec = Rf_allocVector(STRSXP, cap);
        SET_VECTOR_ELT(str_holders, static_cast<R_xlen_t>(c.str_slot), c.str_vec);
        c.str_cap = cap;
        return;
      }
      if (need > c.str_cap) {
        R_xlen_t next = c.str_cap * 2;
        while (next < need) next *= 2;
        resize_strings(c, next);
      }
    }

    void resize_strings(df_col& c, R_xlen_t capacity) {
      c.str_vec = Rf_xlengthgets(c.str_vec, capacity);
      SET_VECTOR_ELT(str_holders, static_cast<R_xlen_t>(c.str_slot), c.str_vec);
      c.str_cap = capacity;
    }

    void ensure_list(df_col& c, R_xlen_t need) {
      if (c.list_vec == R_NilValue) {
        if (c.list_slot == static_cast<size_t>(-1)) c.list_slot = new_slot();
        const R_xlen_t cap = std::max<R_xlen_t>(need, kInitialRows);
        c.list_vec = Rf_allocVector(VECSXP, cap);
        SET_VECTOR_ELT(str_holders, static_cast<R_xlen_t>(c.list_slot), c.list_vec);
        c.list_cap = cap;
        return;
      }
      if (need > c.list_cap) {
        R_xlen_t next = c.list_cap * 2;
        while (next < need) next *= 2;
        resize_list(c, next);
      }
    }

    // New elements of a list are NULL, which is what a record without the
    // field gets.
    void resize_list(df_col& c, R_xlen_t capacity) {
      c.list_vec = Rf_xlengthgets(c.list_vec, capacity);
      SET_VECTOR_ELT(str_holders, static_cast<R_xlen_t>(c.list_slot), c.list_vec);
      c.list_cap = capacity;
    }

    // Only preallocate columns present in the first record. A short first
    // record (even {}) can be followed by thousands of new fields. Share a
    // 32 MiB budget across the initial columns and grow on demand thereafter.
    void reserve_rows(size_t hint) {
      if (cols.empty()) return;
      constexpr size_t budget = 32u * 1024u * 1024u;
      hint = std::min(hint, budget / sizeof(double) / cols.size());
      if (hint <= kInitialRows) return;
      for (df_col& c : cols) {
        if (c.k == col_kind::integer || c.k == col_kind::lgl) {
          if (c.ints.capacity() < hint) c.ints.reserve(hint);
        } else if (c.k == col_kind::real) {
          if (c.reals.capacity() < hint) c.reals.reserve(hint);
        } else if (c.k == col_kind::str) {
          if (c.str_cap < static_cast<R_xlen_t>(hint)) resize_strings(c, static_cast<R_xlen_t>(hint));
        } else if (c.k == col_kind::list) {
          if (c.list_cap < static_cast<R_xlen_t>(hint)) resize_list(c, static_cast<R_xlen_t>(hint));
        }
      }
    }

    GLZ_ALWAYS_INLINE void write_int(df_col& c, R_xlen_t row, int val) {
      if (c.last_row + 1 == row) [[likely]] {
        c.ints.push_back(val);
        c.last_row = row;
      } else if (c.last_row == row) {
        c.ints[static_cast<size_t>(row)] = val;
      } else {
        c.ints.resize(static_cast<size_t>(row), NA_INTEGER);
        c.ints.push_back(val);
        c.last_row = row;
      }
    }

    GLZ_ALWAYS_INLINE void write_lgl(df_col& c, R_xlen_t row, int val) {
      if (c.last_row + 1 == row) [[likely]] {
        c.ints.push_back(val);
        c.last_row = row;
      } else if (c.last_row == row) {
        c.ints[static_cast<size_t>(row)] = val;
      } else {
        c.ints.resize(static_cast<size_t>(row), NA_LOGICAL);
        c.ints.push_back(val);
        c.last_row = row;
      }
    }

    GLZ_ALWAYS_INLINE void write_real(df_col& c, R_xlen_t row, double val) {
      if (c.last_row + 1 == row) [[likely]] {
        c.reals.push_back(val);
        c.last_row = row;
      } else if (c.last_row == row) {
        // A repeated key: its earlier value may have been read as text.
        if (!c.bigs.empty() && c.bigs.back().first == row) c.bigs.pop_back();
        c.reals[static_cast<size_t>(row)] = val;
      } else {
        c.reals.resize(static_cast<size_t>(row), NA_REAL);
        c.reals.push_back(val);
        c.last_row = row;
      }
    }

    GLZ_ALWAYS_INLINE void write_str(df_col& c, R_xlen_t row, SEXP s) {
      if (c.str_slot == static_cast<size_t>(-1) || row >= c.str_cap) [[unlikely]] {
        // `s` may be a new CHARSXP that nothing else references yet.
        PROTECT(s);
        ensure_str_slot(c, row + 1);
        UNPROTECT(1);
      }
      if (c.last_row + 1 < row) [[unlikely]] {
        for (R_xlen_t k = c.last_row + 1; k < row; ++k)
          SET_STRING_ELT(c.str_vec, k, NA_STRING);
      }
      SET_STRING_ELT(c.str_vec, row, s);
      c.last_row = row;
    }

    // `v` is the value a field was parsed to; nothing else refers to it yet.
    GLZ_ALWAYS_INLINE void write_list(df_col& c, R_xlen_t row, SEXP v) {
      if (row >= c.list_cap) [[unlikely]] {
        PROTECT(v);
        ensure_list(c, row + 1);
        UNPROTECT(1);
      }
      SET_VECTOR_ELT(c.list_vec, row, v);
      c.last_row = row;
    }

    // A column of doubles no longer knows which of its numbers were written
    // as integers, and in a list each number keeps its own type: the records
    // are read a second time, with this column as a list from the start.
    void reals_to_list(df_col& c) {
      std::vector<double>().swap(c.reals);
      c.bigs.clear();
      c.scalars = scalar_class::number;
      c.force_list = true;
      c.k = col_kind::list;
      root->needs_restart = true;
    }

    // Turns a column of integers, booleans or strings into a list column,
    // when a record holds an array or an object in that field: each value
    // read so far becomes a vector of length one, and a null or missing field
    // becomes NULL. JSON has no NA, so an NA in the column can only stand for
    // one of those.
    void scalars_to_list(df_col& c) {
      const R_xlen_t n = c.last_row + 1;
      ensure_list(c, std::max<R_xlen_t>(n, 1));
      SEXP out = c.list_vec;
      switch (c.k) {
        case col_kind::integer:
          c.scalars = scalar_class::number;
          for (R_xlen_t i = 0; i < n; ++i) {
            const int x = c.ints[static_cast<size_t>(i)];
            if (x != NA_INTEGER) SET_VECTOR_ELT(out, i, Rf_ScalarInteger(x));
          }
          break;
        case col_kind::lgl:
          c.scalars = scalar_class::lgl;
          for (R_xlen_t i = 0; i < n; ++i) {
            const int x = c.ints[static_cast<size_t>(i)];
            if (x != NA_LOGICAL) SET_VECTOR_ELT(out, i, Rf_ScalarLogical(x));
          }
          break;
        case col_kind::str:
          c.scalars = scalar_class::str;
          for (R_xlen_t i = 0; i < n; ++i) {
            SEXP x = STRING_ELT(c.str_vec, i);
            if (x != NA_STRING) SET_VECTOR_ELT(out, i, Rf_ScalarString(x));
          }
          SET_VECTOR_ELT(str_holders, static_cast<R_xlen_t>(c.str_slot), R_NilValue);
          c.str_vec = R_NilValue;
          c.str_cap = 0;
          break;
        default:
          break;
      }
      std::vector<int>().swap(c.ints);
      c.k = col_kind::list;
    }

    // A column of objects that also holds a scalar or an array is a list
    // column in jsonlite, and so is one whose objects cannot form a data
    // frame. The objects read so far are already spread over the columns of
    // the nested frame, so the records are read a second time.
    void frame_to_list(df_col& c) {
      df_builder* const sub = c.sub;
      SET_VECTOR_ELT(str_holders, static_cast<R_xlen_t>(sub->parent_slot), R_NilValue);
      c.sub = nullptr;
      // Nothing refers to the nested builder any more: free its columns now,
      // not when the outermost builder goes.
      const auto owner = std::find_if(children.begin(), children.end(),
                                      [sub](const std::unique_ptr<df_builder>& p) { return p.get() == sub; });
      if (owner != children.end()) children.erase(owner);
      c.force_list = true;
      c.k = col_kind::list;
      root->needs_restart = true;
    }

    // Empties every column for the second pass. A column that had to become
    // a list starts as one; the others find their type again.
    void restart() {
      needs_restart = false;
      for (df_col& c : cols) {
        c.ints.clear();
        c.reals.clear();
        c.bigs.clear();
        c.last_row = -1;
        c.scalars = scalar_class::none;
        for (R_xlen_t i = 0; i < c.list_cap; ++i) SET_VECTOR_ELT(c.list_vec, i, R_NilValue);
        if (c.force_list) {
          c.k = col_kind::list;
        } else {
          c.k = col_kind::all_null;
          if (c.sub) c.sub->restart();
        }
      }
    }

    void promote_int_to_real(df_col& c, R_xlen_t row, double val) {
      c.k = col_kind::real;
      c.reals.reserve(std::max(c.ints.size() * 2, c.ints.capacity()));
      for (int x : c.ints) {
        c.reals.push_back(x == NA_INTEGER ? NA_REAL : static_cast<double>(x));
      }
      c.ints.clear();
      c.ints.shrink_to_fit();
      write_real(c, row, val);
    }

    // `row_names`: a "_row" field of scalars becomes the row names, as in
    // jsonlite (see row_field_names()).
    SEXP finalize(R_xlen_t nrows, charsxp_cache& cache, bool row_names) {
      const size_t ncol = cols.size();
      SEXP out = PROTECT(Rf_allocVector(VECSXP, static_cast<R_xlen_t>(ncol)));
      SEXP names = PROTECT(Rf_allocVector(STRSXP, static_cast<R_xlen_t>(ncol)));
      R_xlen_t row_col = -1;
      for (size_t j = 0; j < ncol; ++j) {
        df_col& c = cols[j];
        if (row_names && c.key.size() == 4 && std::memcmp(c.key.data(), "_row", 4) == 0 &&
            c.k != col_kind::list && c.k != col_kind::frame) [[unlikely]] {
          row_col = static_cast<R_xlen_t>(j);
        }
        SET_STRING_ELT(names, static_cast<R_xlen_t>(j),
                       cache.intern(c.key.data(), c.key.size()));
        SEXP vec = R_NilValue;
        switch (c.k) {
          case col_kind::integer: {
            vec = Rf_allocVector(INTSXP, nrows);
            int* dst = INTEGER(vec);
            const size_t have = c.ints.size();
            if (have) std::memcpy(dst, c.ints.data(), have * sizeof(int));
            for (R_xlen_t k = static_cast<R_xlen_t>(have); k < nrows; ++k) dst[k] = NA_INTEGER;
            break;
          }
          case col_kind::real: {
            vec = Rf_allocVector(REALSXP, nrows);
            double* dst = REAL(vec);
            const size_t have = c.reals.size();
            if (have) std::memcpy(dst, c.reals.data(), have * sizeof(double));
            for (R_xlen_t k = static_cast<R_xlen_t>(have); k < nrows; ++k) dst[k] = NA_REAL;
            if (!c.bigs.empty()) [[unlikely]] vec = bigs_to_strings(vec, c.bigs);
            break;
          }
          case col_kind::lgl: {
            vec = Rf_allocVector(LGLSXP, nrows);
            int* dst = LOGICAL(vec);
            const size_t have = c.ints.size();
            if (have) std::memcpy(dst, c.ints.data(), have * sizeof(int));
            for (R_xlen_t k = static_cast<R_xlen_t>(have); k < nrows; ++k) dst[k] = NA_LOGICAL;
            break;
          }
          case col_kind::all_null: {
            vec = Rf_allocVector(LGLSXP, nrows);
            int* dst = LOGICAL(vec);
            for (R_xlen_t k = 0; k < nrows; ++k) dst[k] = NA_LOGICAL;
            break;
          }
          case col_kind::str: {
            if (c.last_row + 1 < nrows) {
              ensure_str_slot(c, nrows);
              for (R_xlen_t k = c.last_row + 1; k < nrows; ++k)
                SET_STRING_ELT(c.str_vec, k, NA_STRING);
            }
            if (c.str_cap == nrows) {
              vec = c.str_vec;
            } else {
              vec = Rf_xlengthgets(c.str_vec, nrows);
            }
            break;
          }
          case col_kind::list: {
            if (c.list_vec == R_NilValue) ensure_list(c, nrows);
            if (c.list_cap != nrows) resize_list(c, nrows);
            fill_empty_lists(c.list_vec);
            vec = c.list_vec;
            break;
          }
          case col_kind::frame: {
            vec = c.sub->finalize(nrows, cache, row_names);
            break;
          }
        }
        SET_VECTOR_ELT(out, static_cast<R_xlen_t>(j), vec);
        if (c.k == col_kind::list) {
          // The column now belongs to the data frame alone.
          SET_VECTOR_ELT(str_holders, static_cast<R_xlen_t>(c.list_slot), R_NilValue);
          c.list_vec = R_NilValue;
          c.list_cap = 0;
        }
      }
      if (row_col >= 0) [[unlikely]] return finalize_with_row_names(out, names, row_col, nrows);
      Rf_setAttrib(out, R_NamesSymbol, names);
      SEXP rn = PROTECT(Rf_allocVector(INTSXP, 2));
      INTEGER(rn)[0] = NA_INTEGER;
      INTEGER(rn)[1] = -static_cast<int>(nrows);
      Rf_setAttrib(out, R_RowNamesSymbol, rn);
      SEXP cls = PROTECT(Rf_mkString("data.frame"));
      Rf_setAttrib(out, R_ClassSymbol, cls);
      UNPROTECT(4);
      return out;
    }

    // The data frame of the columns `cols` (protected, as are their `names`,
    // which the caller protected last) without column `row_col`, whose
    // values become the row names. Unprotects the two.
    static GLZ_NO_INLINE SEXP finalize_with_row_names(SEXP cols, SEXP names, R_xlen_t row_col,
                                                      R_xlen_t nrows) {
      const R_xlen_t ncol = XLENGTH(cols);
      SEXP out = PROTECT(Rf_allocVector(VECSXP, ncol - 1));
      SEXP kept = PROTECT(Rf_allocVector(STRSXP, ncol - 1));
      for (R_xlen_t j = 0, k = 0; j < ncol; ++j) {
        if (j == row_col) continue;
        SET_VECTOR_ELT(out, k, VECTOR_ELT(cols, j));
        SET_STRING_ELT(kept, k, STRING_ELT(names, j));
        ++k;
      }
      Rf_setAttrib(out, R_NamesSymbol, kept);
      SEXP rn = PROTECT(row_field_names(VECTOR_ELT(cols, row_col), nrows));
      // R stores the row names 1, ..., n in their compact form.
      Rf_setAttrib(out, R_RowNamesSymbol, rn);
      SEXP cls = PROTECT(Rf_mkString("data.frame"));
      Rf_setAttrib(out, R_ClassSymbol, cls);
      UNPROTECT(6);
      return out;
    }
  };

  // The row parser out of line: for the rows of nested frames, which
  // recurse, and for callers outside the main loop of parse_df_rows(). The
  // row parser is large, and each further inlined copy of it left the
  // compiler less room to inline elsewhere: with four copies, reading a plain
  // array of numbers took a tenth longer.
  GLZ_NO_INLINE bool parse_df_nested(df_builder& sub, R_xlen_t row, unsigned rec_depth) {
    return parse_df_row(sub, row, rec_depth);
  }

  // Under bigint_as_char: the number [start, it_) just written to row `row`
  // of the column of doubles `c` as `dv`.
  GLZ_NO_INLINE void note_big(df_col& c, R_xlen_t row, const char* start, double dv) {
    if (bigint_text(start, it_, dv)) {
      c.bigs.emplace_back(row, std::string_view(start, static_cast<size_t>(it_ - start)));
    }
  }

  // A value for a list column or for a column of objects. Returns false when
  // the records cannot form a data frame.
  GLZ_NO_INLINE bool parse_df_other(df_builder& df, df_col& c, R_xlen_t row,
                                    unsigned rec_depth) {
    const char vc = *it_;
    if (c.k == col_kind::frame) {
      // A key that repeats within one record replaces the earlier value. A
      // nested frame cannot take an object back, so such a column is read as
      // a list as well.
      if (c.last_row != row) {
        if (vc == '{') {
          const char* const start = it_;
          if (parse_df_nested(*c.sub, row, rec_depth + 1)) {
            c.last_row = row;
            return true;
          }
          // These objects cannot form a data frame (or one of them is not
          // valid JSON, which reading it as a value reports).
          it_ = start;
        } else if (vc == 'n') {
          if (end_ - it_ < 4 || std::memcmp(it_, "null", 4) != 0) return false;
          it_ += 4;
          return true;
        }
      }
      df.frame_to_list(c);
    }
    scalar_class cls = scalar_class::none;
    switch (vc) {
      case 'n':
        if (end_ - it_ < 4 || std::memcmp(it_, "null", 4) != 0) return false;
        it_ += 4;
        // Only a repeated key has something to replace: the element is NULL
        // until a value is written.
        if (c.last_row == row) df.write_list(c, row, R_NilValue);
        return true;
      case '"': cls = scalar_class::str; break;
      case 't': case 'f': cls = scalar_class::lgl; break;
      case '[': case '{': break;
      default:
        if (vc == '-' || (vc >= '0' && vc <= '9')) { cls = scalar_class::number; break; }
        return false;
    }
    if (cls != scalar_class::none) {
      // Scalars of different types in one field keep the records a list, as
      // they do in a column of scalars.
      if (c.scalars == scalar_class::none) c.scalars = cls;
      else if (c.scalars != cls) return false;
    }
    SEXP v = parse_value(rec_depth + 1);
    df.write_list(c, row, v);
    return true;
  }

  // An array or an object for a column that held only scalars or nulls.
  GLZ_NO_INLINE bool parse_df_container(df_builder& df, df_col& c, R_xlen_t row,
                                        unsigned rec_depth) {
    if (c.k == col_kind::all_null) {
      c.last_row = -1;
      if (*it_ == '{' && nested_frame_) {
        if (!c.sub) c.sub = df.add_child();
        c.k = col_kind::frame;
      } else {
        c.k = col_kind::list;
      }
    } else if (c.k == col_kind::real) {
      df.reals_to_list(c);
    } else {
      df.scalars_to_list(c);
    }
    return parse_df_other(df, c, row, rec_depth);
  }

  // Parses one JSON object `{...}` directly into row `row` of `df`. The
  // object is `rec_depth` levels below the top of the document. Returns false
  // to trigger bailout/rewind to generic list (on fields that mix scalar
  // types, or syntax issues).
  GLZ_ALWAYS_INLINE bool parse_df_row(df_builder& df, R_xlen_t row, unsigned rec_depth) {
    const bool allow_fields = rec_depth + 1 <= 1000;
    if (it_ >= end_ || *it_ != '{') return false;
    ++it_;
    if (it_ >= end_) return false;
    if (*it_ != '"') {
      skip_ws();
      if (it_ >= end_) return false;
      if (*it_ == '}') {
        ++it_;
        return true;
      }
    }
    if (!allow_fields) return false;

    size_t pos = 0;
    for (;;) {
      if (it_ >= end_ || *it_ != '"') {
        skip_ws();
        if (it_ >= end_ || *it_ != '"') return false;
      }

      // Fast path: match expected key at `pos` directly in the raw JSON buffer
      // without unescaping or hashing!
      size_t col_idx;
      const size_t ncols = df.cols.size();
      if (pos < ncols && df.cols[pos].key_is_raw) [[likely]] {
        const std::string& exp = df.cols[pos].key;
        const size_t klen = exp.size();
        if (static_cast<size_t>(end_ - it_) > klen + 2 &&
            it_[1 + klen] == '"' &&
            std::memcmp(it_ + 1, exp.data(), klen) == 0) [[likely]] {
          it_ += klen + 2;
          col_idx = pos;
        } else {
          std::string_view ksv;
          bool raw;
          parse_string(ksv, raw);
          auto it = df.key_map.find(ksv);
          if (it != df.key_map.end()) col_idx = it->second;
          else col_idx = df.add_column(ksv, raw);
        }
      } else {
        std::string_view ksv;
        bool raw;
        parse_string(ksv, raw);
        auto it = df.key_map.find(ksv);
        if (it != df.key_map.end()) col_idx = it->second;
        else col_idx = df.add_column(ksv, raw);
      }
      ++pos;

      // Skip ':' (typically immediately after closing quote in compact JSON).
      if (it_ < end_ && *it_ == ':') [[likely]] {
        ++it_;
      } else {
        skip_ws();
        if (it_ >= end_ || *it_ != ':') return false;
        ++it_;
      }
      if (it_ >= end_) return false;
      char vc = *it_;
      if (glz::whitespace_table[static_cast<uint8_t>(vc)]) [[unlikely]] {
        skip_ws();
        if (it_ >= end_) return false;
        vc = *it_;
      }

      df_col& c = df.cols[col_idx];

      if (c.k >= col_kind::list) {
        if (!parse_df_other(df, c, row, rec_depth)) return false;
      } else if (vc == 'n') {
        if (end_ - it_ < 4 || std::memcmp(it_, "null", 4) != 0) return false;
        it_ += 4;
        switch (c.k) {
          case col_kind::all_null: c.last_row = row; break;
          case col_kind::integer:  df.write_int(c, row, NA_INTEGER); break;
          case col_kind::real:     df.write_real(c, row, NA_REAL); break;
          case col_kind::lgl:      df.write_lgl(c, row, NA_LOGICAL); break;
          case col_kind::str:      df.write_str(c, row, NA_STRING); break;
          default: break;
        }
      } else if (vc == '"') {
        std::string_view sv;
        bool raw;
        parse_string(sv, raw);
        auto intern_for_col = [&](df_col& col) -> SEXP {
          if (!col.use_cache) return charsxp_cache::mkchar_direct(sv.data(), sv.size());
          bool hit = false;
          SEXP s = cache_.intern_tracked(sv.data(), sv.size(), hit);
          if (hit) [[likely]] {
            ++col.cache_hits;
          } else if (++col.cache_probes == 64 && col.cache_hits < 4) {
            col.use_cache = false;
          }
          return s;
        };
        if (c.k == col_kind::str) [[likely]] {
          df.write_str(c, row, intern_for_col(c));
        } else if (c.k == col_kind::all_null) {
          c.k = col_kind::str;
          c.last_row = -1;
          df.write_str(c, row, intern_for_col(c));
        } else {
          return false;
        }
      } else if (vc == '-' || (vc >= '0' && vc <= '9')) {
        const char* const start = it_;
        if (c.k == col_kind::real) [[likely]] {
          double dv = 0.0;
          if (!parse_double_fast(dv)) return false;
          df.write_real(c, row, dv);
          if (bigint_) [[unlikely]] note_big(c, row, start, dv);
        } else if (c.k == col_kind::integer) {
          int iv = 0;
          const num_status st = try_parse_int(iv);
          if (st == num_status::integer) [[likely]] {
            df.write_int(c, row, iv);
          } else if (st == num_status::real) {
            double dv = 0.0;
            const num_status st2 = parse_number(iv, dv);
            if (st2 == num_status::integer) {
              df.write_int(c, row, iv);
            } else if (st2 == num_status::real) {
              df.promote_int_to_real(c, row, dv);
              if (bigint_) [[unlikely]] note_big(c, row, start, dv);
            } else {
              return false;
            }
          } else {
            return false;
          }
        } else if (c.k == col_kind::all_null) {
          int iv = 0;
          double dv = 0.0;
          const num_status st = parse_number(iv, dv);
          if (st == num_status::integer) {
            c.k = col_kind::integer;
            c.last_row = -1;
            c.ints.reserve(df_builder::kInitialRows);
            df.write_int(c, row, iv);
          } else if (st == num_status::real) {
            c.k = col_kind::real;
            c.last_row = -1;
            c.reals.reserve(df_builder::kInitialRows);
            df.write_real(c, row, dv);
            if (bigint_) [[unlikely]] note_big(c, row, start, dv);
          } else {
            return false;
          }
        } else {
          return false;
        }
      } else if (vc == 't' || vc == 'f') {
        int bv;
        if (vc == 't') {
          if (end_ - it_ < 4 || std::memcmp(it_, "true", 4) != 0) return false;
          it_ += 4;
          bv = 1;
        } else {
          if (end_ - it_ < 5 || std::memcmp(it_, "false", 5) != 0) return false;
          it_ += 5;
          bv = 0;
        }
        if (c.k == col_kind::lgl) [[likely]] {
          df.write_lgl(c, row, bv);
        } else if (c.k == col_kind::all_null) {
          c.k = col_kind::lgl;
          c.last_row = -1;
          c.ints.reserve(df_builder::kInitialRows);
          df.write_lgl(c, row, bv);
        } else {
          return false;
        }
      } else if (vc == '[' || vc == '{') {
        if (!parse_df_container(df, c, row, rec_depth)) return false;
      } else {
        return false;
      }

      if (it_ < end_ && *it_ == ',') [[likely]] { ++it_; continue; }
      if (it_ < end_ && *it_ == '}') { ++it_; return true; }
      skip_ws();
      if (it_ >= end_) return false;
      if (*it_ == ',') { ++it_; continue; }
      if (*it_ == '}') { ++it_; return true; }
      return false;
    }
  }

  // `again` is set when the records were read twice.
  SEXP parse_data_frame(const char* array_start, unsigned depth, bool& again) {
    const unsigned rec_depth = depth + 1;
    if (rec_depth > 1000) return R_NilValue;
    df_builder df;
    const df_attempt attempt(df_active_);
    const frame_scope scope(*this);
    const char* const row0_start = it_;
    // One pass, unless a column of objects or of doubles turns out to be a
    // list column: then the records are read once more with it as a list.
    for (int pass = 0;; ++pass) {
      it_ = row0_start;
      const R_xlen_t nrows = parse_df_rows(df, array_start, depth, rec_depth);
      if (nrows == 0) return R_NilValue;
      if (!df.needs_restart) return df.finalize(nrows, cache_, row_names_);
      if (pass == 1) return R_NilValue;
      again = true;
      df.restart();
    }
  }

  // The records of one array, from the first '{' to past the closing ']'.
  // Returns the number of records, or 0 when they cannot form a data frame.
  // A function of its own on purpose: inlined into the loop over the passes,
  // this loop read a plain data frame a tenth more slowly.
  GLZ_NO_INLINE R_xlen_t parse_df_rows(df_builder& df, const char* array_start,
                                           unsigned depth, unsigned rec_depth) {
    R_xlen_t nrows = 0;

    // Parse row 0 and use its byte length to pre-size columns for top-level DFs.
    const char* const row0_start = it_;
    if (!parse_df_nested(df, 0, rec_depth)) return 0;
    nrows = 1;

    if (depth == 0) {
      const size_t row0_len = static_cast<size_t>(it_ - row0_start);
      const size_t total_rem = static_cast<size_t>(end_ - array_start);
      if (total_rem > 4096 && row0_len >= 2) {
        size_t est = total_rem / row0_len;
        est += est / 8 + 16;
        if (est > 262144u) est = 262144u;
        if (est > 16) df.reserve_rows(est);
      }
    }

    for (;;) {
      if (it_ < end_ && *it_ == ',') [[likely]] {
        ++it_;
      } else if (it_ < end_ && *it_ == ']') {
        ++it_;
        break;
      } else {
        skip_ws();
        if (it_ >= end_) return 0;
        if (*it_ == ']') { ++it_; break; }
        if (*it_ != ',') return 0;
        ++it_;
        skip_ws();
      }
      if (it_ < end_ && *it_ != '{') skip_ws();
      if (nrows >= INT_MAX) return 0;
      if (!parse_df_row(df, nrows, rec_depth)) return 0;
      ++nrows;
      tick();
    }

    return nrows;
  }

  template <class RecVec>
  SEXP parse_ndjson_frame(const RecVec& recs) {
    if (recs.size() > static_cast<size_t>(INT_MAX)) return R_NilValue;
    df_builder df;
    const df_attempt attempt(df_active_);
    const frame_scope scope(*this);
    const R_xlen_t nrows = static_cast<R_xlen_t>(recs.size());
    // A second pass for the same reason as in parse_data_frame().
    for (int pass = 0;; ++pass) {
      for (R_xlen_t r = 0; r < nrows; ++r) {
        it_ = recs[static_cast<size_t>(r)].ptr;
        end_ = it_ + recs[static_cast<size_t>(r)].len;
        try {
          // A record is at depth 1, as it is when the records are read as
          // values: the nesting limit must not depend on the result's form.
          if (!parse_df_nested(df, r, 1)) return R_NilValue;
          if (r == 0) df.reserve_rows(recs.size());
        } catch (const glazelite::interrupted&) {
          throw;
        } catch (const std::runtime_error& e) {
          if (std::strstr(e.what(), "\\u0000") || std::strstr(e.what(), "too long"))
            throw;
          return R_NilValue;
        }
        skip_ws();
        if (it_ != end_) return R_NilValue;
        tick();
      }
      if (!df.needs_restart) return df.finalize(nrows, cache_, row_names_);
      if (pass == 1) return R_NilValue;
      df.restart();
    }
  }

  template <class RecVec>
  SEXP parse_ndjson_atomic(const RecVec& recs) {
    // Join into a synthetic JSON array only if small, or parse record-by-record.
    enum class mode : uint8_t { all_null, integer, real, lgl, str };
    mode m = mode::all_null;
    const size_t n = recs.size();
    std::vector<int> ints;
    std::vector<double> reals;
    protected_str_vec strs;

    for (size_t i = 0; i < n; ++i) {
      it_ = recs[i].ptr;
      end_ = it_ + recs[i].len;
      const char c = *it_;
      if (c == 'n') {
        if (end_ - it_ < 4 || std::memcmp(it_, "null", 4) != 0) return R_NilValue;
        it_ += 4;
        if (m == mode::integer) ints.push_back(NA_INTEGER);
        else if (m == mode::real) reals.push_back(NA_REAL);
        else if (m == mode::lgl) ints.push_back(NA_LOGICAL);
        else if (m == mode::str) strs.set(static_cast<R_xlen_t>(i), NA_STRING);
      } else if (c == '-' || (c >= '0' && c <= '9')) {
        if (m == mode::real) {
          double dv = 0.0;
          if (!parse_double_fast(dv)) return R_NilValue;
          reals.push_back(dv);
        } else if (m == mode::integer || m == mode::all_null) {
          int iv = 0;
          double dv = 0.0;
          const num_status st = parse_number(iv, dv);
          if (st == num_status::err) return R_NilValue;
          if (st == num_status::integer) {
            if (m == mode::all_null) {
              m = mode::integer;
              ints.reserve(n);
              ints.assign(i, NA_INTEGER);
            }
            ints.push_back(iv);
          } else {
            if (m == mode::all_null) {
              reals.reserve(n);
              reals.assign(i, NA_REAL);
            } else {
              reals.reserve(n);
              for (int x : ints) reals.push_back(x == NA_INTEGER ? NA_REAL : static_cast<double>(x));
              ints.clear();
            }
            m = mode::real;
            reals.push_back(dv);
          }
        } else {
          return R_NilValue;
        }
      } else if (c == 't' || c == 'f') {
        int bv;
        if (c == 't') {
          if (end_ - it_ < 4 || std::memcmp(it_, "true", 4) != 0) return R_NilValue;
          it_ += 4; bv = 1;
        } else {
          if (end_ - it_ < 5 || std::memcmp(it_, "false", 5) != 0) return R_NilValue;
          it_ += 5; bv = 0;
        }
        if (m == mode::all_null) {
          m = mode::lgl;
          ints.reserve(n);
          ints.assign(i, NA_LOGICAL);
        } else if (m != mode::lgl) return R_NilValue;
        ints.push_back(bv);
      } else if (c == '"') {
        std::string_view sv;
        bool raw;
        try {
          parse_string(sv, raw);
        } catch (const std::runtime_error& e) {
          if (std::strstr(e.what(), "\\u0000") || std::strstr(e.what(), "too long"))
            throw;
          return R_NilValue;
        }
        if (m == mode::all_null) {
          m = mode::str;
          strs.ensure(static_cast<R_xlen_t>(n));
          strs.fill_na(0, static_cast<R_xlen_t>(i));
        } else if (m != mode::str) return R_NilValue;
        strs.set(static_cast<R_xlen_t>(i), cache_.intern(sv.data(), sv.size()));
      } else {
        return R_NilValue;
      }
      skip_ws();
      if (it_ != end_) return R_NilValue;
      tick();
    }

    switch (m) {
      case mode::integer: {
        SEXP out = Rf_allocVector(INTSXP, static_cast<R_xlen_t>(n));
        std::memcpy(INTEGER(out), ints.data(), n * sizeof(int));
        return out;
      }
      case mode::real: {
        SEXP out = Rf_allocVector(REALSXP, static_cast<R_xlen_t>(n));
        std::memcpy(REAL(out), reals.data(), n * sizeof(double));
        return out;
      }
      case mode::lgl: {
        SEXP out = Rf_allocVector(LGLSXP, static_cast<R_xlen_t>(n));
        std::memcpy(LOGICAL(out), ints.data(), n * sizeof(int));
        return out;
      }
      case mode::str:
        return strs.finalize(static_cast<R_xlen_t>(n));
      default:
        return R_NilValue;
    }
  }

  // -------------------------------------------------------------------------
  // Direct Matrix & Higher-Dimensional Array Parser: [[1,2],[3,4]]
  // -------------------------------------------------------------------------
  struct flat_typed_buf {
    col_kind k = col_kind::all_null;
    size_t count = 0;
    std::vector<int> ints;
    std::vector<double> reals;
    protected_str_vec strs;
    // Under bigint_as_char, by position in the row-major order of reading.
    big_list bigs;

    // The number [start, p.it_), read as `dv`, is element `pos`.
    void note_big(const direct_parser& p, size_t pos, const char* start, double dv) {
      if (bigint_text(start, p.it_, dv)) {
        bigs.emplace_back(static_cast<R_xlen_t>(pos),
                          std::string_view(start, static_cast<size_t>(p.it_ - start)));
      }
    }

    bool push_scalar(direct_parser& p) {
      p.skip_ws();
      if (p.it_ >= p.end_) return false;
      const char c = *p.it_;
      if (c == 'n') {
        if (p.end_ - p.it_ < 4 || std::memcmp(p.it_, "null", 4) != 0) return false;
        p.it_ += 4;
        if (k == col_kind::integer) ints.push_back(NA_INTEGER);
        else if (k == col_kind::real) reals.push_back(NA_REAL);
        else if (k == col_kind::lgl) ints.push_back(NA_LOGICAL);
        else if (k == col_kind::str) strs.set(static_cast<R_xlen_t>(count), NA_STRING);
        ++count;
        return true;
      }
      if (c == '-' || (c >= '0' && c <= '9')) {
        const char* const start = p.it_;
        if (k == col_kind::real) [[likely]] {
          double dv = 0.0;
          if (!p.parse_double_fast(dv)) return false;
          if (p.bigint_) [[unlikely]] note_big(p, count, start, dv);
          reals.push_back(dv);
          ++count;
          return true;
        }
        if (k == col_kind::integer || k == col_kind::all_null) {
          int iv = 0;
          double dv = 0.0;
          const num_status st = p.parse_number(iv, dv);
          if (st == num_status::err) return false;
          if (st == num_status::integer) {
            if (k == col_kind::all_null) {
              k = col_kind::integer;
              ints.assign(count, NA_INTEGER);
            }
            ints.push_back(iv);
          } else {
            if (k == col_kind::all_null) {
              reals.assign(count, NA_REAL);
            } else {
              reals.reserve(ints.size() * 2 + 16);
              for (int x : ints) reals.push_back(x == NA_INTEGER ? NA_REAL : static_cast<double>(x));
              ints.clear();
              ints.shrink_to_fit();
            }
            k = col_kind::real;
            if (p.bigint_) [[unlikely]] note_big(p, count, start, dv);
            reals.push_back(dv);
          }
          ++count;
          return true;
        }
        return false;
      }
      if (c == 't' || c == 'f') {
        int bv;
        if (c == 't') {
          if (p.end_ - p.it_ < 4 || std::memcmp(p.it_, "true", 4) != 0) return false;
          p.it_ += 4; bv = 1;
        } else {
          if (p.end_ - p.it_ < 5 || std::memcmp(p.it_, "false", 5) != 0) return false;
          p.it_ += 5; bv = 0;
        }
        if (k == col_kind::all_null) {
          k = col_kind::lgl;
          ints.assign(count, NA_LOGICAL);
        } else if (k != col_kind::lgl) return false;
        ints.push_back(bv);
        ++count;
        return true;
      }
      if (c == '"') {
        std::string_view sv;
        bool raw;
        p.parse_string(sv, raw);
        if (k == col_kind::all_null) {
          k = col_kind::str;
          strs.fill_na(0, static_cast<R_xlen_t>(count));
        } else if (k != col_kind::str) return false;
        strs.set(static_cast<R_xlen_t>(count), p.cache_.intern(sv.data(), sv.size()));
        ++count;
        return true;
      }
      return false;
    }
  };

  SEXP parse_matrix(const char* /*array_start*/, unsigned depth) {
    if (depth + 2 > 1000) return R_NilValue;
    // Current cursor is at the first inner '['.
    // Peek inside to distinguish 2D matrix from 3D+ array and reject empty [].
    const char* const row0_open = it_;
    ++it_;  // past inner '['
    skip_ws();
    if (it_ >= end_ || *it_ == ']') return R_NilValue;
    if (*it_ == '[') {
      // 3D+ array
      it_ = row0_open;
      return parse_nd_array(depth);
    }

    // 2D matrix fast path!
    flat_typed_buf buf;
    if (depth == 0) {
      const size_t rem = static_cast<size_t>(end_ - row0_open);
      if (rem > 4096) {
        const size_t est = std::min<size_t>(rem / 16u + 16u, 2097152u);
        buf.reals.reserve(est);
      }
    }

    // Parse row 0 to learn ncol.
    size_t ncol = 0;
    for (;;) {
      if (!buf.push_scalar(*this)) return R_NilValue;
      ++ncol;
      skip_ws();
      if (it_ >= end_) return R_NilValue;
      if (*it_ == ',') { ++it_; continue; }
      if (*it_ == ']') { ++it_; break; }
      return R_NilValue;
    }
    if (ncol == 0 || ncol > static_cast<size_t>(INT_MAX)) return R_NilValue;
    size_t nrow = 1;

    // Parse rows 1..nrow-1.
    for (;;) {
      skip_ws();
      if (it_ >= end_) return R_NilValue;
      if (*it_ == ']') { ++it_; break; }
      if (*it_ != ',') return R_NilValue;
      ++it_;
      skip_ws();
      if (it_ >= end_ || *it_ != '[') return R_NilValue;
      ++it_;
      if (nrow >= static_cast<size_t>(INT_MAX)) return R_NilValue;

      // Specialized ultra-fast row loop when buf.k == real!
      if (buf.k == col_kind::real) [[likely]] {
        for (size_t c = 0; c < ncol; ++c) {
          skip_ws();
          if (it_ >= end_) return R_NilValue;
          if (*it_ == '-' || (*it_ >= '0' && *it_ <= '9')) [[likely]] {
            double dv = 0.0;
            const char* const start = it_;
            if (!parse_double_fast(dv)) return R_NilValue;
            if (bigint_) [[unlikely]] buf.note_big(*this, buf.count + c, start, dv);
            buf.reals.push_back(dv);
          } else if (*it_ == 'n') {
            if (end_ - it_ < 4 || std::memcmp(it_, "null", 4) != 0) return R_NilValue;
            it_ += 4;
            buf.reals.push_back(NA_REAL);
          } else {
            return R_NilValue;
          }
          skip_ws();
          if (it_ >= end_) return R_NilValue;
          if (c + 1 < ncol) {
            if (*it_ != ',') return R_NilValue;
            ++it_;
          } else {
            if (*it_ != ']') return R_NilValue;
            ++it_;
          }
        }
        buf.count += ncol;
      } else {
        for (size_t c = 0; c < ncol; ++c) {
          if (!buf.push_scalar(*this)) return R_NilValue;
          skip_ws();
          if (it_ >= end_) return R_NilValue;
          if (c + 1 < ncol) {
            if (*it_ != ',') return R_NilValue;
            ++it_;
          } else {
            if (*it_ != ']') return R_NilValue;
            ++it_;
          }
        }
      }
      ++nrow;
      tick();
    }

    if (buf.k == col_kind::all_null) return R_NilValue;
    if (nrow > static_cast<size_t>(R_XLEN_T_MAX) / ncol) return R_NilValue;
    const R_xlen_t total = static_cast<R_xlen_t>(nrow * ncol);

    // Transpose from row-major flat buffer into column-major R matrix using
    // 16x16 cache blocking for numeric/logical types.
    constexpr size_t B = 16;
    SEXP out = R_NilValue;
    switch (buf.k) {
      case col_kind::real: {
        out = PROTECT(Rf_allocVector(REALSXP, total));
        double* dst = REAL(out);
        const double* src = buf.reals.data();
        for (size_t r0 = 0; r0 < nrow; r0 += B) {
          const size_t r1 = std::min(r0 + B, nrow);
          for (size_t c0 = 0; c0 < ncol; c0 += B) {
            const size_t c1 = std::min(c0 + B, ncol);
            for (size_t r = r0; r < r1; ++r) {
              const double* row_p = src + r * ncol;
              for (size_t c = c0; c < c1; ++c) {
                dst[c * nrow + r] = row_p[c];
              }
            }
          }
        }
        if (!buf.bigs.empty()) [[unlikely]] {
          const R_xlen_t nr = static_cast<R_xlen_t>(nrow);
          const R_xlen_t nc = static_cast<R_xlen_t>(ncol);
          SEXP strings = bigs_to_strings(out, buf.bigs,
                                         [nr, nc](R_xlen_t i) { return (i % nc) * nr + i / nc; });
          UNPROTECT(1);
          out = PROTECT(strings);
        }
        break;
      }
      case col_kind::integer:
      case col_kind::lgl: {
        out = PROTECT(Rf_allocVector(buf.k == col_kind::integer ? INTSXP : LGLSXP, total));
        int* dst = buf.k == col_kind::integer ? INTEGER(out) : LOGICAL(out);
        const int* src = buf.ints.data();
        for (size_t r0 = 0; r0 < nrow; r0 += B) {
          const size_t r1 = std::min(r0 + B, nrow);
          for (size_t c0 = 0; c0 < ncol; c0 += B) {
            const size_t c1 = std::min(c0 + B, ncol);
            for (size_t r = r0; r < r1; ++r) {
              const int* row_p = src + r * ncol;
              for (size_t c = c0; c < c1; ++c) {
                dst[c * nrow + r] = row_p[c];
              }
            }
          }
        }
        break;
      }
      case col_kind::str: {
        out = PROTECT(Rf_allocVector(STRSXP, total));
        SEXP src = buf.strs.raw();
        for (size_t r = 0; r < nrow; ++r) {
          for (size_t c = 0; c < ncol; ++c) {
            SET_STRING_ELT(out, static_cast<R_xlen_t>(c * nrow + r),
                           STRING_ELT(src, static_cast<R_xlen_t>(r * ncol + c)));
          }
        }
        break;
      }
      default:
        return R_NilValue;
    }

    SEXP dim = PROTECT(Rf_allocVector(INTSXP, 2));
    INTEGER(dim)[0] = static_cast<int>(nrow);
    INTEGER(dim)[1] = static_cast<int>(ncol);
    Rf_setAttrib(out, R_DimSymbol, dim);
    UNPROTECT(2);
    return out;
  }

  // Recursive parser for 3D+ regular arrays (level >= 1).
  bool parse_nd_level(std::vector<size_t>& dims, unsigned depth, size_t level,
                      flat_typed_buf& buf, bool discovering) {
    if (level >= 64 || depth + level + 1 > 1000) return false;
    skip_ws();
    if (it_ >= end_ || *it_ != '[') return false;
    ++it_;
    skip_ws();
    if (it_ >= end_ || *it_ == ']') return false;

    if (discovering && level == dims.size()) {
      // Decide whether this level contains nested arrays or leaf scalars.
      if (*it_ == '[') {
        dims.push_back(0);  // placeholder, filled after loop
        size_t count = 0;
        for (;;) {
          if (!parse_nd_level(dims, depth, level + 1, buf, count == 0)) return false;
          ++count;
          skip_ws();
          if (it_ >= end_) return false;
          if (*it_ == ',') { ++it_; continue; }
          if (*it_ == ']') { ++it_; break; }
          return false;
        }
        if (count == 0 || count > static_cast<size_t>(INT_MAX)) return false;
        dims[level] = count;
        return true;
      }
      // Leaf level discovery
      size_t count = 0;
      for (;;) {
        if (!buf.push_scalar(*this)) return false;
        ++count;
        skip_ws();
        if (it_ >= end_) return false;
        if (*it_ == ',') { ++it_; continue; }
        if (*it_ == ']') { ++it_; break; }
        return false;
      }
      if (count == 0 || count > static_cast<size_t>(INT_MAX)) return false;
      dims.push_back(count);
      return true;
    }

    // Known dimension at `level`
    const size_t expected = dims[level];
    const bool is_leaf = (level + 1 == dims.size());
    if (is_leaf) {
      for (size_t i = 0; i < expected; ++i) {
        if (!buf.push_scalar(*this)) return false;
        skip_ws();
        if (it_ >= end_) return false;
        if (i + 1 < expected) {
          if (*it_ != ',') return false;
          ++it_;
        } else {
          if (*it_ != ']') return false;
          ++it_;
        }
      }
      tick();
      return true;
    }
    for (size_t i = 0; i < expected; ++i) {
      if (!parse_nd_level(dims, depth, level + 1, buf, false)) return false;
      skip_ws();
      if (it_ >= end_) return false;
      if (i + 1 < expected) {
        if (*it_ != ',') return false;
        ++it_;
      } else {
        if (*it_ != ']') return false;
        ++it_;
      }
    }
    return true;
  }

  SEXP parse_nd_array(unsigned depth) {
    std::vector<size_t> dims;
    dims.push_back(0);  // outer dimension placeholder
    flat_typed_buf buf;
    size_t outer = 0;
    for (;;) {
      if (!parse_nd_level(dims, depth, 1, buf, outer == 0)) return R_NilValue;
      ++outer;
      skip_ws();
      if (it_ >= end_) return R_NilValue;
      if (*it_ == ',') { ++it_; continue; }
      if (*it_ == ']') { ++it_; break; }
      return R_NilValue;
    }
    if (outer == 0 || outer > static_cast<size_t>(INT_MAX) || dims.size() < 2)
      return R_NilValue;
    dims[0] = outer;
    if (buf.k == col_kind::all_null) return R_NilValue;

    R_xlen_t total = 1;
    std::vector<R_xlen_t> strides(dims.size());
    for (size_t d = 0; d < dims.size(); ++d) {
      strides[d] = total;
      if (total > R_XLEN_T_MAX / static_cast<R_xlen_t>(dims[d])) return R_NilValue;
      total *= static_cast<R_xlen_t>(dims[d]);
    }
    if (static_cast<R_xlen_t>(buf.count) != total) return R_NilValue;

    // Scatter row-major flat buffer into R column-major array.
    std::vector<size_t> idx(dims.size(), 0);
    auto next_r_index = [&](R_xlen_t& r_pos) {
      for (size_t d = dims.size(); d-- > 0; ) {
        ++idx[d];
        r_pos += strides[d];
        if (idx[d] < dims[d]) return;
        r_pos -= static_cast<R_xlen_t>(dims[d]) * strides[d];
        idx[d] = 0;
      }
    };

    SEXP out = R_NilValue;
    R_xlen_t r_pos = 0;
    switch (buf.k) {
      case col_kind::real: {
        out = PROTECT(Rf_allocVector(REALSXP, total));
        double* dst = REAL(out);
        for (R_xlen_t i = 0; i < total; ++i) {
          dst[r_pos] = buf.reals[static_cast<size_t>(i)];
          if (i + 1 < total) next_r_index(r_pos);
        }
        if (!buf.bigs.empty()) [[unlikely]] {
          // Element i of the row-major order of reading, in R's column-major one.
          SEXP strings = bigs_to_strings(out, buf.bigs, [&dims, &strides](R_xlen_t i) {
            R_xlen_t at = 0;
            for (size_t d = dims.size(); d-- > 0;) {
              const R_xlen_t extent = static_cast<R_xlen_t>(dims[d]);
              at += (i % extent) * strides[d];
              i /= extent;
            }
            return at;
          });
          UNPROTECT(1);
          out = PROTECT(strings);
        }
        break;
      }
      case col_kind::integer:
      case col_kind::lgl: {
        out = PROTECT(Rf_allocVector(buf.k == col_kind::integer ? INTSXP : LGLSXP, total));
        int* dst = buf.k == col_kind::integer ? INTEGER(out) : LOGICAL(out);
        for (R_xlen_t i = 0; i < total; ++i) {
          dst[r_pos] = buf.ints[static_cast<size_t>(i)];
          if (i + 1 < total) next_r_index(r_pos);
        }
        break;
      }
      case col_kind::str: {
        out = PROTECT(Rf_allocVector(STRSXP, total));
        SEXP src = buf.strs.raw();
        for (R_xlen_t i = 0; i < total; ++i) {
          SET_STRING_ELT(out, r_pos, STRING_ELT(src, i));
          if (i + 1 < total) next_r_index(r_pos);
        }
        break;
      }
      default:
        return R_NilValue;
    }

    SEXP dim = PROTECT(Rf_allocVector(INTSXP, static_cast<R_xlen_t>(dims.size())));
    for (size_t i = 0; i < dims.size(); ++i)
      INTEGER(dim)[i] = static_cast<int>(dims[i]);
    Rf_setAttrib(out, R_DimSymbol, dim);
    UNPROTECT(2);
    return out;
  }
};

// ---------------------------------------------------------------------------
// Zero-allocation strict RFC 8259 JSON validator (for validate/minify/prettify)
// ---------------------------------------------------------------------------
class strict_validator {
 public:
  bool validate(const char* data, size_t len) noexcept {
    it_ = data;
    end_ = data + len;
    skip_ws();
    if (it_ >= end_) return false;
    if (!skip_value(0)) return false;
    skip_ws();
    return it_ == end_;
  }

 private:
  const char* it_ = nullptr;
  const char* end_ = nullptr;

  void skip_ws() noexcept {
    while (it_ < end_ && glz::whitespace_table[static_cast<uint8_t>(*it_)]) ++it_;
  }

  bool skip_string() noexcept {
    if (it_ >= end_ || *it_ != '"') return false;
    ++it_;
    const char* seg_start = it_;
    bool seg_non_ascii = false;
    while (it_ < end_) {
      const unsigned char c = static_cast<unsigned char>(*it_);
      if (c == '"') {
        if (seg_non_ascii && !glz::validate_utf8(seg_start, static_cast<size_t>(it_ - seg_start)))
          return false;
        ++it_;
        return true;
      }
      if (c == '\\') {
        if (seg_non_ascii && !glz::validate_utf8(seg_start, static_cast<size_t>(it_ - seg_start)))
          return false;
        ++it_;
        if (it_ >= end_) return false;
        const unsigned char esc = static_cast<unsigned char>(*it_);
        if (esc == 'u') {
          ++it_;
          char tmp[4];
          char* dst = tmp;
          const auto decoded = glz::handle_unicode_code_point(it_, dst, end_);
          if (decoded.written == 0) return false;
        } else {
          if (glz::char_unescape_table[esc] == 0) return false;
          ++it_;
        }
        seg_start = it_;
        seg_non_ascii = false;
        continue;
      }
      if (c < 0x20) return false;
      if (c >= 0x80) seg_non_ascii = true;
      ++it_;
    }
    return false;
  }

  bool skip_number() noexcept {
    double dummy = 0.0;
    const auto res = glz::from_chars<true>(it_, end_, dummy);
    // A number beyond the range of a double is valid JSON (see number_slow()).
    if (res.ptr > end_ ||
        (res.ec != std::errc{} && res.ec != std::errc::result_out_of_range))
      return false;
    it_ = res.ptr;
    return true;
  }

  bool skip_value(unsigned depth) noexcept {
    if (depth > 1000) return false;
    skip_ws();
    if (it_ >= end_) return false;
    switch (*it_) {
      case '"': return skip_string();
      case '{': {
        ++it_;
        skip_ws();
        if (it_ >= end_) return false;
        if (*it_ == '}') { ++it_; return true; }
        for (;;) {
          skip_ws();
          if (!skip_string()) return false;
          skip_ws();
          if (it_ >= end_ || *it_ != ':') return false;
          ++it_;
          if (!skip_value(depth + 1)) return false;
          skip_ws();
          if (it_ >= end_) return false;
          if (*it_ == ',') { ++it_; continue; }
          if (*it_ == '}') { ++it_; return true; }
          return false;
        }
      }
      case '[': {
        ++it_;
        skip_ws();
        if (it_ >= end_) return false;
        if (*it_ == ']') { ++it_; return true; }
        for (;;) {
          if (!skip_value(depth + 1)) return false;
          skip_ws();
          if (it_ >= end_) return false;
          if (*it_ == ',') { ++it_; continue; }
          if (*it_ == ']') { ++it_; return true; }
          return false;
        }
      }
      case 't':
        if (end_ - it_ < 4 || std::memcmp(it_, "true", 4) != 0) return false;
        it_ += 4;
        return true;
      case 'f':
        if (end_ - it_ < 5 || std::memcmp(it_, "false", 5) != 0) return false;
        it_ += 5;
        return true;
      case 'n':
        if (end_ - it_ < 4 || std::memcmp(it_, "null", 4) != 0) return false;
        it_ += 4;
        return true;
      case '-':
      case '0': case '1': case '2': case '3': case '4':
      case '5': case '6': case '7': case '8': case '9':
        return skip_number();
      default:
        return false;
    }
  }
};

template <class Records> bool direct_parser::all_valid(const Records& recs) {
  strict_validator v;
  for (const auto& r : recs) {
    if (!v.validate(r.ptr, r.len)) return false;
  }
  return true;
}

bool flag(SEXP x, const char* name) {
  if (TYPEOF(x) != LGLSXP || XLENGTH(x) != 1 || LOGICAL(x)[0] == NA_LOGICAL)
    throw std::runtime_error(std::string(name) + " must be TRUE or FALSE");
  return LOGICAL(x)[0] != 0;
}

std::string_view json_view(SEXP txt) {
  if (TYPEOF(txt) != STRSXP || XLENGTH(txt) != 1 || STRING_ELT(txt, 0) == NA_STRING)
    throw std::runtime_error("txt must be one JSON string");
  SEXP s = STRING_ELT(txt, 0);
  if (Rf_getCharCE(s) == CE_BYTES)
    throw std::runtime_error("strings with \"bytes\" encoding cannot be parsed as JSON");
  const char* raw = CHAR(s);
  const char* text = Rf_translateCharUTF8(s);
  const size_t len = (text == raw) ? static_cast<size_t>(Rf_length(s)) : std::strlen(text);
  return std::string_view(text, len);
}

// Whether a file starts like one compressed with gzip, bzip2, xz, lzma or
// zstd. No JSON text starts with any of these byte sequences. `b` holds the
// first `n` bytes of the file; six are enough.
bool looks_compressed(const char* b, size_t n) {
  return (n >= 2 && std::memcmp(b, "\x1f\x8b", 2) == 0) ||
         (n >= 3 && std::memcmp(b, "BZh", 3) == 0) ||
         (n >= 6 && std::memcmp(b, "\xfd" "7zXZ\0", 6) == 0) ||
         (n >= 3 && std::memcmp(b, "\x5d\0\0", 3) == 0) ||
         (n >= 4 && std::memcmp(b, "\x28\xb5\x2f\xfd", 4) == 0);
}

// `name_in_error`: whether the error for a file that cannot be opened names
// the file, as the error from an R connection does.
// `compressed`: when given, the start of the file is inspected first. For a
// compressed file it is set to true and nothing more is read, so that a large
// file is not loaded only to be read again through an R connection.
std::string read_file_bytes(SEXP path, bool name_in_error = false, bool* compressed = nullptr) {
  if (TYPEOF(path) != STRSXP || XLENGTH(path) != 1 || STRING_ELT(path, 0) == NA_STRING)
    throw std::runtime_error("path must be one string");
  const char* name = Rf_translateChar(STRING_ELT(path, 0));
  std::ifstream file(name, std::ios::binary | std::ios::ate);
  if (!file) {
    if (name_in_error) throw std::runtime_error(std::string("cannot open file '") + name + "'");
    throw std::runtime_error("cannot open JSON file");
  }
  const auto end_pos = file.tellg();
  std::string content;
  if (compressed != nullptr) {
    char head[6];
    file.seekg(0);
    file.read(head, sizeof(head));
    const size_t got = static_cast<size_t>(file.gcount());
    file.clear();  // a file shorter than six bytes sets the end-of-file state
    *compressed = looks_compressed(head, got);
    if (*compressed) return content;
  }
  if (end_pos > 0) {
    if (static_cast<unsigned long long>(end_pos) > static_cast<unsigned long long>(PTRDIFF_MAX))
      throw std::runtime_error("JSON file is too large");
    content.resize(static_cast<size_t>(end_pos));
    file.seekg(0);
    // Read in pieces: on Windows a single read of more than INT_MAX bytes
    // fails, so that a file of 2 GiB or more could not be read at all.
    constexpr size_t piece = size_t{64} * 1024 * 1024;
    for (size_t offset = 0; offset < content.size();) {
      const size_t n = std::min(piece, content.size() - offset);
      if (!file.read(content.data() + offset, static_cast<std::streamsize>(n)))
        throw std::runtime_error("cannot read JSON file");
      offset += n;
    }
  } else {
    file.clear();
    file.seekg(0);
    content.assign(std::istreambuf_iterator<char>(file),
                   std::istreambuf_iterator<char>());
  }
  return content;
}

struct pretty_opts : glz::opts {
  uint8_t indentation_width = 1;
};

SEXP json_string(const std::string& s) {
  if (s.size() > static_cast<size_t>(INT_MAX))
    throw std::runtime_error("JSON exceeds R's string-size limit");
  return Rf_ScalarString(Rf_mkCharLenCE(s.data(), static_cast<int>(s.size()), CE_UTF8));
}

// A plain NDJSON file that stream_in() reads page by page for a handler. The
// file is read in binary pieces and split into lines here, so that R creates
// no string per line and does not convert the text, and only the current
// page is held in memory.
class ndjson_pager {
 public:
  ndjson_pager(const char* name, size_t piece)
      : file_(name, std::ios::binary), piece_(piece) {}

  bool is_open() const { return file_.is_open(); }

  // Whether the file starts like a compressed one. Call before next().
  bool compressed() {
    while (buf_.size() < 6 && !eof_) fill();
    return looks_compressed(buf_.data(), std::min<size_t>(buf_.size(), 6));
  }

  // Moves the next `n` lines, with their line ends, into `page`. A line ends
  // with LF, CR LF or a lone CR, as in parse_ndjson_buffer(); the last line
  // of the file needs no line end. Returns false when no line is left. A
  // UTF-8 byte-order mark at the start of the file is skipped.
  bool next(size_t n, std::string& page) {
    if (start_) {
      while (buf_.size() < 3 && !eof_) fill();
      if (buf_.size() >= 3 && std::memcmp(buf_.data(), "\xEF\xBB\xBF", 3) == 0) pos_ = 3;
      start_ = false;
    }
    size_t lines = 0;
    // An offset and not a pointer, because fill() moves the buffer. Bytes
    // before it have been searched for line ends.
    size_t scan = pos_;
    for (;;) {
      bool need_more = false;
      while (lines < n && scan < buf_.size()) {
        const char* const base = buf_.data();
        const size_t size = buf_.size();
        const char* const nl =
            static_cast<const char*>(std::memchr(base + scan, '\n', size - scan));
        const char* const segment_end = nl ? nl : base + size;
        const char* const cr = static_cast<const char*>(
            std::memchr(base + scan, '\r', static_cast<size_t>(segment_end - (base + scan))));
        if (cr) {
          const size_t at = static_cast<size_t>(cr - base);
          if (at + 1 == size && !eof_) {
            // The LF of a CR LF may be the first byte of the next piece.
            scan = at;
            need_more = true;
            break;
          }
          scan = at + ((at + 1 < size && base[at + 1] == '\n') ? 2 : 1);
        } else if (nl) {
          scan = static_cast<size_t>(nl - base) + 1;
        } else {
          scan = size;  // the line continues in the next piece, or ends the file
          break;
        }
        ++lines;
      }
      if (lines == n || (eof_ && !need_more)) break;
      scan -= fill();
    }
    if (scan == pos_) return false;
    page.assign(buf_, pos_, scan - pos_);
    pos_ = scan;
    return true;
  }

  // Records delivered so far, for the record numbers in error messages.
  size_t records = 0;

 private:
  // Drops the bytes that were handed out and reads the next piece of the file
  // behind the unread ones. Returns how far the unread bytes moved.
  size_t fill() {
    const size_t moved = pos_;
    if (moved) {
      buf_.erase(0, moved);
      pos_ = 0;
    }
    if (!eof_) {
      const size_t old = buf_.size();
      buf_.resize(old + piece_);
      file_.read(buf_.data() + old, static_cast<std::streamsize>(piece_));
      const size_t got = static_cast<size_t>(file_.gcount());
      buf_.resize(old + got);
      if (got < piece_) {
        if (file_.bad()) throw std::runtime_error("cannot read NDJSON file");
        eof_ = true;
      }
    }
    return moved;
  }

  std::ifstream file_;
  size_t piece_;
  std::string buf_;   // the unread bytes are [pos_, buf_.size())
  size_t pos_ = 0;
  bool eof_ = false;  // the whole file is in buf_ or was handed out
  bool start_ = true;
};

const char* const kPagerTag = "glazelite_ndjson_pager";

void ndjson_pager_finalizer(SEXP ptr) {
  delete static_cast<ndjson_pager*>(R_ExternalPtrAddr(ptr));
  R_ClearExternalPtr(ptr);
}

bool is_pager(SEXP ptr) {
  return TYPEOF(ptr) == EXTPTRSXP && R_ExternalPtrTag(ptr) == Rf_install(kPagerTag);
}

// Tells R that a file is compressed and must be read through a connection.
SEXP compressed_marker() {
  SEXP marker = PROTECT(Rf_allocVector(VECSXP, 0));
  SEXP cls = PROTECT(Rf_mkString("glazelite_compressed_file"));
  Rf_setAttrib(marker, R_ClassSymbol, cls);
  UNPROTECT(2);
  return marker;
}

int positive_int(SEXP x, const char* name) {
  if (TYPEOF(x) != INTSXP || XLENGTH(x) != 1 || INTEGER(x)[0] < 1)
    throw std::runtime_error(std::string(name) + " must be a positive integer");
  return INTEGER(x)[0];
}

}  // namespace

// See glazelite.h.
SEXP glazelite::read_generated_json(const std::string& json, bool simplify_vector,
                                    bool simplify_data_frame, bool simplify_matrix,
                                    bool nested_data_frame) {
  direct_parser parser(simplify_vector, simplify_data_frame, simplify_matrix, nested_data_frame);
  parser.allow_nonfinite();
  parser.keep_row_field();
  return parser.parse_document(json.data(), json.size());
}

// See glazelite.h.
std::string glazelite::read_file(SEXP path) { return read_file_bytes(path, true); }

// `txt` is one string, or a raw vector with the bytes of the text (read from
// a connection), which is taken to be UTF-8.
extern "C" SEXP glazelite_from_json(SEXP txt, SEXP simplify_vector,
                                    SEXP simplify_data_frame, SEXP simplify_matrix,
                                    SEXP nested_data_frame, SEXP bigint_as_char) {
  bool bom = false;
  SEXP result = read_guarded([&]() -> SEXP {
    const bool sv = flag(simplify_vector, "simplifyVector");
    const bool sdf = flag(simplify_data_frame, "simplifyDataFrame");
    const bool sm = flag(simplify_matrix, "simplifyMatrix");
    const bool ndf = flag(nested_data_frame, "nestedDataFrame");
    const bool big = flag(bigint_as_char, "bigint_as_char");
    if (TYPEOF(txt) == RAWSXP) {
      // The number parser needs the text to end with a NUL byte.
      const std::string content(reinterpret_cast<const char*>(RAW(txt)),
                                static_cast<size_t>(XLENGTH(txt)));
      direct_parser parser(sv, sdf, sm, ndf, big);
      return parser.parse_document(content.data(), content.size());
    }
    std::string_view input = json_view(txt);
    // jsonlite skips a UTF-8 byte-order mark at the start of a string, with a
    // warning, which the caller gives.
    if (input.size() >= 3 && std::memcmp(input.data(), "\xEF\xBB\xBF", 3) == 0) {
      input.remove_prefix(3);
      bom = true;
    }
    direct_parser parser(sv, sdf, sm, ndf, big);
    return parser.parse_document(input.data(), input.size());
  });
  if (bom) {
    // After the parser is gone: the warning may be turned into an error.
    PROTECT(result);
    Rf_warningcall(R_NilValue, "%s", "JSON string contains (illegal) UTF8 byte-order-mark!");
    UNPROTECT(1);
  }
  return result;
}

// Parses one JSON document per element of `lines` and converts them as if
// they were the elements of one JSON array. Blank lines are skipped. Returns
// NULL when there is no record. `record_base` is the number of records that
// came before these lines, for the record numbers in error messages when a
// connection is read page by page.
extern "C" SEXP glazelite_from_ndjson(SEXP lines, SEXP simplify_vector,
                                      SEXP simplify_data_frame, SEXP simplify_matrix,
                                      SEXP nested_data_frame, SEXP record_base) {
  return read_guarded([&]() -> SEXP {
    if (TYPEOF(lines) != STRSXP)
      throw std::runtime_error("lines must be a character vector");
    if (TYPEOF(record_base) != REALSXP || XLENGTH(record_base) != 1 ||
        !(REAL(record_base)[0] >= 0) || REAL(record_base)[0] > 9e15)
      throw std::runtime_error("record_base must be a number of records");
    direct_parser parser(flag(simplify_vector, "simplifyVector"),
                         flag(simplify_data_frame, "simplifyDataFrame"),
                         flag(simplify_matrix, "simplifyMatrix"),
                         flag(nested_data_frame, "nestedDataFrame"));
    parser.set_record_base(static_cast<size_t>(REAL(record_base)[0]));
    return parser.parse_ndjson(lines);
  });
}

// Returns a list of two: the parsed document, and whether the file started
// with a UTF-8 byte-order mark, which is skipped (jsonlite warns about it).
// For a compressed file, returns an object of class
// "glazelite_compressed_file" instead, without reading the file: R reads it
// through a connection, which decompresses it.
extern "C" SEXP glazelite_read_json(SEXP path, SEXP simplify_vector,
                                    SEXP simplify_data_frame, SEXP simplify_matrix,
                                    SEXP nested_data_frame, SEXP bigint_as_char) {
  return read_guarded([&]() -> SEXP {
    const bool sv = flag(simplify_vector, "simplifyVector");
    const bool sdf = flag(simplify_data_frame, "simplifyDataFrame");
    const bool sm = flag(simplify_matrix, "simplifyMatrix");
    const bool ndf = flag(nested_data_frame, "nestedDataFrame");
    const bool big = flag(bigint_as_char, "bigint_as_char");
    bool compressed = false;
    const std::string content = read_file_bytes(path, false, &compressed);
    if (compressed) return compressed_marker();
    const bool bom = content.size() >= 3 && std::memcmp(content.data(), "\xEF\xBB\xBF", 3) == 0;
    const size_t skip = bom ? 3 : 0;
    SEXP value = R_NilValue;
    {
      // The parser releases what it protects when it goes out of scope, so
      // the result is protected only afterwards.
      direct_parser parser(sv, sdf, sm, ndf, big);
      value = parser.parse_document(content.data() + skip, content.size() - skip);
    }
    PROTECT(value);
    SEXP out = PROTECT(Rf_allocVector(VECSXP, 2));
    SET_VECTOR_ELT(out, 0, value);
    SET_VECTOR_ELT(out, 1, Rf_ScalarLogical(bom));
    UNPROTECT(2);
    return out;
  });
}

extern "C" SEXP glazelite_read_ndjson(SEXP path, SEXP simplify_vector,
                                      SEXP simplify_data_frame, SEXP simplify_matrix,
                                      SEXP nested_data_frame) {
  return read_guarded([&]() -> SEXP {
    const bool sv = flag(simplify_vector, "simplifyVector");
    const bool sdf = flag(simplify_data_frame, "simplifyDataFrame");
    const bool sm = flag(simplify_matrix, "simplifyMatrix");
    const bool ndf = flag(nested_data_frame, "nestedDataFrame");
    bool compressed = false;
    std::string content = read_file_bytes(path, true, &compressed);
    // R's file() connection decompresses such files; stream_in() reads the
    // file through one when it gets this marker back.
    if (compressed) return compressed_marker();
    direct_parser parser(sv, sdf, sm, ndf);
    return parser.parse_ndjson_buffer(content);
  });
}

// Opens a file for stream_in() with a handler. Returns an external pointer,
// or NULL for a compressed file, which is read through an R connection.
// `piece` is the number of bytes read from the file at a time.
extern "C" SEXP glazelite_ndjson_open(SEXP path, SEXP piece) {
  return glazelite::guarded([&]() -> SEXP {
    if (TYPEOF(path) != STRSXP || XLENGTH(path) != 1 || STRING_ELT(path, 0) == NA_STRING)
      throw std::runtime_error("path must be one string");
    const size_t piece_size = static_cast<size_t>(positive_int(piece, "piece"));
    const char* name = Rf_translateChar(STRING_ELT(path, 0));
    // The pointer exists before the reader, so that R releases the reader
    // whatever happens afterwards.
    SEXP ptr = PROTECT(R_MakeExternalPtr(nullptr, Rf_install(kPagerTag), R_NilValue));
    R_RegisterCFinalizerEx(ptr, ndjson_pager_finalizer, TRUE);
    auto pager = std::make_unique<ndjson_pager>(name, piece_size);
    if (!pager->is_open())
      throw std::runtime_error(std::string("cannot open file '") + name + "'");
    const bool compressed = pager->compressed();
    if (!compressed) R_SetExternalPtrAddr(ptr, pager.release());
    UNPROTECT(1);
    return compressed ? R_NilValue : ptr;
  });
}

// Reads and parses the next page of at most `pagesize` lines. Returns a list
// of length one that holds the page, which is NULL when all its lines were
// blank, or NULL at the end of the file.
extern "C" SEXP glazelite_ndjson_page(SEXP ptr, SEXP pagesize, SEXP simplify_vector,
                                      SEXP simplify_data_frame, SEXP simplify_matrix,
                                      SEXP nested_data_frame) {
  return read_guarded([&]() -> SEXP {
    if (!is_pager(ptr)) throw std::runtime_error("not an NDJSON file reader");
    auto* pager = static_cast<ndjson_pager*>(R_ExternalPtrAddr(ptr));
    if (pager == nullptr) throw std::runtime_error("the NDJSON file is closed");
    const size_t n = static_cast<size_t>(positive_int(pagesize, "pagesize"));
    const bool sv = flag(simplify_vector, "simplifyVector");
    const bool sdf = flag(simplify_data_frame, "simplifyDataFrame");
    const bool sm = flag(simplify_matrix, "simplifyMatrix");
    const bool ndf = flag(nested_data_frame, "nestedDataFrame");
    std::string page;
    if (!pager->next(n, page)) return R_NilValue;
    SEXP records = R_NilValue;
    {
      // The parser releases what it protects when it goes out of scope, so
      // the page is protected only afterwards.
      direct_parser parser(sv, sdf, sm, ndf);
      parser.set_record_base(pager->records);
      records = parser.parse_ndjson_buffer(page, false);
      pager->records += parser.records_seen();
    }
    PROTECT(records);
    SEXP out = PROTECT(Rf_allocVector(VECSXP, 1));
    SET_VECTOR_ELT(out, 0, records);
    UNPROTECT(2);
    return out;
  });
}

// Closes the file at once, without waiting for the garbage collector.
extern "C" SEXP glazelite_ndjson_close(SEXP ptr) {
  if (is_pager(ptr)) ndjson_pager_finalizer(ptr);
  return R_NilValue;
}

extern "C" SEXP glazelite_validate(SEXP txt) {
  return glazelite::guarded([&]() -> SEXP {
    const std::string_view input = json_view(txt);
    strict_validator v;
    return Rf_ScalarLogical(v.validate(input.data(), input.size()));
  });
}

extern "C" SEXP glazelite_minify(SEXP txt) {
  return glazelite::guarded([&]() -> SEXP {
    const std::string_view input = json_view(txt);
    strict_validator v;
    if (!v.validate(input.data(), input.size()))
      throw std::runtime_error("invalid JSON input");
    std::string in(input.data(), input.size());
    return json_string(glz::minify_json(in));
  });
}

extern "C" SEXP glazelite_prettify(SEXP txt, SEXP indent) {
  return glazelite::guarded([&]() -> SEXP {
    const std::string_view input = json_view(txt);
    if (TYPEOF(indent) != INTSXP || XLENGTH(indent) != 1 || INTEGER(indent)[0] < 0 ||
        INTEGER(indent)[0] > 64)
      throw std::runtime_error("indent must be a number between 0 and 64");
    strict_validator v;
    if (!v.validate(input.data(), input.size()))
      throw std::runtime_error("invalid JSON input");
    const size_t width = static_cast<size_t>(INTEGER(indent)[0]);
    // Glaze fixes the indentation width at compile time. Indent by one space
    // per level and widen that here. Line breaks only occur between tokens,
    // because JSON strings cannot contain a raw newline.
    std::string narrow;
    const auto failure = glz::prettify_json<pretty_opts{}>(std::string(input.data(), input.size()), narrow);
    if (failure || narrow.empty())
      throw std::runtime_error("JSON is nested too deeply to prettify (more than 256 levels)");
    std::string out;
    out.reserve(narrow.size() * 2);
    bool line_start = true;
    for (char c : narrow) {
      if (line_start && c == ' ') {
        out.append(width, ' ');
        continue;
      }
      line_start = c == '\n';
      out.push_back(c);
    }
    return json_string(out);
  });
}

#endif  // GLAZELITE_NO_BACKEND
