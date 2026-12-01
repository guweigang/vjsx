module vjsx

import os
import time

#include <fcntl.h>

$if windows {
	#include <io.h>
} $else {
	#include <unistd.h>
}

fn C._write(int, voidptr, int) int

fn C._close(int) int

fn candidate_paths(path string, roots []string) []string {
	mut candidates := []string{}
	if os.is_abs_path(path) {
		candidates << path
		return candidates
	}
	candidates << path
	for root in roots {
		candidates << os.join_path(root, path)
	}
	return candidates
}

fn fs_path_within_roots(path string, roots []string) bool {
	if path.contains('\x00') {
		return false
	}
	if roots.len == 0 {
		return true
	}
	resolved := fs_canonical_policy_path(path)
	normalized := resolved.replace('\\', '/').trim_right('/')
	for root in roots {
		root_path := if os.exists(root) { os.real_path(root) } else { os.abs_path(root) }
		normalized_root := root_path.replace('\\', '/').trim_right('/')
		if normalized == normalized_root || normalized.starts_with(normalized_root + '/') {
			return true
		}
	}
	return false
}

fn fs_canonical_policy_path(path string) string {
	mut cursor := os.abs_path(path)
	mut missing := []string{}
	for !os.exists(cursor) {
		parent := os.dir(cursor)
		if parent == cursor {
			break
		}
		missing << os.base(cursor)
		cursor = parent
	}
	mut resolved := if os.exists(cursor) { os.real_path(cursor) } else { cursor }
	for i := missing.len - 1; i >= 0; i-- {
		resolved = os.join_path(resolved, missing[i])
	}
	return resolved
}

fn readable_candidate_paths(path string, roots []string, policy HostPolicy) []string {
	if !policy.allow_fs_read || path.contains('\x00') {
		return []string{}
	}
	return candidate_paths(path, roots).filter(fs_path_within_roots(it, policy.fs_read_roots))
}

fn write_target_path(path string, roots []string) string {
	if os.is_abs_path(path) {
		return path
	}
	if roots.len > 0 {
		return os.join_path(roots[0], path)
	}
	return path
}

fn writable_target_path(path string, roots []string, policy HostPolicy) !string {
	if path.contains('\x00') {
		return error('path must not contain null bytes')
	}
	if !policy.allow_fs_write {
		return error('filesystem write access is disabled')
	}
	mut target := write_target_path(path, roots)
	if !os.is_abs_path(path) && roots.len == 0 && policy.fs_write_roots.len > 0 {
		target = os.join_path(policy.fs_write_roots[0], path)
	}
	if !fs_path_within_roots(target, policy.fs_write_roots) {
		return error('filesystem write path is not allowed: ${path}')
	}
	return target
}

fn resolve_existing_path(path string, roots []string, policy HostPolicy) !string {
	if !policy.allow_fs_read {
		return error('filesystem read access is disabled')
	}
	for candidate in readable_candidate_paths(path, roots, policy) {
		if os.exists(candidate) {
			return candidate
		}
	}
	return error('path not found: ${path}')
}

fn bool_option(value Value, key string, default_value bool) !bool {
	if value.is_undefined() || value.is_null() {
		return default_value
	}
	if !value.is_object() {
		return default_value
	}
	option := value.get(key)
	defer {
		option.free()
	}
	if option.is_undefined() || option.is_null() {
		return default_value
	}
	if !option.is_bool() {
		return error('options.${key} must be a boolean')
	}
	return option.to_bool()
}

fn string_option(value Value, key string, default_value string) !string {
	if value.is_undefined() || value.is_null() {
		return default_value
	}
	if !value.is_object() {
		return default_value
	}
	option := value.get(key)
	defer {
		option.free()
	}
	if option.is_undefined() || option.is_null() {
		return default_value
	}
	if !option.is_string() {
		return error('options.${key} must be a string')
	}
	return option.str()
}

fn fs_read_encoding(value Value) !string {
	if value.is_undefined() || value.is_null() {
		return ''
	}
	mut encoding := ''
	if value.is_string() {
		encoding = value.str().to_lower()
	} else if value.is_object() {
		option := value.get('encoding')
		defer {
			option.free()
		}
		if option.is_undefined() || option.is_null() {
			return ''
		}
		if !option.is_string() {
			return error('options.encoding must be a string')
		}
		encoding = option.str().to_lower()
	} else {
		return error('encoding options must be a string or object')
	}
	if encoding !in ['utf8', 'utf-8'] {
		return error('unsupported file encoding: ${encoding}')
	}
	return encoding
}

fn fs_write_options(value Value) !(string, int) {
	if value.is_undefined() || value.is_null() {
		return 'w', 0o666
	}
	if value.is_string() {
		encoding := value.str().to_lower()
		if encoding !in ['utf8', 'utf-8'] {
			return error('unsupported file encoding: ${encoding}')
		}
		return 'w', 0o666
	}
	if !value.is_object() {
		return error('writeFile options must be a string or object')
	}
	flag := string_option(value, 'flag', 'w')!
	if flag !in ['w', 'w+', 'wx', 'xw', 'wx+', 'xw+'] {
		return error('unsupported writeFile flag: ${flag}')
	}
	mode_value := value.get('mode')
	defer {
		mode_value.free()
	}
	if mode_value.is_undefined() || mode_value.is_null() {
		return flag, 0o666
	}
	if !mode_value.is_number() {
		return error('options.mode must be a number')
	}
	return flag, mode_value.to_int()
}

fn temp_prefix_target(prefix string, roots []string, policy HostPolicy) !string {
	if prefix.contains('\x00') {
		return error('path must not contain null bytes')
	}
	if os.is_abs_path(prefix) {
		return prefix
	}
	if prefix.contains(os.path_separator.str()) || prefix.contains('/') || prefix.contains('\\') {
		return writable_target_path(prefix, roots, policy)
	}
	target := os.join_path(os.temp_dir(), prefix)
	if !policy.allow_fs_write || !fs_path_within_roots(target, policy.fs_write_roots) {
		return error('filesystem write path is not allowed: ${prefix}')
	}
	return target
}

// Stats methods are ordinary JS closures over an immutable type snapshot.
// Creating native closures here would retain one V trampoline and its captured
// os.Stat for every stat call, even after JS has discarded the Stats object.
fn (ctx &Context) fs_stat_factory() !Value {
	mut state := ctx.host_cleanup_state
	if factory := state.fs_stat_factory { return factory }
	factory := ctx.eval('(file, directory, link) => ({ isFile: () => file, isDirectory: () => directory, isSymbolicLink: () => link })')!
	state.fs_stat_factory = factory
	ctx.register_host_cleanup(fn [factory] () { factory.free() })
	return factory
}

fn stat_object(ctx &Context, st os.Stat, path string) Value {
	factory := ctx.fs_stat_factory() or { return ctx.js_throw(ctx.js_error(message: err.msg())) }
	kind := st.get_filetype()
	obj := ctx.call(factory, kind == .regular, kind == .directory, kind == .symbolic_link) or {
		return ctx.js_throw(ctx.js_error(message: err.msg()))
	}
	obj.set('path', path)
	obj.set('size', f64(st.size))
	obj.set('mode', st.mode)
	obj.set('ino', f64(st.inode))
	obj.set('dev', f64(st.dev))
	obj.set('mtime', st.mtime)
	obj.set('mtimeMs', f64(st.mtime) * 1000)
	obj.set('ctime', st.ctime)
	obj.set('atime', st.atime)
	return obj
}

fn fs_bytes_value(ctx &Context, bytes []u8) Value {
	array_buffer := ctx.js_array_buffer(bytes)
	defer {
		array_buffer.free()
	}
	buffer := ctx.js_global('Buffer')
	defer {
		buffer.free()
	}
	from_fn := buffer.get('from')
	defer {
		from_fn.free()
	}
	return ctx.call_this(buffer, from_fn, array_buffer) or {
		ctx.js_throw(ctx.js_error(message: err.msg()))
	}
}

fn fs_write_bytes(path string, bytes []u8, mode int, exclusive bool) ! {
	fs_write_bytes_mode(path, bytes, mode, exclusive, false)!
}

fn fs_write_bytes_mode(path string, bytes []u8, mode int, exclusive bool, append bool) ! {
	fd := $if windows {
		mut flags := C._O_WRONLY | C._O_CREAT | C._O_BINARY
		flags |= if append { C._O_APPEND } else { C._O_TRUNC }
		if exclusive {
			flags |= C._O_EXCL
		}
		C._wopen(path.to_wide(), flags, mode)
	} $else {
		mut flags := C.O_WRONLY | C.O_CREAT
		flags |= if append { C.O_APPEND } else { C.O_TRUNC }
		if exclusive {
			flags |= C.O_EXCL
		}
		C.open(&char(path.str), flags, mode)
	}
	if fd < 0 {
		message := if exclusive {
			'exclusive file creation failed: ${path}'
		} else {
			'file creation failed: ${path}'
		}
		return error(message)
	}
	mut complete := false
	defer {
		$if windows {
			C._close(fd)
		} $else {
			C.close(fd)
		}
		if exclusive && !complete {
			os.rm(path) or {}
		}
	}
	mut offset := 0
	for offset < bytes.len {
		data_ptr := unsafe { &u8(bytes.data) + offset }
		written := $if windows { C._write(fd, data_ptr, bytes.len - offset) } $else { int(C.write(fd, data_ptr, uint(bytes.len - offset))) }
		if written <= 0 {
			return error('failed to write file: ${path}')
		}
		offset += written
	}
	complete = true
}

fn fs_value_to_bytes(value Value) ![]u8 {
	if value.is_string() {
		return value.str().bytes()
	}
	if value.instanceof('ArrayBuffer') {
		return value.to_bytes()
	}
	array_buffer := value.ctx.js_global('ArrayBuffer')
	defer {
		array_buffer.free()
	}
	is_view_fn := array_buffer.get('isView')
	defer {
		is_view_fn.free()
	}
	is_view := value.ctx.call_this(array_buffer, is_view_fn, value)!
	defer {
		is_view.free()
	}
	if is_view.to_bool() && !value.instanceof('DataView') {
		buffer := value.get('buffer')
		defer {
			buffer.free()
		}
		bytes := buffer.to_bytes()
		offset_value := value.get('byteOffset')
		length_value := value.get('byteLength')
		defer {
			offset_value.free()
			length_value.free()
		}
		offset := offset_value.to_int()
		length := length_value.to_int()
		return bytes[offset..offset + length].clone()
	}
	return error('write stream chunk must be a string, ArrayBuffer, or TypedArray')
}

fn fs_append_bytes(path string, bytes []u8) ! {
	mut file := os.open_append(path)!
	defer {
		file.close()
	}
	file.write(bytes)!
}

fn fs_emit_finish(ctx &Context, stream Value) ! {
	finished_value := stream.get('_vjsxFinished')
	already_finished := finished_value.to_bool()
	finished_value.free()
	if already_finished {
		return
	}
	stream.set('_vjsxFinished', true)
	listeners := stream.get('_vjsxFinishListeners')
	defer {
		listeners.free()
	}
	for i in 0 .. listeners.len() {
		callback := listeners.get(i)
		if callback.is_function() {
			ctx.call_this(stream, callback) or {}
		}
		callback.free()
	}
}

fn fs_create_write_stream(ctx &Context, roots []string, path string) !Value {
	target := writable_target_path(path, roots, ctx.capability_policy())!
	os.write_file(target, '')!
	stream := ctx.js_object()
	finish_listeners := ctx.js_array()
	on_fn := ctx.js_function_this(fn [ctx] (this Value, args []Value) Value {
		if args.len < 2 || !args[1].is_function() {
			return ctx.js_throw(ctx.js_error(
				message: 'event name and callback are required'
				name:    'TypeError'
			))
		}
		if args[0].str() != 'finish' {
			return this.dup_value()
		}
		listeners := this.get('_vjsxFinishListeners')
		listeners.set(listeners.len(), args[1])
		finished_value := this.get('_vjsxFinished')
		already_finished := finished_value.to_bool()
		finished_value.free()
		if already_finished {
			ctx.call_this(this, args[1]) or {}
		}
		listeners.free()
		return this.dup_value()
	})
	write_fn := ctx.js_function_this(fn [ctx] (this Value, args []Value) Value {
		if args.len == 0 {
			return ctx.js_throw(ctx.js_error(message: 'chunk is required', name: 'TypeError'))
		}
		closed_value := this.get('_vjsxClosed')
		is_closed := closed_value.to_bool()
		closed_value.free()
		if is_closed {
			return ctx.js_throw(ctx.js_error(message: 'write after close', name: 'Error'))
		}
		path_value := this.get('_vjsxPath')
		target := path_value.str()
		path_value.free()
		bytes := fs_value_to_bytes(args[0]) or {
			return ctx.js_throw(ctx.js_error(message: err.msg(), name: 'TypeError'))
		}
		fs_append_bytes(target, bytes) or { return ctx.js_throw(ctx.js_error(message: err.msg())) }
		return ctx.js_bool(true)
	})
	close_fn := ctx.js_function_this(fn [ctx] (this Value, args []Value) Value {
		this.set('_vjsxClosed', true)
		return ctx.js_undefined()
	})
	stream.set('_vjsxPath', target)
	stream.set('_vjsxClosed', false)
	stream.set('_vjsxFinished', false)
	stream.set('_vjsxFinishListeners', finish_listeners)
	stream.set('on', on_fn)
	stream.set('write', write_fn)
	stream.set('close', close_fn)
	finish_listeners.free()
	on_fn.free()
	write_fn.free()
	close_fn.free()
	return stream
}

// Install small `fs`/`node:fs` host modules with file and directory helpers,
// plus the promise-only `fs/promises` aliases used by modern Node packages.
pub fn (ctx &Context) install_fs_module(roots []string) {
	ctx.install_fs_module_policy(roots, host_policy_trusted())
}

// Install filesystem builtins with explicit read/write grants and roots.
pub fn (ctx &Context) install_fs_module_policy(roots []string, policy HostPolicy) {
	ctx.set_host_policy(policy)
	mut fs := ctx.js_module('fs')
	read_file := ctx.js_function(fn [ctx, roots] (args []Value) Value {
		mut read_err := ctx.js_undefined()
		promise := ctx.js_promise()
		if args.len == 0 {
			read_err = ctx.js_error(message: 'path is required', name: 'TypeError')
			unsafe {
				goto reject
			}
		}
		path := args[0].str()
		candidates := readable_candidate_paths(path, roots, ctx.capability_policy())
		for candidate in candidates {
			if os.exists(candidate) {
				bytes := os.read_bytes(candidate) or {
					read_err = ctx.js_error(message: err.msg())
					unsafe {
						goto reject
					}
					[]u8{}
				}
				encoding := if args.len > 1 {
					fs_read_encoding(args[1]) or {
						read_err = ctx.js_error(message: err.msg(), name: 'TypeError')
						unsafe {
							goto reject
						}
						''
					}
				} else {
					''
				}
				if encoding != '' {
					return promise.resolve(bytes.bytestr())
				}
				return promise.resolve(fs_bytes_value(ctx, bytes))
			}
		}
		read_err = if candidates.len > 0 {
			fs_error(ctx, 'file not found: ${path}', 'ENOENT')
		} else {
			fs_error(ctx, 'filesystem read path is not allowed: ${path}', 'EACCES')
		}
		reject:
		return promise.reject(read_err)
	})
	write_file := ctx.js_function(fn [ctx, roots] (args []Value) Value {
		mut write_err := ctx.js_undefined()
		promise := ctx.js_promise()
		if args.len < 2 {
			write_err = ctx.js_error(message: 'path and data are required', name: 'TypeError')
			unsafe {
				goto reject
			}
		}
		path := args[0].str()
		data := if args[1].is_string() {
			args[1].str().bytes()
		} else {
			fs_value_to_bytes(args[1]) or {
				write_err = ctx.js_error(message: err.msg(), name: 'TypeError')
				unsafe {
					goto reject
				}
				[]u8{}
			}
		}
		target := writable_target_path(path, roots, ctx.capability_policy()) or {
			write_err = ctx.js_error(message: err.msg())
			unsafe {
				goto reject
			}
			''
		}
		flag, mode := if args.len > 2 {
			fs_write_options(args[2]) or {
				write_err = ctx.js_error(message: err.msg(), name: 'TypeError')
				unsafe {
					goto reject
				}
				'w', 0o666
			}
		} else {
			'w', 0o666
		}
		fs_write_bytes(target, data, mode, flag.contains('x')) or {
			write_err = ctx.js_error(message: err.msg())
			unsafe {
				goto reject
			}
		}
		return promise.resolve(ctx.js_undefined())
		reject:
		return promise.reject(write_err)
	})
	exists_fn := ctx.js_function(fn [ctx, roots] (args []Value) Value {
		mut exists_err := ctx.js_undefined()
		promise := ctx.js_promise()
		if args.len == 0 {
			exists_err = ctx.js_error(message: 'path is required', name: 'TypeError')
			unsafe {
				goto reject
			}
		}
		path := args[0].str()
		for candidate in readable_candidate_paths(path, roots, ctx.capability_policy()) {
			if os.exists(candidate) {
				return promise.resolve(true)
			}
		}
		return promise.resolve(false)
		reject:
		return promise.reject(exists_err)
	})
	mkdir_fn := ctx.js_function(fn [ctx, roots] (args []Value) Value {
		mut mkdir_err := ctx.js_undefined()
		promise := ctx.js_promise()
		if args.len == 0 {
			mkdir_err = ctx.js_error(message: 'path is required', name: 'TypeError')
			unsafe {
				goto reject
			}
		}
		path := args[0].str()
		target := writable_target_path(path, roots, ctx.capability_policy()) or {
			mkdir_err = ctx.js_error(message: err.msg())
			unsafe {
				goto reject
			}
			''
		}
		os.mkdir_all(target) or {
			mkdir_err = ctx.js_error(message: err.msg())
			unsafe {
				goto reject
			}
		}
		if args.len > 1 && args[1].is_object() {
			mode_value := args[1].get('mode')
			if mode_value.is_number() {
				os.chmod(target, mode_value.to_int()) or {
					mode_value.free()
					mkdir_err = ctx.js_error(message: err.msg())
					unsafe {
						goto reject
					}
				}
			}
			mode_value.free()
		}
		return promise.resolve(ctx.js_undefined())
		reject:
		return promise.reject(mkdir_err)
	})
	readdir_fn := ctx.js_function(fn [ctx, roots] (args []Value) Value {
		mut readdir_err := ctx.js_undefined()
		promise := ctx.js_promise()
		if args.len == 0 {
			readdir_err = ctx.js_error(message: 'path is required', name: 'TypeError')
			unsafe {
				goto reject
			}
		}
		path := args[0].str()
		candidates := readable_candidate_paths(path, roots, ctx.capability_policy())
		for candidate in candidates {
			if os.exists(candidate) && os.is_dir(candidate) {
				with_types := if args.len > 1 {
					bool_option(args[1], 'withFileTypes', false) or {
						return promise.reject(fs_error(ctx, err.msg(), 'ERR_INVALID_ARG_TYPE'))
					}
				} else {
					false
				}
				entries := fs_dir_entries(ctx, candidate, with_types) or {
					readdir_err = ctx.js_error(message: err.msg())
					unsafe {
						goto reject
					}
					ctx.js_undefined()
				}
				return promise.resolve(entries)
			}
		}
		readdir_err = ctx.js_error(message: 'directory not found: ${path}', name: 'Error')
		reject:
		return promise.reject(readdir_err)
	})
	rm_fn := ctx.js_function(fn [ctx, roots] (args []Value) Value {
		mut rm_err := ctx.js_undefined()
		promise := ctx.js_promise()
		if args.len == 0 {
			rm_err = ctx.js_error(message: 'path is required', name: 'TypeError')
			unsafe {
				goto reject
			}
		}
		path := args[0].str()
		recursive := if args.len > 1 && args[1].is_bool() {
			args[1].to_bool()
		} else if args.len > 1 {
			bool_option(args[1], 'recursive', false) or { return promise.reject(fs_error(ctx, err.msg(), 'ERR_INVALID_ARG_TYPE')) }
		} else {
			false
		}
		force := if args.len > 1 {
			bool_option(args[1], 'force', false) or { return promise.reject(fs_error(ctx, err.msg(), 'ERR_INVALID_ARG_TYPE')) }
		} else {
			false
		}
		target := writable_target_path(path, roots, ctx.capability_policy()) or {
			rm_err = ctx.js_error(message: err.msg())
			unsafe {
				goto reject
			}
			''
		}
		if recursive {
			os.rmdir_all(target) or {
				rm_err = ctx.js_error(message: err.msg())
				unsafe {
					goto reject
				}
			}
		} else {
			os.rm(target) or {
				if force && !os.exists(target) {
					return promise.resolve(ctx.js_undefined())
				}
				rm_err = ctx.js_error(message: err.msg())
				unsafe {
					goto reject
				}
			}
		}
		return promise.resolve(ctx.js_undefined())
		reject:
		return promise.reject(rm_err)
	})
	stat_fn := ctx.js_function(fn [ctx, roots] (args []Value) Value {
		mut stat_err := ctx.js_undefined()
		promise := ctx.js_promise()
		if args.len == 0 {
			stat_err = ctx.js_error(message: 'path is required', name: 'TypeError')
			unsafe {
				goto reject
			}
		}
		path := args[0].str()
		for candidate in readable_candidate_paths(path, roots, ctx.capability_policy()) {
			if os.exists(candidate) {
				st := os.stat(candidate) or {
					stat_err = ctx.js_error(message: err.msg())
					unsafe {
						goto reject
					}
					os.Stat{}
				}
				return promise.resolve(stat_object(ctx, st, candidate))
			}
		}
		stat_err = fs_error(ctx, 'path not found: ${path}', 'ENOENT')
		reject:
		return promise.reject(stat_err)
	})
	lstat_fn := ctx.js_function(fn [ctx, roots] (args []Value) Value {
		promise := ctx.js_promise()
		if args.len == 0 {
			return promise.reject(ctx.js_error(message: 'path is required', name: 'TypeError'))
		}
		path := args[0].str()
		candidates := readable_candidate_paths(path, roots, ctx.capability_policy())
		for candidate in candidates {
			st := os.lstat(candidate) or { continue }
			return promise.resolve(stat_object(ctx, st, candidate))
		}
		return promise.reject(if candidates.len == 0 {
			fs_error(ctx, 'filesystem read path is not allowed: ${path}', 'EACCES')
		} else {
			fs_error(ctx, 'path not found: ${path}', 'ENOENT')
		})
	})
	chmod_fn := ctx.js_function(fn [ctx, roots] (args []Value) Value {
		promise := ctx.js_promise()
		if args.len < 2 {
			return promise.reject(ctx.js_error(
				message: 'path and mode are required'
				name:    'TypeError'
			))
		}
		target := writable_target_path(args[0].str(), roots, ctx.capability_policy()) or {
			return promise.reject(ctx.js_error(message: err.msg()))
		}
		mode := if args[1].is_number() { args[1].to_int() } else { args[1].str().int() }
		os.chmod(target, mode) or { return promise.reject(ctx.js_error(message: err.msg())) }
		return promise.resolve(ctx.js_undefined())
	})
	copy_file_fn := ctx.js_function(fn [ctx, roots] (args []Value) Value {
		mut copy_err := ctx.js_undefined()
		promise := ctx.js_promise()
		if args.len < 2 {
			copy_err = ctx.js_error(
				message: 'source and destination are required'
				name:    'TypeError'
			)
			unsafe {
				goto reject
			}
		}
		src := args[0].str()
		dst := args[1].str()
		mut src_target := ''
		for candidate in readable_candidate_paths(src, roots, ctx.capability_policy()) {
			if os.exists(candidate) {
				src_target = candidate
				break
			}
		}
		if src_target == '' {
			copy_err = ctx.js_error(message: 'source not found: ${src}', name: 'Error')
			unsafe {
				goto reject
			}
		}
		dst_target := writable_target_path(dst, roots, ctx.capability_policy()) or {
			copy_err = ctx.js_error(message: err.msg())
			unsafe {
				goto reject
			}
			''
		}
		os.cp(src_target, dst_target) or {
			copy_err = ctx.js_error(message: err.msg())
			unsafe {
				goto reject
			}
		}
		return promise.resolve(ctx.js_undefined())
		reject:
		return promise.reject(copy_err)
	})
	read_file_sync := ctx.js_function(fn [ctx, roots] (args []Value) Value {
		if args.len == 0 {
			return ctx.js_throw(ctx.js_error(message: 'path is required', name: 'TypeError'))
		}
		target := resolve_existing_path(args[0].str(), roots, ctx.capability_policy()) or {
			return ctx.js_throw(ctx.js_error(message: err.msg(), name: 'Error'))
		}
		bytes := os.read_bytes(target) or { return ctx.js_throw(ctx.js_error(message: err.msg())) }
		encoding := if args.len > 1 {
			fs_read_encoding(args[1]) or {
				return ctx.js_throw(ctx.js_error(message: err.msg(), name: 'TypeError'))
			}
		} else {
			''
		}
		if encoding != '' {
			return ctx.js_string(bytes.bytestr())
		}
		return fs_bytes_value(ctx, bytes)
	})
	write_file_sync := ctx.js_function(fn [ctx, roots] (args []Value) Value {
		if args.len < 2 {
			return ctx.js_throw(ctx.js_error(
				message: 'path and data are required'
				name:    'TypeError'
			))
		}
		target := writable_target_path(args[0].str(), roots, ctx.capability_policy()) or {
			return ctx.js_throw(ctx.js_error(message: err.msg()))
		}
		data := if args[1].is_string() {
			args[1].str().bytes()
		} else {
			fs_value_to_bytes(args[1]) or {
				return ctx.js_throw(ctx.js_error(message: err.msg(), name: 'TypeError'))
			}
		}
		flag, mode := if args.len > 2 {
			fs_write_options(args[2]) or {
				return ctx.js_throw(ctx.js_error(message: err.msg(), name: 'TypeError'))
			}
		} else {
			'w', 0o666
		}
		fs_write_bytes(target, data, mode, flag.contains('x')) or {
			return ctx.js_throw(ctx.js_error(message: err.msg()))
		}
		return ctx.js_undefined()
	})
	exists_sync := ctx.js_function(fn [ctx, roots] (args []Value) Value {
		if args.len == 0 {
			return ctx.js_bool(false)
		}
		for candidate in readable_candidate_paths(args[0].str(), roots, ctx.capability_policy()) {
			if os.exists(candidate) {
				return ctx.js_bool(true)
			}
		}
		return ctx.js_bool(false)
	})
	mkdir_sync := ctx.js_function(fn [ctx, roots] (args []Value) Value {
		if args.len == 0 {
			return ctx.js_throw(ctx.js_error(message: 'path is required', name: 'TypeError'))
		}
		recursive := if args.len > 1 {
			bool_option(args[1], 'recursive', false) or {
				return ctx.js_throw(ctx.js_error(message: err.msg(), name: 'TypeError'))
			}
		} else {
			false
		}
		target := writable_target_path(args[0].str(), roots, ctx.capability_policy()) or {
			return ctx.js_throw(ctx.js_error(message: err.msg()))
		}
		if recursive {
			os.mkdir_all(target) or { return ctx.js_throw(ctx.js_error(message: err.msg())) }
		} else {
			os.mkdir(target) or { return ctx.js_throw(ctx.js_error(message: err.msg())) }
		}
		return ctx.js_undefined()
	})
	mkdtemp_sync := ctx.js_function(fn [ctx, roots] (args []Value) Value {
		if args.len == 0 {
			return ctx.js_throw(ctx.js_error(message: 'prefix is required', name: 'TypeError'))
		}
		base_prefix := temp_prefix_target(args[0].str(), roots, ctx.capability_policy()) or {
			return ctx.js_throw(ctx.js_error(message: err.msg()))
		}
		target := '${base_prefix}${os.getpid()}-${time.now().unix_micro()}'
		os.mkdir_all(target) or { return ctx.js_throw(ctx.js_error(message: err.msg())) }
		return ctx.js_string(target)
	})
	readdir_sync := ctx.js_function(fn [ctx, roots] (args []Value) Value {
		if args.len == 0 {
			return ctx.js_throw(ctx.js_error(message: 'path is required', name: 'TypeError'))
		}
		target := resolve_existing_path(args[0].str(), roots, ctx.capability_policy()) or {
			return ctx.js_throw(ctx.js_error(message: err.msg(), name: 'Error'))
		}
		entries := os.ls(target) or { return ctx.js_throw(ctx.js_error(message: err.msg())) }
		arr := ctx.js_array()
		for i, entry in entries {
			arr.set(i, entry)
		}
		return arr
	})
	rm_sync := ctx.js_function(fn [ctx, roots] (args []Value) Value {
		if args.len == 0 {
			return ctx.js_throw(ctx.js_error(message: 'path is required', name: 'TypeError'))
		}
		recursive := if args.len > 1 {
			bool_option(args[1], 'recursive', false) or {
				return ctx.js_throw(ctx.js_error(message: err.msg(), name: 'TypeError'))
			}
		} else {
			false
		}
		force := if args.len > 1 {
			bool_option(args[1], 'force', false) or {
				return ctx.js_throw(ctx.js_error(message: err.msg(), name: 'TypeError'))
			}
		} else {
			false
		}
		target := writable_target_path(args[0].str(), roots, ctx.capability_policy()) or {
			return ctx.js_throw(ctx.js_error(message: err.msg()))
		}
		if recursive {
			os.rmdir_all(target) or {
				if force && !os.exists(target) {
					return ctx.js_undefined()
				}
				return ctx.js_throw(ctx.js_error(message: err.msg()))
			}
		} else {
			os.rm(target) or {
				if force && !os.exists(target) {
					return ctx.js_undefined()
				}
				return ctx.js_throw(ctx.js_error(message: err.msg()))
			}
		}
		return ctx.js_undefined()
	})
	stat_sync := ctx.js_function(fn [ctx, roots] (args []Value) Value {
		if args.len == 0 {
			return ctx.js_throw(ctx.js_error(message: 'path is required', name: 'TypeError'))
		}
		target := resolve_existing_path(args[0].str(), roots, ctx.capability_policy()) or {
			return ctx.js_throw(ctx.js_error(message: err.msg(), name: 'Error'))
		}
		st := os.stat(target) or { return ctx.js_throw(ctx.js_error(message: err.msg())) }
		return stat_object(ctx, st, target)
	})
	copy_file_sync := ctx.js_function(fn [ctx, roots] (args []Value) Value {
		if args.len < 2 {
			return ctx.js_throw(ctx.js_error(
				message: 'source and destination are required'
				name:    'TypeError'
			))
		}
		src := resolve_existing_path(args[0].str(), roots, ctx.capability_policy()) or {
			return ctx.js_throw(ctx.js_error(message: err.msg(), name: 'Error'))
		}
		dst := writable_target_path(args[1].str(), roots, ctx.capability_policy()) or {
			return ctx.js_throw(ctx.js_error(message: err.msg()))
		}
		os.cp(src, dst) or { return ctx.js_throw(ctx.js_error(message: err.msg())) }
		return ctx.js_undefined()
	})
	chmod_sync := ctx.js_function(fn [ctx, roots] (args []Value) Value {
		if args.len < 2 {
			return ctx.js_throw(ctx.js_error(
				message: 'path and mode are required'
				name:    'TypeError'
			))
		}
		target := writable_target_path(args[0].str(), roots, ctx.capability_policy()) or {
			return ctx.js_throw(ctx.js_error(message: err.msg()))
		}
		mode := if args[1].is_number() { args[1].to_int() } else { args[1].str().int() }
		os.chmod(target, mode) or { return ctx.js_throw(ctx.js_error(message: err.msg())) }
		return ctx.js_undefined()
	})
	create_write_stream := ctx.js_function(fn [ctx, roots] (args []Value) Value {
		if args.len == 0 {
			return ctx.js_throw(ctx.js_error(message: 'path is required', name: 'TypeError'))
		}
		stream := fs_create_write_stream(ctx, roots, args[0].str()) or {
			return ctx.js_throw(ctx.js_error(message: err.msg()))
		}
		return stream
	})
	rename_fn := ctx.js_function(fn [ctx, roots] (args []Value) Value {
		mut rename_err := ctx.js_undefined()
		promise := ctx.js_promise()
		if args.len < 2 {
			rename_err = ctx.js_error(
				message: 'source and destination are required'
				name:    'TypeError'
			)
			unsafe {
				goto reject
			}
		}
		src := args[0].str()
		dst := args[1].str()
		mut src_target := ''
		for candidate in readable_candidate_paths(src, roots, ctx.capability_policy()) {
			if os.exists(candidate) {
				src_target = candidate
				break
			}
		}
		if src_target == '' {
			rename_err = ctx.js_error(message: 'source not found: ${src}', name: 'Error')
			unsafe {
				goto reject
			}
		}
		dst_target := writable_target_path(dst, roots, ctx.capability_policy()) or {
			rename_err = ctx.js_error(message: err.msg())
			unsafe {
				goto reject
			}
			''
		}
		os.mv(src_target, dst_target) or {
			rename_err = ctx.js_error(message: err.msg())
			unsafe {
				goto reject
			}
		}
		return promise.resolve(ctx.js_undefined())
		reject:
		return promise.reject(rename_err)
	})
	read_json_fn := ctx.js_function(fn [ctx, roots] (args []Value) Value {
		mut read_err := ctx.js_undefined()
		promise := ctx.js_promise()
		if args.len == 0 {
			read_err = ctx.js_error(message: 'path is required', name: 'TypeError')
			unsafe {
				goto reject
			}
		}
		path := args[0].str()
		candidates := readable_candidate_paths(path, roots, ctx.capability_policy())
		for candidate in candidates {
			if os.exists(candidate) {
				text := os.read_file(candidate) or {
					read_err = ctx.js_error(message: err.msg())
					unsafe {
						goto reject
					}
					''
				}
				return promise.resolve(ctx.json_parse(text))
			}
		}
		read_err = ctx.js_error(message: 'file not found: ${path}', name: 'Error')
		reject:
		return promise.reject(read_err)
	})
	write_json_fn := ctx.js_function(fn [ctx, roots] (args []Value) Value {
		mut write_err := ctx.js_undefined()
		promise := ctx.js_promise()
		if args.len < 2 {
			write_err = ctx.js_error(message: 'path and value are required', name: 'TypeError')
			unsafe {
				goto reject
			}
		}
		path := args[0].str()
		target := writable_target_path(path, roots, ctx.capability_policy()) or {
			write_err = ctx.js_error(message: err.msg())
			unsafe {
				goto reject
			}
			''
		}
		data := args[1].json_stringify()
		os.write_file(target, data) or {
			write_err = ctx.js_error(message: err.msg())
			unsafe {
				goto reject
			}
		}
		return promise.resolve(ctx.js_undefined())
		reject:
		return promise.reject(write_err)
	})
	fs.export('readFile', read_file)
	fs.export('writeFile', write_file)
	fs.export('exists', exists_fn)
	fs.export('mkdir', mkdir_fn)
	fs.export('readdir', readdir_fn)
	fs.export('rm', rm_fn)
	fs.export('stat', stat_fn)
	fs.export('lstat', lstat_fn)
	fs.export('chmod', chmod_fn)
	fs.export('copyFile', copy_file_fn)
	fs.export('readFileSync', read_file_sync)
	fs.export('writeFileSync', write_file_sync)
	fs.export('existsSync', exists_sync)
	fs.export('mkdirSync', mkdir_sync)
	fs.export('mkdtempSync', mkdtemp_sync)
	fs.export('readdirSync', readdir_sync)
	fs.export('rmSync', rm_sync)
	fs.export('statSync', stat_sync)
	fs.export('copyFileSync', copy_file_sync)
	fs.export('chmodSync', chmod_sync)
	fs.export('createWriteStream', create_write_stream)
	watch_fn := ctx.fs_watch_export(roots) or { panic(err) }
	fs.export('watch', watch_fn)
	fs.export('rename', rename_fn)
	fs.export('readJson', read_json_fn)
	fs.export('writeJson', write_json_fn)
	default_obj := ctx.js_object()
	constants := fs_constants(ctx)
	fs.export('constants', constants)
	default_obj.set('constants', constants)
	default_obj.set('readFile', read_file)
	default_obj.set('writeFile', write_file)
	default_obj.set('exists', exists_fn)
	default_obj.set('mkdir', mkdir_fn)
	default_obj.set('readdir', readdir_fn)
	default_obj.set('rm', rm_fn)
	default_obj.set('stat', stat_fn)
	default_obj.set('lstat', lstat_fn)
	default_obj.set('chmod', chmod_fn)
	default_obj.set('copyFile', copy_file_fn)
	default_obj.set('readFileSync', read_file_sync)
	default_obj.set('writeFileSync', write_file_sync)
	default_obj.set('existsSync', exists_sync)
	default_obj.set('mkdirSync', mkdir_sync)
	default_obj.set('mkdtempSync', mkdtemp_sync)
	default_obj.set('readdirSync', readdir_sync)
	default_obj.set('rmSync', rm_sync)
	default_obj.set('statSync', stat_sync)
	default_obj.set('copyFileSync', copy_file_sync)
	default_obj.set('chmodSync', chmod_sync)
	default_obj.set('createWriteStream', create_write_stream)
	default_obj.set('watch', watch_fn)
	default_obj.set('rename', rename_fn)
	default_obj.set('readJson', read_json_fn)
	default_obj.set('writeJson', write_json_fn)
	descriptors := ctx.fs_descriptor_exports(roots)
	for name in ['openSync', 'writeSync', 'fsyncSync', 'closeSync', 'renameSync'] {
		value := descriptors.get(name)
		fs.export(name, value)
		default_obj.set(name, value)
		value.free()
	}
	descriptors.free()
	fs.export_default(default_obj)
	fs.create()
	mut node_fs := ctx.js_module('node:fs')
	for name in ['readFile', 'writeFile', 'exists', 'mkdir', 'readdir', 'rm', 'stat', 'lstat',
		'chmod', 'copyFile', 'readFileSync', 'writeFileSync', 'existsSync', 'mkdirSync', 'mkdtempSync',
		'readdirSync', 'rmSync', 'statSync', 'copyFileSync', 'chmodSync', 'createWriteStream',
		'watch', 'rename', 'readJson', 'writeJson', 'openSync', 'writeSync', 'fsyncSync', 'closeSync',
		'constants', 'renameSync'] {
		node_fs.export(name, fs.get(name))
	}
	node_fs.export_default(default_obj)
	node_fs.create()

	mut promises_obj := ctx.js_object()
	extras := ctx.fs_promise_extra_exports(roots) or { panic(err) }
	extra_names := ['access', 'appendFile', 'mkdtemp', 'open', 'opendir', 'realpath']
	for name in extra_names {
		extra := extras.get(name)
		promises_obj.set(name, extra)
		extra.free()
	}
	promises_obj.set('constants', constants)
	statfs_fn := ctx.fs_statfs_export(roots)
	promises_obj.set('statfs', statfs_fn)
	for name in ['readFile', 'writeFile', 'exists', 'mkdir', 'readdir', 'rm', 'stat', 'lstat',
		'chmod', 'copyFile', 'rename', 'readJson', 'writeJson'] {
		promises_obj.set(name, fs.get(name))
	}
	for module_name in ['fs/promises', 'node:fs/promises'] {
		mut promises_mod := ctx.js_module(module_name)
		for name in extra_names {
			extra := extras.get(name)
			promises_mod.export(name, extra)
			extra.free()
		}
		promises_mod.export('constants', constants)
		promises_mod.export('statfs', statfs_fn)
		for name in ['readFile', 'writeFile', 'exists', 'mkdir', 'readdir', 'rm', 'stat', 'lstat',
			'chmod', 'copyFile', 'rename', 'readJson', 'writeJson'] {
			promises_mod.export(name, fs.get(name))
		}
		promises_mod.export_default(promises_obj)
		promises_mod.create()
	}
	statfs_fn.free()
	extras.free()
	constants.free()
	promises_obj.free()
	default_obj.free()
	read_file.free()
	write_file.free()
	exists_fn.free()
	mkdir_fn.free()
	readdir_fn.free()
	rm_fn.free()
	stat_fn.free()
	lstat_fn.free()
	chmod_fn.free()
	copy_file_fn.free()
	read_file_sync.free()
	write_file_sync.free()
	exists_sync.free()
	mkdir_sync.free()
	mkdtemp_sync.free()
	readdir_sync.free()
	rm_sync.free()
	stat_sync.free()
	copy_file_sync.free()
	chmod_sync.free()
	create_write_stream.free()
	watch_fn.free()
	rename_fn.free()
	read_json_fn.free()
	write_json_fn.free()
}
