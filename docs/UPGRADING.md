# Upgrading and Migration

## Upgrading from 1.0.0 to 1.1.0

v1.1.0 uses quickjs-ng 0.19.0. The vjsx artifact ABI remains
`vjsx-artifact-abi/1`, but the engine fingerprint has changed. Recompile
`.qbc` and `.vjsx` files from source with the new runtime and invalidate
cached bytecode before deployment. Existing standalone apps carry their own
runtime. Rebuild them to pick up the new engine.

Existing session constructors and explicit event-loop `now_fn` callbacks
keep their behavior. See [runtime clocks](EMBEDDING.md#runtime-clocks-and-asynchronous-errors)
to opt into virtual time. Error stacks may include additional async frames.

If you enable `FetchGlobalsConfig.proxy_selector`, handle redirects explicitly.
An empty result falls back to the configured proxy settings. For CLI package
downloads, pass only an absolute path to a trusted executable with
`--download-helper`. The helper runs as the invoking user.

## Move to fallible constructors

Existing constructors remain compatible, but may panic if embedded runtime
assets cannot be installed:

```v
mut session := runtimejs.new_node_extension_session(...)
```

New code should use the fallible counterpart:

```v
mut session := runtimejs.try_new_node_extension_session(...) or {
  return error('failed to initialize JavaScript host: ${err.msg()}')
}
```

The same migration applies to node/script `RuntimeSession`, `ExtensionSession`,
`SessionLane`, runtime profile installers and individual runtime-global
installers. When a direct `try_install_*` call fails, close the context/session;
it may be partially configured. Fallible constructors already close failed
sessions.

## Make trust explicit

Historical profile defaults are trusted for source compatibility. Extension
hosts should pass `policy: vjsx.host_policy_safe()` and then enable only needed
capabilities and bounded roots/hosts. `fs_roots` controls resolution, not
security. See `SECURITY.md`.

## Rebuild serialized artifacts

Artifacts are portable only across matching container, artifact ABI, QuickJS
ABI and runtime profile. A vjsx package-version upgrade alone does not require a
rebuild, but a QuickJS/toolchain/profile mismatch does. Keep source inputs so
artifacts can always be regenerated.

## Node/package expectations

Do not treat the `node` profile or `vjsx install` as complete Node/npm. Audit
dependencies against `SUPPORT_MATRIX.md`, run `vjsx check --json`, and add the
package to the conformance corpus before claiming support.
