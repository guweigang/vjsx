# Changelog

All notable user-visible changes are recorded here.

## 1.1.0 - 2026-12-29

### Added

- Supply per-runtime wall clock, monotonic clock and time zone callbacks with
  `RuntimeClock`, `new_runtime_with_clock()` and `new_runtime_session_with_clock()`.
  Session timers and host operation timeouts use the supplied wall clock by
  default. Execution deadlines still use real time.
- Select a proxy per Fetch request with `FetchGlobalsConfig.proxy_selector`.
  An empty selection uses the configured fallback. Setting a selector disables
  automatic redirects.
- Pass `--download-helper` to `vjsx install` or `vjsx repair` to use a trusted
  external executable for package downloads.
- Inspect native Promises with `Value.is_promise()` without looking up the
  global Promise constructor.

### Changed

- Upgrade quickjs-ng from 0.18.0 to 0.19.0. JavaScript errors can now include
  callers suspended at `await` in both `JSError.stack` and session diagnostics.
- Reduce allocations for common JavaScript calls and preserve embedded null
  bytes when converting JavaScript strings to V.

### Fixed

- Preserve rejected Promises when scripts replace the global Promise constructor.
- Keep timers responsive while child processes produce no output.
- Preserve individual cookies in `Headers.getSetCookie()` and decode
  URL-encoded bodies in `formData()`, including repeated field names.
- Preserve call arguments across the QuickJS boundary and reject filesystem
  paths containing null bytes.
- Handle missing module loader contexts and compile with newer V versions
  that enforce stricter checks on null pointer returns.

### Upgrading

Recompile 0.18.0 bytecode and bundles before loading them in v1.1.0.
Rebuild standalone apps to include the new runtime. See the
[upgrade guide](docs/UPGRADING.md#upgrading-from-100-to-110).

## 1.0.0 - 2026-11-26

- Expose Web Crypto in the Node profile and align ECDSA key import, export,
  signing and verification with Node.
- Support unreferenced QuickJS timers so idle filesystem watchers and Node
  timers do not keep the process running.
- Resolve single-wildcard subpaths in npm package exports.
- Support both spellings of `child_process` and `timers/promises` in Node module
  loading and project bundles.
- Add polling-based `fs.watch()` with recursive watching and cancellation.
- Add `statfs()` to the promise-based filesystem modules.
- Add filesystem access constants, append operations, directory handles and
  file handles used by Pi Durable's JSONL storage. Verify JSONL replay and
  partial-line recovery in package conformance.
- Add a typed `node:sqlite` subset to SQLite-enabled builds. Exercise Pi
  Durable checkpoint recovery after process termination in package conformance.
- Expose a relative module mirror API for embedding hosts on Windows.
- Add a Pi Durable example with configurable DeepSeek API access and a
  persisted tool call.

## 1.0.0-rc.3 - 2026-11-20

### Added

- QuickJS-ng 0.18 runtime integration, including asynchronous module loading
  and context interruption support.
- Reproducible release builds pinned to the repository's V toolchain revision.

### Fixed

- Linux release builds link the static OpenSSL archive's zlib, zstd and jitter
  entropy dependencies statically when required by the host distribution.

### Documentation

- Defined the managed runtime guarantees and required host conditions for 1.x.
- Recorded host-contract verification, safe runtime generations, bounded drain,
  deterministic scheduler testing and correlated observations as post-1.0 work.

### Tests

- Covered stale host-wakeup generation rejection as a managed runtime invariant.

## 1.0.0-rc.2 - 2026-09-11

### Fixed

- Release checksum manifests now use the same flat archive names exposed on the
  GitHub Release page and are verified before publication.

## 1.0.0-rc.1 - 2026-09-11

### Added

- Fallible `try_*` constructors/installers for managed runtime, extension and
  lane setup.
- Public API inventory, support matrix, artifact ABI guide, migration guide,
  release checklist and release-readiness audit.
- Curated JS/TS/package profile conformance corpus and release benchmark.
- Boundary/property seeds for artifact and npm tar/package parsers plus runtime
  cancellation and memory-pressure loops.
- Release archive checksums and binary/version consistency smoke checks.
- Signed release provenance, a release benchmark artifact, and pinned
  real-package conformance in CI.

### Changed

- `vjsx build` now copies the running `vjsx` executable and appends the bundle;
  release packages no longer include a separate `vjsx-app-runner` binary.
- Unix CI builds QuickJS once and links it into the test binaries, and the
  macOS arm64 test target now uses macOS 26.
- The public API contract now separates Stable, Compatibility and Advanced
  tiers for the 1.x compatibility boundary.
- Module graph discovery now uses the TypeScript syntax tree, preventing
  import-like text inside strings and comments from becoming false dependency
  edges.
- Unix release builds give the selected static libssl and libcrypto archives
  first priority in the compiler library search path and reject either dynamic
  OpenSSL dependency.
- Windows releases reuse the cached fixed V toolchain and call its bundled V1
  compatibility compiler directly; the vjsx target itself is still compiled
  with MSVC.
- CI uses the V version pinned by `.v-version` rather than a moving compiler.
- Release builds explicitly select V's OpenSSL backend and smoke-test WebCrypto
  ECDSA on every packaged platform.
- npm tar extraction validates header checksums, octal fields, bounds, end
  markers and cross-platform traversal paths before writing files.
- Crypto host failures are surfaced as JavaScript exceptions instead of process
  panics, and shared CLI tests recover abandoned build locks.
- Unix curl process management uses the platform `posix_spawn` type in an
  isolated C translation unit instead of assuming an opaque ABI layout.
- `child_process.fork()` reuses the running vjsx executable instead of invoking
  the source-tree wrapper and recompiling the CLI for every child.

### Compatibility

- Existing panic-on-install constructors remain available as soft-deprecated
  wrappers. See `docs/UPGRADING.md`.
- Artifact ABI remains `vjsx-artifact-abi/1`; product version is now the
  `1.0.0-rc.1` release candidate.

### Fixed

- `vjsx install` uses a bounded system-curl download path when available,
  avoiding a macOS hang in V's native HTTPS client while retaining a timed
  native fallback when curl is unavailable.
