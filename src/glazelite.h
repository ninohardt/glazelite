#ifndef GLAZELITE_H
#define GLAZELITE_H

#define R_NO_REMAP
#include <R.h>
#include <Rinternals.h>
#include <R_ext/Utils.h>

#ifdef _WIN32
#include <charconv>
#endif
#include <cstddef>
#include <cstdio>
#include <exception>
#include <stdexcept>
#include <string>
#include <string_view>

// GLAZELITE_NO_BACKEND is defined when the C++ standard library is too old
// for the bundled Glaze headers, which need the C++20 library concepts
// (<concepts>). The known case is libc++ before LLVM 13, which is what the
// macOS 11 SDK ships and what CRAN's Intel Mac binaries are built with.
// The package then still builds and installs, but without the reader and
// the writer: every entry point reports that glazelite cannot be used on
// this system (see no_backend.cpp) and glazelite_available() returns FALSE.
// The configure script defines GLAZELITE_NO_CXX23 for the other case in
// which Glaze cannot be compiled: the compiler rejects the flag with which R
// selects C++23, and the package is compiled as C++17 instead.
// Nothing else switches this on: any other build problem stays an error.
// GLAZELITE_FORCE_NO_BACKEND builds this variant on any system, for testing.
#if defined(__has_include)
#if __has_include(<version>)
#include <version>
#endif
#endif
#if defined(GLAZELITE_FORCE_NO_BACKEND) || defined(GLAZELITE_NO_CXX23) || \
    !defined(__cpp_lib_concepts) || \
    __cpp_lib_concepts < 202002L || (defined(_LIBCPP_VERSION) && _LIBCPP_VERSION < 13000)
#define GLAZELITE_NO_BACKEND 1
#endif

namespace glazelite {

// The text of printf's "%.*g" for a finite double: `precision` significant
// digits, correctly rounded, an exact tie to the even digit, as R's round()
// and signif() do. Returns the length, or a negative number if `size` bytes
// are too few. The printf of glibc, musl and macOS rounds that way. On
// Windows neither printf does: the one of the C runtime rounds exact ties
// away from zero ("%.1g" of 2.5 is 3), and mingw's, which g++ selects but
// clang does not, takes subnormal numbers for 80-bit ones where long double
// is double (arm64; 5e-324 becomes 3e-4932). std::to_chars() is specified
// to give printf's text and has neither fault; it is used on Windows only,
// because Apple's standard library has it from macOS 13.3 on.
inline int format_general(char* buf, std::size_t size, int precision, double v) noexcept {
#ifdef _WIN32
  const std::to_chars_result r = std::to_chars(buf, buf + size, v, std::chars_format::general, precision);
  return r.ec == std::errc() ? static_cast<int>(r.ptr - buf) : -1;
#else
  return std::snprintf(buf, size, "%.*g", precision, v);
#endif
}

// R signals errors and interrupts with longjmp, which skips C++ destructors
// (open files, buffers). These helpers keep R's non-local exits outside the
// scopes that own C++ resources.

struct interrupted : std::runtime_error {
  interrupted() : std::runtime_error("operation interrupted") {}
};

inline void check_interrupt_fn(void*) { R_CheckUserInterrupt(); }

// Throws a C++ exception instead of jumping when the user interrupts.
inline void check_interrupt() {
  if (R_ToplevelExec(check_interrupt_fn, nullptr) == FALSE) throw interrupted();
}

// Runs f(), converting C++ exceptions to R errors only after every C++
// object created by f() has been destroyed.
template <class F> SEXP guarded(F&& f) {
  static char message[1024];
  try {
    return f();
  } catch (const std::exception& e) {
    std::snprintf(message, sizeof(message), "%s", e.what());
  } catch (...) {
    std::snprintf(message, sizeof(message), "unknown C++ error");
  }
  Rf_error("%s", message);
  return R_NilValue;  // not reached
}

#ifndef GLAZELITE_NO_BACKEND
// Builds the R object for a JSON document that a reader of another format
// has written in memory, with the rules and the arguments of fromJSON(). The
// text may hold the tokens "-I", "-J" and "-N" for Inf, -Inf and NaN, which
// JSON cannot carry. Throws a C++ exception for text that is not valid.
// Defined in glaze_reader.cpp.
SEXP read_generated_json(const std::string& json, bool simplify_vector, bool simplify_data_frame,
                         bool simplify_matrix, bool nested_data_frame);

// The bytes of the file that the one string `path` names, read as
// read_json() reads a file. Throws a C++ exception that names the file when
// it cannot be opened. Defined in glaze_reader.cpp.
std::string read_file(SEXP path);

// Whether the bytes are UTF-8 as RFC 3629 defines it. Sets `line` to the
// line of the first offending byte. Defined in glaze_toml.cpp.
bool valid_utf8_text(const char* p, const char* e, size_t& line) noexcept;

// Appends `s` as a JSON string, for a reader of another format that writes
// JSON text for read_generated_json(). Throws when `s` holds the character
// U+0000, which R strings cannot hold; `format` names the format of the
// document in that message. Defined in glaze_toml.cpp.
void append_json_string(std::string& out, std::string_view s, const char* format);

// Appends a float so that the JSON reader returns a double: a decimal point
// is added where the shortest form has none, and Inf, -Inf and NaN are
// written as the tokens named above. Defined in glaze_toml.cpp.
void append_json_double(std::string& out, double d);

// The text that the JSON writer gives for `x` with the options `opts` of
// .writer_options(), for a writer of another format. With the option `toml`
// the text is not JSON: see struct options in glaze_writer.cpp.
// `row_column_replaced` reports what glazelite_to_json() turns into a
// warning. Defined in glaze_writer.cpp.
std::string write_generated_json(SEXP x, SEXP opts, bool& row_column_replaced);
#endif

}  // namespace glazelite

#endif
