module runtimejs

import os
import rand
import vjsx

fn test_verified_graph_rejects_drift_and_preexisting_output() ! {
	root := os.real_path(os.temp_dir()) + '/vjsx-verified-' + rand.ulid()
	os.mkdir(root)!
	defer { os.rmdir_all(root) or {} }
	entry := os.join_path(root, 'entry.ts')
	dep := os.join_path(root, 'dep.ts')
	os.write_file(entry, 'import { n } from "./dep"; export default n;')!
	os.write_file(dep, 'export const n: number = 1;')!
	mut compiler := vjsx.new_runtime_session(vjsx.ContextConfig{})
	defer { compiler.close() }

	ctx := compiler.context()
	graph := resolve_module_graph(ctx, entry, 'script')!
	assert graph.nodes.len == 2
	verify_runtime_module_graph(ctx, graph)!
	if _ := emit_runtime_module_graph(ctx, graph, root) {
		return error('existing directory accepted')
	} else {
		assert err.msg().contains('fresh output')
	}
	os.write_file(dep, 'export const n: number = 2;')!
	mut rejected := false
	verify_runtime_module_graph(ctx, graph) or {
		rejected = true
		assert err.msg().contains('source changed')
	}
	assert rejected
	if _ := emit_runtime_module_graph(ctx, graph, os.join_path(root, 'output')) {
		return error('changed source accepted')
	} else {
		assert err.msg().contains('source changed')
	}
	os.write_file(dep, 'export const n: number = 1;')!
	config := os.join_path(root, 'tsconfig.json')
	os.write_file(config, '{"compilerOptions":{"target":"ES2020"}}')!
	if _ := emit_runtime_module_graph(ctx, graph, os.join_path(root, 'config-added')) {
		return error('new configuration accepted')
	} else {
		assert err.msg().contains('configuration path changed')
	}
	configured := resolve_module_graph(ctx, entry, 'script')!
	os.write_file(config, '{"compilerOptions":{"target":"ES2022"}}')!
	if _ := emit_runtime_module_graph(ctx, configured, os.join_path(root, 'config-edited')) {
		return error('changed configuration accepted')
	} else {
		assert err.msg().contains('configuration changed')
	}
}

fn test_emit_preserves_verified_resolution_when_another_candidate_appears() ! {
	root := os.real_path(os.temp_dir()) + '/vjsx-verified-' + rand.ulid()
	os.mkdir(root)!
	defer { os.rmdir_all(root) or {} }
	entry := os.join_path(root, 'entry.ts')
	os.write_file(entry, 'import { label } from "./dep"; export default label;')!
	js := os.join_path(root, 'dep.js')
	ts := os.join_path(root, 'dep.ts')
	os.write_file(js, 'export const label = "approved";')!
	mut compiler := vjsx.new_runtime_session(vjsx.ContextConfig{})
	defer { compiler.close() }

	ctx := compiler.context()
	graph := resolve_module_graph(ctx, entry, 'script')!
	assert graph.nodes.any(it.path == js)
	legacy := build_runtime_module_entry(ctx, entry, true, os.join_path(root, 'legacy'))!
	os.write_file(ts, 'export const label: string = "later";')!
	next_graph := resolve_module_graph(ctx, entry, 'script')!
	assert next_graph.nodes.any(it.path == ts)
	assert next_graph.cache_key != graph.cache_key
	emitted := emit_runtime_module_graph(ctx, graph, os.join_path(root, 'verified'))!
	assert os.read_file(emitted)! == os.read_file(legacy)!
	assert os.read_file(os.join_path(os.dir(emitted), 'dep.js'))!.contains('approved')
}
