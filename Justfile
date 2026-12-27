## Justfile - nim-entrypoints.
##
## Recipes:
##   * `build` compiles every test module without running it.
##   * `test` runs the test suite (`tests/test_*.nim`), the same files
##     `nimble test` runs and `repro.nim` builds and runs
##     (`tests/test_suite_lists_agree.nim` keeps the three lists equal).
##   * `lint` is `nim check` over the umbrella module, the modules under
##     `src/entrypoints/`, the compatibility modules and every test module,
##     then the cross-OS check: `nim check --os:windows` and `--os:macosx`
##     over the same library modules. Code behind `when defined(windows)` or
##     `when defined(macosx)` is not compiled on the host, so without it a
##     module that does not compile for another platform passes every local
##     check and fails first in a consumer's build. `nim check` resolves
##     names and types for the target without a C compiler or the target's
##     headers (an `importc` binding is not looked up until the C compiler
##     sees it, so this does not cover those). The standard library's types
##     differ between Nim versions on Windows, so the check also runs with
##     every `nim` named in `ENTRYPOINTS_EXTRA_NIM` (space-separated paths).
##     The dev shell sets it to the metacraft-labs Nim fork (2.3.1); outside
##     the shell the recipe refuses to run without it rather than check with
##     2.2 alone. The modules that import clispec need it on the path:
##     `ENTRYPOINTS_CLISPEC_PATH` (the dev shell sets it).
##   * `format` runs `nimpretty` when it is available.
##
## The library needs the compiler, the standard library and one package,
## nim-exec-protocols, which writes the Executable Protocol Note into every
## binary and whose reader the tests use: its `src` directory is
## `ENTRYPOINTS_EXEC_PROTOCOLS_PATH`, else a checkout of nim-exec-protocols
## beside this one, and every recipe refuses to run without it. The tests
## also need clispec (`ENTRYPOINTS_CLISPEC_PATH`) and, for the nim-testutils
## compatibility test, nim-testutils with unittest2, stew and results
## (`ENTRYPOINTS_TESTUTILS_PATH`, `ENTRYPOINTS_NIM_PATHS`); the dev shell
## provides all of them, and the tests fail when one is missing.
##
## Hermetic flags (`--skipParentCfg --skipUserCfg`) are baked into `nim-flags`
## so every invocation gets the same isolation. That switches off
## `config.nims`, so the recipes state `--path:src` themselves and name their
## own `--nimcache:` under `.nimcache/`, in the layout `config.nims` uses for
## everything else: `.nimcache/<module dir>/<module>_<d|r|check>`.

set shell := ["bash", "-eu", "-o", "pipefail", "-c"]

alias t := test
alias fmt := format

# The library's dependency (see the header).
exec-protocols := env_var_or_default("ENTRYPOINTS_EXEC_PROTOCOLS_PATH", justfile_directory() / ".." / "nim-exec-protocols" / "src")
src-paths := "--path:src --path:" + exec-protocols
# Refuses to go on when the dependency is not where `exec-protocols` says.
require-deps := 'if [[ ! -f "' + exec-protocols + '/exec_protocols.nim" ]]; then echo "nim-exec-protocols is not at ' + exec-protocols + '; set ENTRYPOINTS_EXEC_PROTOCOLS_PATH to its src directory, or run inside the dev shell (nix develop), which sets it" >&2; exit 1; fi'
nim-flags := "--skipParentCfg --skipUserCfg --hints:off"
nimcache := ".nimcache"
tests := "test_cs_m13_entry_selection test_cs_m13_testutils_compatible test_cs_m14_tests_entry_exact_run test_cs_m14_tests_entry_one_test_build test_cs_m14_r12_entry_choice test_cs_m14_r12_protocol_dispatch test_cs_m14_r12_test_names test_cs_m14_r12_test_protocol test_combining test_suite_lists_agree"

# Compile every test module without running it.
build:
    #!/usr/bin/env bash
    set -euo pipefail
    {{require-deps}}
    mkdir -p test-logs
    : > test-logs/build.log
    for t in {{tests}}; do
      nim c {{nim-flags}} --nimcache:{{nimcache}}/tests/${t}_d {{src-paths}} \
        -o:test-logs/${t} tests/${t}.nim 2>&1 | tee -a test-logs/build.log
    done

# Run the test suite.
test:
    #!/usr/bin/env bash
    set -euo pipefail
    {{require-deps}}
    mkdir -p test-logs
    : > test-logs/test.log
    for t in {{tests}}; do
      nim c -r {{nim-flags}} --nimcache:{{nimcache}}/tests/${t}_d {{src-paths}} \
        -o:test-logs/${t} tests/${t}.nim 2>&1 | tee -a test-logs/test.log
    done

# `nim check` over the library and every test module, then the cross-OS check.
lint:
    #!/usr/bin/env bash
    set -euo pipefail
    {{require-deps}}
    mkdir -p test-logs
    : > test-logs/lint.log
    if [[ -z "${ENTRYPOINTS_CLISPEC_PATH:-}" ]]; then
      echo "lint: ENTRYPOINTS_CLISPEC_PATH is not set; the modules that" \
        "import clispec cannot be checked without it. Run inside the dev" \
        "shell (nix develop), which sets it, or point it at nim-cli-spec's" \
        "src directory" >&2
      exit 1
    fi
    clispec="--path:${ENTRYPOINTS_CLISPEC_PATH}"
    # compat/testutils/moduletests.nim imports unittest2, which is not on the
    # path otherwise: the packages of the nim-testutils compatibility layer are
    # `ENTRYPOINTS_NIM_PATHS` (colon-separated, set by the dev shell).
    if [[ -z "${ENTRYPOINTS_NIM_PATHS:-}" ]]; then
      echo "lint: ENTRYPOINTS_NIM_PATHS is not set; compat/testutils cannot" \
        "be checked without unittest2. Run inside the dev shell (nix develop)," \
        "which sets it" >&2
      exit 1
    fi
    compat=""
    IFS=: read -r -a compat_dirs <<< "${ENTRYPOINTS_NIM_PATHS}"
    for d in "${compat_dirs[@]}"; do compat="${compat} --path:${d}"; done
    library="src/entrypoints.nim src/entrypoints/tests.nim src/entrypoints/fuzz.nim src/entrypoints/clispec.nim src/entrypoints/describe.nim compat/testutils/moduletests.nim compat/testutils/fuzzing.nim"
    n=0
    for m in $library; do
      n=$((n + 1))
      echo "lint: nim check ${m}" | tee -a test-logs/lint.log
      nim check {{nim-flags}} --nimcache:{{nimcache}}/src/lint${n}_check {{src-paths}} \
        ${clispec} ${compat} "${m}" 2>&1 | tee -a test-logs/lint.log
    done
    for t in {{tests}}; do
      nim check {{nim-flags}} --nimcache:{{nimcache}}/tests/${t}_check {{src-paths}} \
        tests/${t}.nim 2>&1 | tee -a test-logs/lint.log
    done
    # The fixtures are compiled by the tests, but check them here too: they
    # are what the tests run. Checked with every entry that can share a
    # binary, so the entries' bodies are type-checked too: a build that names
    # no entry holds main alone and skips them.
    nim check {{nim-flags}} --nimcache:{{nimcache}}/tests/fixture_selection_check {{src-paths}} \
      ${clispec} -d:entrypoint=main,tests,complete,completion,help-json,config-schema,fuzz-len \
      tests/fixtures/selection/fixture.nim 2>&1 | tee -a test-logs/lint.log
    # The cross-OS check (see the header). `nim check` exits non-zero on an
    # error, and `pipefail` carries that through `tee`.
    if [[ -z "${ENTRYPOINTS_EXTRA_NIM:-}" ]]; then
      echo "lint: ENTRYPOINTS_EXTRA_NIM is not set, so the cross-OS check" \
        "would run with $(nim --version | head -1) only and miss what a" \
        "newer standard library rejects; run inside the dev shell" \
        "(nix develop), which sets it, or set it to a newer nim" >&2
      exit 1
    fi
    # One nimcache per compiler: two Nim versions do not share one.
    n=0
    for compiler in nim ${ENTRYPOINTS_EXTRA_NIM:-}; do
      n=$((n + 1))
      for os in windows macosx; do
        for m in $library; do
          echo "lint: ${compiler} check --os:${os} ${m}" | tee -a test-logs/lint.log
          "${compiler}" check {{nim-flags}} --os:${os} \
            --nimcache:{{nimcache}}/src/cross${n}_${os}_check {{src-paths}} \
            ${clispec} ${compat} "${m}" 2>&1 | tee -a test-logs/lint.log
        done
      done
    done

# Format the Nim sources in place with nimpretty, when it is installed.
format:
    #!/usr/bin/env bash
    set -euo pipefail
    if command -v nimpretty >/dev/null 2>&1; then
      find src compat tests -name '*.nim' -print0 | xargs -0 -n1 nimpretty
    else
      echo "nimpretty not found; skipping" >&2
    fi

# Set the package version (version.txt and entrypoints.nimble's `version`).
bump-version version:
    printf '%s\n' "{{version}}" > version.txt
    sed -i.bak -e 's/^version       = ".*"$/version       = "{{version}}"/' entrypoints.nimble
    rm -f entrypoints.nimble.bak

# Remove test logs, binaries and the nimcache.
clean:
    rm -rf test-logs .nimcache
