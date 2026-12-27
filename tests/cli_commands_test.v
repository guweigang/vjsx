import json2
import os
import tests.cli_test_support

struct CliCheckDiagnosticFixture {
	importer  string
	specifier string
	phase     string
	reason    string
}

struct CliCheckResultFixture {
	ok         bool
	command    string
	entry      string
	runtime    string
	diagnostic CliCheckDiagnosticFixture
}

struct CliGraphFixture {
	entry     string
	cache_key string
	nodes     []CliGraphNodeFixture
}

struct CliGraphNodeFixture {
	path    string
	kind    string
	imports []CliGraphEdgeFixture
}

struct CliGraphEdgeFixture {
	specifier string
	phase     string
}

fn test_cli_help_and_version_commands() {
	version_output := os.execute('${cli_test_support.command(false)} --version')
	assert version_output.exit_code == 0
	assert version_output.output.trim_space().starts_with('vjsx ')
	version_command_output := os.execute('${cli_test_support.command(false)} version')
	assert version_command_output.exit_code == 0
	assert version_command_output.output == version_output.output
	help_output := os.execute('${cli_test_support.command(false)} --help')
	assert help_output.exit_code == 0
	assert help_output.output.contains('vjsx capabilities [--runtime|-r <node|script|browser>]')
	assert help_output.output.contains('vjsx install [--registry <url>] [--download-helper <path>] [--dev] [package[@version]...]')
	assert help_output.output.contains('vjsx repair [--registry <url>] [--download-helper <path>] [package...]')
	assert help_output.output.contains('Compile command:')
	assert help_output.output.contains('--entry-only          Compile one self-contained file;')
	assert help_output.output.contains('--bundle              Compile the statically reachable JS/TS/CommonJS/JSON graph')
	assert help_output.output.contains('vjsx run myapp.vjsx')
	assert help_output.output.contains('vjsx build --runtime node src/main.ts -o myapp')
	assert help_output.output.contains('Package a project bundle with the current vjsx executable.')
	assert help_output.output.contains('-o, --output <file>')
	assert help_output.output.contains('Loading preserves module.exports')
	assert help_output.output.contains('ctx.load_bytecode(bytecode)')
	assert help_output.output.contains('Load only trusted bytecode.')
	assert help_output.output.contains('Runtime profiles:')
}

fn test_cli_check_json_is_clean_and_does_not_execute_user_code() {
	output := os.execute('${cli_test_support.command(false)} check --json --module ./tests/ts_graph/main.mts')
	assert output.exit_code == 0
	assert !output.output.contains('graph ready')
	result := json2.decode[CliCheckResultFixture](output.output) or { panic(err) }
	assert result.ok
	assert result.command == 'check'
	assert result.runtime == 'node'
}

fn test_cli_inspect_json_and_resolution_diagnostic() {
	root := os.join_path(os.temp_dir(), 'vjsx_cli_inspect_${os.getpid()}')
	os.rmdir_all(root) or {}
	os.mkdir_all(root) or { panic(err) }
	defer {
		os.rmdir_all(root) or {}
	}
	entry := os.join_path(root, 'main.mjs')
	dep := os.join_path(root, 'dep.mjs')
	os.write_file(entry, 'import { value } from "./dep.mjs"; import("./lazy.mjs"); export { value };') or {
		panic(err)
	}
	os.write_file(dep, 'export const value = 42;') or { panic(err) }
	os.write_file(os.join_path(root, 'lazy.mjs'), 'export const lazy = true;') or { panic(err) }
	inspect := os.execute('${cli_test_support.command(false)} inspect --json ${entry}')
	assert inspect.exit_code == 0
	graph := json2.decode[CliGraphFixture](inspect.output) or { panic(err) }
	assert graph.entry == os.real_path(entry)
	assert graph.cache_key.len == 64
	assert graph.nodes.len == 3
	assert graph.nodes.any(it.imports.any(|edge| edge.specifier == './lazy.mjs'))

	os.write_file(entry, 'import "./missing.mjs";') or { panic(err) }
	failed := os.execute('${cli_test_support.command(false)} check --json --module ${entry}')
	assert failed.exit_code != 0
	result := json2.decode[CliCheckResultFixture](failed.output) or { panic(err) }
	assert !result.ok
	assert result.diagnostic.importer == os.real_path(entry)
	assert result.diagnostic.specifier == './missing.mjs'
	assert result.diagnostic.phase == 'filesystem'
	assert result.diagnostic.reason.contains('cannot resolve local module')
}

fn test_cli_bundle_runs_after_project_sources_are_removed() {
	root := os.join_path(os.temp_dir(), 'vjsx_cli_bundle_${os.getpid()}')
	artifact := os.join_path(os.temp_dir(), 'vjsx_cli_bundle_${os.getpid()}.vjsx')
	os.rmdir_all(root) or {}
	os.rm(artifact) or {}
	os.mkdir_all(root) or { panic(err) }
	defer {
		os.rmdir_all(root) or {}
		os.rm(artifact) or {}
	}
	os.write_file(os.join_path(root, 'main.mts'), 'import { message } from "./message.ts"; console.log(message);') or { panic(err) }
	os.write_file(os.join_path(root, 'message.ts'), 'export const message: string = "bundle-without-sources:ok";') or { panic(err) }

	compile_output := os.execute('${cli_test_support.command(false)} compile --bundle --runtime node ${os.join_path(root, 'main.mts')} -o ${artifact}')
	assert compile_output.exit_code == 0
	assert os.is_file(artifact)
	os.rmdir_all(root) or { panic(err) }

	run_output := os.execute('${cli_test_support.command(false)} run ${artifact}')
	assert run_output.exit_code == 0
	assert run_output.output.trim_space() == 'bundle-without-sources:ok'
}

fn test_cli_build_creates_self_hosted_native_app_with_embedded_bundle() {
	root := os.join_path(os.temp_dir(), 'vjsx_cli_native_app_${os.getpid()}')
	app_path := os.join_path(os.temp_dir(), 'vjsx_cli_native_app_${os.getpid()}.bin')
	os.rmdir_all(root) or {}
	os.rm(app_path) or {}
	os.mkdir_all(root) or { panic(err) }
	defer {
		os.rmdir_all(root) or {}
		os.rm(app_path) or {}
	}
	os.write_file(os.join_path(root, 'main.mts'), 'console.log("native:" + process.argv.slice(2).join(","));') or { panic(err) }
	build_output := os.execute('${cli_test_support.command(false)} build --runtime node ${os.join_path(root, 'main.mts')} -o ${app_path}')
	assert build_output.exit_code == 0
	assert os.is_file(app_path)
	os.rmdir_all(root) or { panic(err) }

	run_output := os.execute('${app_path} alpha beta')
	assert run_output.exit_code == 0
	assert run_output.output.trim_space() == 'native:alpha,beta'
}

fn test_cli_native_app_preserves_process_exit_code() {
	root := os.join_path(os.temp_dir(), 'vjsx_cli_native_exit_${os.getpid()}')
	app_path := os.join_path(os.temp_dir(), 'vjsx_cli_native_exit_${os.getpid()}.bin')
	os.rmdir_all(root) or {}
	os.rm(app_path) or {}
	os.mkdir_all(root) or { panic(err) }
	defer {
		os.rmdir_all(root) or {}
		os.rm(app_path) or {}
	}
	os.write_file(os.join_path(root, 'main.mjs'), 'process.exitCode = 7;') or { panic(err) }
	build_output := os.execute('${cli_test_support.command(false)} build --runtime node ${os.join_path(root, 'main.mjs')} -o ${app_path}')
	assert build_output.exit_code == 0
	run_output := os.execute(app_path)
	assert run_output.exit_code == 7
}

fn test_cli_env_runtime_profile_is_validated() {
	script_path := os.join_path(os.temp_dir(), 'vjsx_env_runtime_${os.getpid()}.js')
	os.write_file(script_path, 'console.log("should-not-run")') or { panic(err) }
	defer {
		os.rm(script_path) or {}
	}
	output :=
		os.execute('VJS_SCRIPT_FILE=${script_path} VJS_RUNTIME_PROFILE=unknown ${cli_test_support.command(false)}')
	assert output.exit_code != 0
	assert output.output.contains('unknown runtime profile: unknown')
	assert !output.output.contains('should-not-run')
}

fn test_cli_rejects_path_like_package_names() {
	output := os.execute('${cli_test_support.command(false)} remove ../evil')
	assert output.exit_code != 0
	assert output.output.contains('invalid package name')
}

fn test_cli_rejects_insecure_package_registry() {
	root := os.join_path(os.temp_dir(), 'vjsx_cli_registry_test_${os.getpid()}')
	os.rmdir_all(root) or {}
	os.mkdir_all(root) or { panic(err) }
	defer {
		os.rmdir_all(root) or {}
	}
	output :=
		os.execute('cd ${root} && ${cli_test_support.command(false)} install --registry http://registry.invalid example')
	assert output.exit_code != 0
	assert output.output.contains('registry URL must use https://')
}

fn test_cli_repair_and_remove_package_graph() {
	repair_root := os.join_path(os.temp_dir(), 'vjsx_cli_repair_test_${os.getpid()}')
	os.rmdir_all(repair_root) or {}
	defer {
		os.rmdir_all(repair_root) or {}
	}
	workspace_root := os.join_path(repair_root, 'packages', 'local-package')
	os.mkdir_all(workspace_root) or { panic(err) }
	os.write_file(os.join_path(repair_root, 'package.json'), '{"name":"repair-root","version":"1.0.0","workspaces":["packages/*"],"dependencies":{"local-package":"workspace:*"}}') or {
		panic(err)
	}
	os.write_file(os.join_path(repair_root, 'package-lock.json'), '{"name":"repair-root","version":"1.0.0","lockfileVersion":3,"requires":true,"packages":{"":{"name":"repair-root","version":"1.0.0","dependencies":{"local-package":"workspace:*"}},"node_modules/local-package":{"version":"1.0.0","link":true}}}') or {
		panic(err)
	}
	os.write_file(os.join_path(workspace_root, 'package.json'), '{"name":"local-package","version":"1.0.0","type":"module","exports":"./index.js"}') or {
		panic(err)
	}
	os.write_file(os.join_path(workspace_root, 'index.js'), 'export const value = 42;') or {
		panic(err)
	}
	repair_output := os.execute('cd ${repair_root} && ${cli_test_support.command(false)} repair')
	assert repair_output.exit_code == 0
	assert repair_output.output.contains('repaired 1 package(s)')
	assert os.is_link(os.join_path(repair_root, 'node_modules', 'local-package'))

	remove_root := os.join_path(os.temp_dir(), 'vjsx_cli_remove_graph_test_${os.getpid()}')
	os.rmdir_all(remove_root) or {}
	defer {
		os.rmdir_all(remove_root) or {}
	}
	for name in ['a', 'b', 'c'] {
		package_root := os.join_path(remove_root, 'node_modules', name)
		os.mkdir_all(package_root) or { panic(err) }
		os.write_file(os.join_path(package_root, 'package.json'), '{"name":"${name}","version":"1.0.0"}') or { panic(err) }
	}
	os.write_file(os.join_path(remove_root, 'package.json'), '{"name":"remove-root","version":"1.0.0","dependencies":{"a":"1.0.0","c":"1.0.0"}}') or {
		panic(err)
	}
	os.write_file(os.join_path(remove_root, 'package-lock.json'), '{"name":"remove-root","version":"1.0.0","lockfileVersion":3,"requires":true,"packages":{"":{"name":"remove-root","version":"1.0.0","dependencies":{"a":"1.0.0","c":"1.0.0"}},"node_modules/a":{"version":"1.0.0","dependencies":{"b":"1.0.0"}},"node_modules/b":{"version":"1.0.0"},"node_modules/c":{"version":"1.0.0"}}}') or {
		panic(err)
	}
	remove_output := os.execute('cd ${remove_root} && ${cli_test_support.command(false)} remove a')
	assert remove_output.exit_code == 0
	assert !os.exists(os.join_path(remove_root, 'node_modules', 'a'))
	assert !os.exists(os.join_path(remove_root, 'node_modules', 'b'))
	assert os.exists(os.join_path(remove_root, 'node_modules', 'c'))
	lock_text := os.read_file(os.join_path(remove_root, 'package-lock.json')) or { panic(err) }
	assert !lock_text.contains('node_modules/a')
	assert !lock_text.contains('node_modules/b')
	assert lock_text.contains('node_modules/c')
}

fn test_cli_capabilities_command() {
	output := os.execute('${cli_test_support.command(false)} capabilities --runtime node')
	assert output.exit_code == 0
	assert output.output.contains('runtime: node')
	assert output.output.contains('yes globalThis')
	assert output.output.contains('yes fs')
	assert output.output.contains('yes node:crypto')
	assert output.output.contains('yes crypto.subtle')
	assert output.output.contains('yes node:zlib')
	assert output.output.contains('yes node:fs/promises')
	assert output.output.contains('yes node:child_process')
	assert output.output.contains('yes timers/promises')
	assert output.output.contains('yes node:timers/promises')
	assert output.output.contains('yes path')
}

fn test_cli_ls_command_prints_dependency_tree() {
	base_dir := os.join_path(os.temp_dir(), 'vjsx_cli_ls_test_${os.getpid()}')
	os.rmdir_all(base_dir) or {}
	os.mkdir_all(os.join_path(base_dir, 'node_modules', 'a')) or { panic(err) }
	os.mkdir_all(os.join_path(base_dir, 'node_modules', 'b')) or { panic(err) }
	os.mkdir_all(os.join_path(base_dir, 'node_modules', 'c')) or { panic(err) }
	os.mkdir_all(os.join_path(base_dir, 'node_modules', 'devonly')) or { panic(err) }
	os.mkdir_all(os.join_path(base_dir, 'node_modules', 'optionalonly')) or { panic(err) }
	os.mkdir_all(os.join_path(base_dir, 'node_modules', 'peeronly')) or { panic(err) }
	os.write_file(os.join_path(base_dir, 'package.json'), '{"name":"ls-smoke","version":"1.2.3","dependencies":{"a":"1.0.0","missing":"^9.0.0"},"devDependencies":{"devonly":"4.0.0"},"optionalDependencies":{"optionalonly":"5.0.0"},"peerDependencies":{"peeronly":"6.0.0"}}') or {
		panic(err)
	}
	os.write_file(os.join_path(base_dir, 'package-lock.json'), '{"name":"ls-smoke","version":"1.2.3","lockfileVersion":3,"requires":true,"packages":{"":{"name":"ls-smoke","version":"1.2.3","dependencies":{"a":"1.0.0","missing":"^9.0.0"},"devDependencies":{"devonly":"4.0.0"},"optionalDependencies":{"optionalonly":"5.0.0"},"peerDependencies":{"peeronly":"6.0.0"}},"node_modules/a":{"version":"1.0.0","dependencies":{"b":"2.0.0","c":"3.0.0"}},"node_modules/b":{"version":"2.0.0"},"node_modules/c":{"version":"3.0.0"},"node_modules/devonly":{"version":"4.0.0"},"node_modules/optionalonly":{"version":"5.0.0"},"node_modules/peeronly":{"version":"6.0.0"}}}') or {
		panic(err)
	}
	os.write_file(os.join_path(base_dir, 'node_modules', 'a', 'package.json'), '{"name":"a","version":"1.0.0"}') or { panic(err) }
	os.write_file(os.join_path(base_dir, 'node_modules', 'b', 'package.json'), '{"name":"b","version":"2.0.0"}') or { panic(err) }
	os.write_file(os.join_path(base_dir, 'node_modules', 'c', 'package.json'), '{"name":"c","version":"3.0.0"}') or { panic(err) }
	os.write_file(os.join_path(base_dir, 'node_modules', 'devonly', 'package.json'), '{"name":"devonly","version":"4.0.0"}') or { panic(err) }
	os.write_file(os.join_path(base_dir, 'node_modules', 'optionalonly', 'package.json'), '{"name":"optionalonly","version":"5.0.0"}') or { panic(err) }
	os.write_file(os.join_path(base_dir, 'node_modules', 'peeronly', 'package.json'), '{"name":"peeronly","version":"6.0.0"}') or { panic(err) }
	all_output := os.execute('cd ${base_dir} && ${cli_test_support.command(false)} ls')
	assert all_output.exit_code == 0
	assert all_output.output.contains('ls-smoke@1.2.3 ')
	assert all_output.output.contains('├─┬ a@1.0.0')
	assert all_output.output.contains('│ ├── b@2.0.0')
	assert all_output.output.contains('│ └── c@3.0.0')
	assert all_output.output.contains('├── devonly@4.0.0')
	assert all_output.output.contains('optionalonly@5.0.0')
	assert all_output.output.contains('peeronly@6.0.0')
	assert all_output.output.contains('UNMET DEPENDENCY missing@^9.0.0')
	depth_output := os.execute('cd ${base_dir} && ${cli_test_support.command(false)} ls --depth 0')
	assert depth_output.exit_code == 0
	assert !depth_output.output.contains('b@2.0.0')
	assert !depth_output.output.contains('c@3.0.0')
	prod_output :=
		os.execute('cd ${base_dir} && ${cli_test_support.command(false)} ls --omit=dev --depth 0')
	assert prod_output.exit_code == 0
	assert prod_output.output.contains('a@1.0.0')
	assert !prod_output.output.contains('devonly@4.0.0')
	omit_optional_output :=
		os.execute('cd ${base_dir} && ${cli_test_support.command(false)} ls --omit=optional --depth 0')
	assert omit_optional_output.exit_code == 0
	assert !omit_optional_output.output.contains('optionalonly@5.0.0')
	omit_peer_output :=
		os.execute('cd ${base_dir} && ${cli_test_support.command(false)} ls --omit peer --depth 0')
	assert omit_peer_output.exit_code == 0
	assert !omit_peer_output.output.contains('peeronly@6.0.0')
	filter_output := os.execute('cd ${base_dir} && ${cli_test_support.command(false)} list a')
	assert filter_output.exit_code == 0
	assert filter_output.output.contains('└── a@1.0.0')
	assert !filter_output.output.contains('missing@^9.0.0')
	json_output :=
		os.execute('cd ${base_dir} && ${cli_test_support.command(false)} ls --json --depth 1')
	assert json_output.exit_code == 0
	assert json_output.output.contains('"name": "ls-smoke"')
	assert json_output.output.contains('"version": "1.2.3"')
	assert json_output.output.contains('"a": {')
	assert json_output.output.contains('"b": {')
	assert json_output.output.contains('"devonly": {')
	assert json_output.output.contains('"optionalonly": {')
	assert json_output.output.contains('"peeronly": {')
	assert json_output.output.contains('"dependencyType": "prod"')
	assert json_output.output.contains('"dependencyType": "dev"')
	assert json_output.output.contains('"dependencyType": "optional"')
	assert json_output.output.contains('"dependencyType": "peer"')
	assert !json_output.output.contains('"production"')
	assert json_output.output.contains('"missing": true')
	assert json_output.output.contains('"code": "ELSPROBLEMS"')
	prod_json_output :=
		os.execute('cd ${base_dir} && ${cli_test_support.command(false)} ls --depth=0 --json --omit=dev')
	assert prod_json_output.exit_code == 0
	assert prod_json_output.output.contains('"a": {')
	assert !prod_json_output.output.contains('"devonly": {')
}
