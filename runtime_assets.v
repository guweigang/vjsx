module vjsx

import os

const runtime_asset_env_var = 'VJSX_ASSET_ROOT'
const runtime_asset_dev_root = @VMODROOT
const runtime_asset_module_scheme = 'vjsx://'
const runtime_asset_abort_js = $embed_file('web/js/abort.js')
const runtime_asset_blob_js = $embed_file('web/js/blob.js')
const runtime_asset_buffer_js = $embed_file('web/js/buffer.js')
const runtime_asset_console_js = $embed_file('web/js/console.js')
const runtime_asset_crypto_js = $embed_file('web/js/crypto.js')
const runtime_asset_dom_runtime_js = $embed_file('web/js/dom_runtime.js')
const runtime_asset_encoding_js = $embed_file('web/js/encoding.js')
const runtime_asset_event_js = $embed_file('web/js/event.js')
const runtime_asset_fetch_js = $embed_file('web/js/fetch.js')
const runtime_asset_fetch_body_js = $embed_file('web/js/fetch/body.js')
const runtime_asset_fetch_headers_js = $embed_file('web/js/fetch/headers.js')
const runtime_asset_fetch_request_js = $embed_file('web/js/fetch/request.js')
const runtime_asset_fetch_response_js = $embed_file('web/js/fetch/response.js')
const runtime_asset_form_data_js = $embed_file('web/js/form_data.js')
const runtime_asset_fs_file_handle_js = $embed_file('web/js/fs_file_handle.js')
const runtime_asset_fs_watch_js = $embed_file('web/js/fs_watch.js')
const runtime_asset_inject_js = $embed_file('web/js/inject.js')
const runtime_asset_intl_js = $embed_file('web/js/intl.js')
const runtime_asset_navigator_js = $embed_file('web/js/navigator.js')
const runtime_asset_node_timers_promises_js = $embed_file('web/js/node_timers_promises.js')
const runtime_asset_node_crypto_js = $embed_file('web/js/node_crypto.js')
const runtime_asset_node_sqlite_js = $embed_file('web/js/node_sqlite.js')
const runtime_asset_path_win32_js = $embed_file('web/js/path_win32.js')
const runtime_asset_perf_js = $embed_file('web/js/perf.js')
const runtime_asset_polyfill_stream_js = $embed_file('web/js/polyfill/stream.js')
const runtime_asset_polyfill_url_pattern_js = $embed_file('web/js/polyfill/url_pattern.js')
const runtime_asset_stream_js = $embed_file('web/js/stream.js')
const runtime_asset_http_server_js = $embed_file('web/js/http_server.js')
const runtime_asset_websocket_js = $embed_file('web/js/websocket.js')
const runtime_asset_timer_js = $embed_file('web/js/timer.js')
const runtime_asset_typed_array_js = $embed_file('web/js/typed_array.js')
const runtime_asset_url_js = $embed_file('web/js/url.js')
const runtime_asset_url_pattern_js = $embed_file('web/js/url_pattern.js')
const runtime_asset_util_js = $embed_file('web/js/util.js')
const runtime_asset_typescript_js_gz = $embed_file('thirdparty/typescript/lib/typescript.js.gz')
const runtime_asset_vjs_ts_bootstrap_js = $embed_file('thirdparty/typescript/lib/vjs_ts_bootstrap.js')
const runtime_asset_vjs_commonjs_detect_js = $embed_file('thirdparty/typescript/lib/vjs_commonjs_detect.js')
const runtime_asset_vjs_ts_commonjs_js = $embed_file('thirdparty/typescript/lib/vjs_ts_commonjs.js')
const runtime_asset_vjs_ts_resolver_js = $embed_file('thirdparty/typescript/lib/vjs_ts_resolver.js')
const runtime_asset_vjs_ts_scan_js = $embed_file('thirdparty/typescript/lib/vjs_ts_scan.js')

fn C.vjsx_js_value_to_module_def(C.JSValue) &C.JSModuleDef

pub fn (ctx &Context) set_asset_root(root string) {
	mut target := unsafe { ctx }
	target.asset_root = root.trim_space()
}

pub fn (ctx &Context) asset_root() string {
	if ctx.asset_root != '' {
		return ctx.asset_root
	}
	return os.getenv(runtime_asset_env_var).trim_space()
}

fn runtime_asset_error(rel_path string, root string) IError {
	if root == '' {
		return error('vjsx runtime asset not found: ${rel_path}; set ${runtime_asset_env_var} or ContextConfig.asset_root')
	}
	return error('vjsx runtime asset not found: ${rel_path}; resolved asset root: ${root}')
}

fn normalize_runtime_asset_path(rel_path string) !string {
	trimmed := rel_path.trim_space()
	if trimmed == '' {
		return error('vjsx runtime asset path is required')
	}
	return canonical_runtime_asset_rel_path(trimmed)!
}

fn canonical_runtime_asset_rel_path(path string) !string {
	normalized := normalize_slash_path(path)!
	if normalized.starts_with('web/js/') || normalized.starts_with('thirdparty/typescript/lib/') {
		return normalized
	}
	return error('unsupported vjsx runtime asset path: ${path}')
}

fn normalize_runtime_module_rel_path(path string) !string {
	trimmed := path.trim_space().replace('\\', '/')
	if trimmed == '' {
		return error('vjsx runtime asset path is required')
	}
	mut normalized := if trimmed.starts_with(runtime_asset_module_scheme) {
		trimmed
	} else {
		canonical_runtime_asset_rel_path(trimmed)!
	}
	if normalized.starts_with(runtime_asset_module_scheme) {
		normalized = normalized[runtime_asset_module_scheme.len..]
	}
	return normalized
}

fn normalize_runtime_module_specifier(base_name string, module_name string) !string {
	module_trimmed := module_name.trim_space().replace('\\', '/')
	if module_trimmed == '' {
		return error('vjsx runtime module specifier is required')
	}
	base_rel_path := runtime_asset_module_name_to_rel_path(base_name)
	module_rel_path := runtime_asset_module_name_to_rel_path(module_trimmed)
	if module_rel_path != '' {
		return runtime_asset_module_name(module_rel_path)!
	}
	if !is_runtime_relative_import(module_trimmed) {
		return module_trimmed
	}
	if base_rel_path == '' {
		base_trimmed := base_name.trim_space().replace('\\', '/')
		if base_trimmed == '' || base_trimmed.starts_with(runtime_asset_module_scheme) {
			return normalize_slash_path(module_trimmed)!
		}
		base_dir := runtime_module_dirname(base_trimmed)
		return normalize_slash_path(join_slash_path(base_dir, module_trimmed))!
	}
	base_dir := runtime_module_dirname(base_rel_path)
	resolved_rel_path := normalize_slash_path(join_slash_path(base_dir, module_trimmed))!
	return runtime_asset_module_name(resolved_rel_path)!
}

fn normalize_slash_path(path string) !string {
	trimmed := path.trim_space().replace('\\', '/')
	if trimmed == '' {
		return error('path is required')
	}
	is_absolute := trimmed.starts_with('/')
	mut parts := []string{}
	for raw_part in trimmed.split('/') {
		part := raw_part.trim_space()
		if part == '' || part == '.' {
			continue
		}
		if part == '..' {
			if parts.len > 0 && parts[parts.len - 1] != '..' {
				parts.delete(parts.len - 1)
			} else if !is_absolute {
				parts << part
			}
			continue
		}
		parts << part
	}
	normalized := parts.join('/')
	if is_absolute {
		return '/' + normalized
	}
	if normalized == '' {
		return '.'
	}
	return normalized
}

fn join_slash_path(base_dir string, rel_path string) string {
	if base_dir == '' || base_dir == '.' {
		return rel_path
	}
	return '${base_dir}/${rel_path}'
}

fn runtime_module_dirname(rel_path string) string {
	index := rel_path.last_index('/') or { return '.' }
	if index <= 0 {
		return '.'
	}
	return rel_path[..index]
}

fn is_runtime_relative_import(module_name string) bool {
	return module_name.starts_with('./') || module_name.starts_with('../')
}

pub fn runtime_asset_module_name(rel_path string) !string {
	normalized := normalize_runtime_module_rel_path(rel_path)!
	return runtime_asset_module_scheme + normalized
}

fn runtime_embedded_asset_source(rel_path string) !string {
	return match rel_path {
		'web/js/abort.js' { runtime_asset_abort_js.to_string() }
		'web/js/blob.js' { runtime_asset_blob_js.to_string() }
		'web/js/buffer.js' { runtime_asset_buffer_js.to_string() }
		'web/js/console.js' { runtime_asset_console_js.to_string() }
		'web/js/crypto.js' { runtime_asset_crypto_js.to_string() }
		'web/js/dom_runtime.js' { runtime_asset_dom_runtime_js.to_string() }
		'web/js/encoding.js' { runtime_asset_encoding_js.to_string() }
		'web/js/event.js' { runtime_asset_event_js.to_string() }
		'web/js/fetch.js' { runtime_asset_fetch_js.to_string() }
		'web/js/fetch/body.js' { runtime_asset_fetch_body_js.to_string() }
		'web/js/fetch/headers.js' { runtime_asset_fetch_headers_js.to_string() }
		'web/js/fetch/request.js' { runtime_asset_fetch_request_js.to_string() }
		'web/js/fetch/response.js' { runtime_asset_fetch_response_js.to_string() }
		'web/js/form_data.js' { runtime_asset_form_data_js.to_string() }
		'web/js/fs_file_handle.js' { runtime_asset_fs_file_handle_js.to_string() }
		'web/js/fs_watch.js' { runtime_asset_fs_watch_js.to_string() }
		'web/js/inject.js' { runtime_asset_inject_js.to_string() }
		'web/js/intl.js' { runtime_asset_intl_js.to_string() }
		'web/js/navigator.js' { runtime_asset_navigator_js.to_string() }
		'web/js/node_timers_promises.js' { runtime_asset_node_timers_promises_js.to_string() }
		'web/js/node_crypto.js' { runtime_asset_node_crypto_js.to_string() }
		'web/js/node_sqlite.js' { runtime_asset_node_sqlite_js.to_string() }
		'web/js/path_win32.js' { runtime_asset_path_win32_js.to_string() }
		'web/js/perf.js' { runtime_asset_perf_js.to_string() }
		'web/js/polyfill/stream.js' { runtime_asset_polyfill_stream_js.to_string() }
		'web/js/polyfill/url_pattern.js' { runtime_asset_polyfill_url_pattern_js.to_string() }
		'web/js/stream.js' { runtime_asset_stream_js.to_string() }
		'web/js/http_server.js' { runtime_asset_http_server_js.to_string() }
		'web/js/websocket.js' { runtime_asset_websocket_js.to_string() }
		'web/js/timer.js' { runtime_asset_timer_js.to_string() }
		'web/js/typed_array.js' { runtime_asset_typed_array_js.to_string() }
		'web/js/url.js' { runtime_asset_url_js.to_string() }
		'web/js/url_pattern.js' { runtime_asset_url_pattern_js.to_string() }
		'web/js/util.js' { runtime_asset_util_js.to_string() }
		'thirdparty/typescript/lib/typescript.js' {
			runtime_embedded_gzip_asset_source(runtime_asset_typescript_js_gz)!
		}
		'thirdparty/typescript/lib/vjs_ts_bootstrap.js' {
			runtime_asset_vjs_ts_bootstrap_js.to_string()
		}
		'thirdparty/typescript/lib/vjs_commonjs_detect.js' {
			runtime_asset_vjs_commonjs_detect_js.to_string()
		}
		'thirdparty/typescript/lib/vjs_ts_commonjs.js' {
			runtime_asset_vjs_ts_commonjs_js.to_string()
		}
		'thirdparty/typescript/lib/vjs_ts_resolver.js' {
			runtime_asset_vjs_ts_resolver_js.to_string()
		}
		'thirdparty/typescript/lib/vjs_ts_scan.js' { runtime_asset_vjs_ts_scan_js.to_string() }
		else { error('vjsx embedded runtime asset not found: ${rel_path}') }
	}
}

pub fn has_embedded_runtime_asset(rel_path string) bool {
	trimmed := rel_path.trim_space()
	if trimmed == '' {
		return false
	}
	runtime_embedded_asset_source(trimmed) or { return false }
	return true
}

fn (ctx &Context) resolve_runtime_asset_override_path(rel_path string) string {
	root := ctx.asset_root()
	if root == '' {
		return ''
	}
	candidate := os.join_path(root, rel_path)
	if os.exists(candidate) {
		return candidate
	}
	return ''
}

fn runtime_asset_module_name_to_rel_path(module_name string) string {
	mut name := module_name.trim_space()
	if name == '' {
		return ''
	}
	if name.starts_with(runtime_asset_module_scheme) {
		name = name[runtime_asset_module_scheme.len..]
	}
	dev_prefix := os.join_path(runtime_asset_dev_root, 'web', 'js') + os.path_separator
	if name.starts_with(dev_prefix) {
		name = 'web/js/' + name[dev_prefix.len..]
	}
	if name.starts_with('web/js/') || name.starts_with('thirdparty/typescript/lib/') {
		return normalize_runtime_module_rel_path(name) or { return '' }
	}
	return ''
}

@[unsafe]
fn context_from_c_ctx(c_ctx &C.JSContext) &Context {
	opaque := C.JS_GetContextOpaque(c_ctx)
	if isnil(opaque) {
		return unsafe { nil }
	}
	return unsafe { &Context(opaque) }
}

fn vjsx_runtime_module_normalize(ctx &C.JSContext, module_base_name &char, module_name &char, opaque voidptr) &char {
	_ := opaque
	base_name := if isnil(module_base_name) { '' } else { v_str(module_base_name) }
	name := if isnil(module_name) { '' } else { v_str(module_name) }
	normalized, normalized_ok := vjsx_normalize_try(base_name, name)
	if !normalized_ok {
		return unsafe { vjsx_null_char() }
	}
	return C.vjsx_js_strdup(ctx, normalized.str)
}

// vjsx_null_char is the null &char the module loader/normalizer return on
// failure. It must sit behind @[unsafe]: current V rejects returning a
// null &T from ordinary functions, and `C.NULL` outside an unsafe block.
@[unsafe]
fn vjsx_null_char() &char {
	return unsafe { nil }
}

// vjsx_normalize_try wraps the Result-returning normalizer for callers that
// need an early return: an unsafe block nested in an or-block does not
// parse reliably, so the failure path goes through vjsx_null_char instead.
fn vjsx_normalize_try(base_name string, module_name string) (string, bool) {
	v := normalize_runtime_module_specifier(base_name, module_name) or { return '', false }
	return v, true
}

struct RuntimeModuleSource {
	source string
	name   string
}

fn (ctx &Context) runtime_module_source(rel_path string) !RuntimeModuleSource {
	virtual_name := runtime_asset_module_name(rel_path)!
	override_path := ctx.resolve_runtime_asset_override_path(rel_path)
	if override_path != '' {
		return RuntimeModuleSource{
			source: os.read_file(override_path)!
			name:   virtual_name
		}
	}
	source := runtime_embedded_asset_source(rel_path) or {
		path := ctx.resolve_runtime_asset_path(rel_path)!
		return RuntimeModuleSource{
			source: os.read_file(path)!
			name:   virtual_name
		}
	}
	return RuntimeModuleSource{
		source: source
		name:   virtual_name
	}
}

@[unsafe]
fn vjsx_runtime_module_loader(ctx &C.JSContext, module_name &char, opaque voidptr) &C.JSModuleDef {
	name := v_str(module_name)
	owner_ctx := context_from_c_ctx(ctx)
	if !isnil(owner_ctx) {
		if bytecode := owner_ctx.bundle_module_bytecode(name) {
			mut ref := C.JSValue{}
			C.vjsx_js_read_bytecode_out(ctx, &bytecode[0], uint(bytecode.len), &ref)
			if C.JS_IsException(ref) == 1 {
				return unsafe { nil }
			}
			if C.vjsx_js_value_is_module(ref) == 0 {
				C.JS_FreeValue(ctx, ref)
				C.vjsx_js_throw_bundle_module_not_found(ctx, module_name)
				return unsafe { nil }
			}
			C.js_module_set_import_meta(ctx, ref, false, false)
			return C.vjsx_js_value_to_module_def(ref)
		}
		if source := owner_ctx.bundle_compile_source(name) {
			return owner_ctx.compile_bundle_loader_module(ctx, name, source) or {
				return unsafe { nil }
			}
		}
		if is_bundle_module_name(name) {
			C.vjsx_js_throw_bundle_module_not_found(ctx, module_name)
			return unsafe { nil }
		}
		if source := owner_ctx.take_dynamic_import_source(name) {
			mut ref := C.JSValue{}
			C.vjsx_js_eval_out(ctx, source.str, uint(source.len), name.str,
				type_module | type_compile_only, &ref)
			if C.JS_IsException(ref) == 1 {
				return unsafe { nil }
			}
			C.js_module_set_import_meta(ctx, ref, true, true)
			return C.vjsx_js_value_to_module_def(ref)
		}
	}
	rel_path := runtime_asset_module_name_to_rel_path(name)
	if rel_path == '' {
		return C.vjsx_js_module_loader(ctx, module_name, opaque)
	}
	if isnil(owner_ctx) {
		return C.vjsx_js_module_loader(ctx, module_name, opaque)
	}
	module_source := owner_ctx.runtime_module_source(rel_path) or { return unsafe { nil } }
	mut ref := C.JSValue{}
	C.vjsx_js_eval_out(ctx, module_source.source.str, uint(module_source.source.len), module_source.name.str, type_module | type_compile_only, &ref)
	if C.JS_IsException(ref) == 1 {
		return unsafe { nil }
	}
	C.js_module_set_import_meta(ctx, ref, true, true)
	return C.vjsx_js_value_to_module_def(ref)
}

pub fn (ctx &Context) resolve_runtime_asset_path(rel_path string) !string {
	trimmed := normalize_runtime_asset_path(rel_path)!
	mut roots := []string{}
	root := ctx.asset_root()
	if root != '' {
		roots << root
	}
	if runtime_asset_dev_root !in roots {
		roots << runtime_asset_dev_root
	}
	for candidate_root in roots {
		candidate := os.join_path(candidate_root, trimmed)
		if os.exists(candidate) {
			return candidate
		}
	}
	return runtime_asset_error(trimmed, if root != '' { root } else { runtime_asset_dev_root })
}

@[manualfree]
fn (ctx &Context) eval_runtime_source_custom_meta(source string, fname string, flag int, set_meta SetMeta) !Value {
	return ctx.js_eval_core(
		input:    source.str
		len:      uint(source.len)
		fname:    fname.str
		flag:     flag
		set_meta: set_meta
	)!
}

@[manualfree]
pub fn (ctx &Context) eval_runtime_file(rel_path string, args ...EvalArgs) !Value {
	flag := if args.len == 1 { args[0] as int } else { type_global }
	trimmed := normalize_runtime_asset_path(rel_path)!
	module_source := ctx.runtime_module_source(trimmed) or {
		path := ctx.resolve_runtime_asset_path(trimmed)!
		return ctx.eval_file_custom_meta(path, flag, def_set_meta)
	}
	return ctx.eval_runtime_source_custom_meta(module_source.source, module_source.name, flag, def_set_meta)
}

pub fn embedded_runtime_asset_source(rel_path string) !string {
	trimmed := normalize_runtime_asset_path(rel_path)!
	return runtime_embedded_asset_source(trimmed)!
}

pub fn embedded_runtime_asset_paths() []string {
	return [
		'web/js/abort.js',
		'web/js/blob.js',
		'web/js/buffer.js',
		'web/js/console.js',
		'web/js/crypto.js',
		'web/js/dom_runtime.js',
		'web/js/encoding.js',
		'web/js/event.js',
		'web/js/fetch.js',
		'web/js/fetch/body.js',
		'web/js/fetch/headers.js',
		'web/js/fetch/request.js',
		'web/js/fetch/response.js',
		'web/js/form_data.js',
		'web/js/fs_file_handle.js',
		'web/js/fs_watch.js',
		'web/js/inject.js',
		'web/js/intl.js',
		'web/js/navigator.js',
		'web/js/node_crypto.js',
		'web/js/node_sqlite.js',
		'web/js/node_timers_promises.js',
		'web/js/path_win32.js',
		'web/js/perf.js',
		'web/js/polyfill/stream.js',
		'web/js/polyfill/url_pattern.js',
		'web/js/stream.js',
		'web/js/websocket.js',
		'web/js/http_server.js',
		'web/js/timer.js',
		'web/js/typed_array.js',
		'web/js/url.js',
		'web/js/url_pattern.js',
		'web/js/util.js',
		'thirdparty/typescript/lib/typescript.js',
		'thirdparty/typescript/lib/vjs_ts_bootstrap.js',
		'thirdparty/typescript/lib/vjs_commonjs_detect.js',
		'thirdparty/typescript/lib/vjs_ts_commonjs.js',
		'thirdparty/typescript/lib/vjs_ts_resolver.js',
		'thirdparty/typescript/lib/vjs_ts_scan.js',
	]
}
