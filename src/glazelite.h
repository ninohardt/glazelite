#ifndef GLAZELITE_H
#define GLAZELITE_H

#define R_NO_REMAP
#include <R.h>
#include <Rinternals.h>
#include <R_ext/Utils.h>

#include <cstdio>
#include <exception>
#include <stdexcept>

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

// R signals errors and interrupts with longjmp, which skips C++ destructors
// (open files, buffers). These helpers keep R's non-local exits outside the
// scopes that own C++ resources.

struct interrupted : std::runtime_error {
  interrupted() : std::runtime_error("JSON operation interrupted") {}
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

}  // namespace glazelite

#endif
