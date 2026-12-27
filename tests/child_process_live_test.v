import vjsx

fn test_spawn_waits_for_a_later_write_without_blocking_timers() {
	$if windows {
		return
	}
	mut session := vjsx.new_runtime_session()
	defer { session.close() }
	ctx := session.context()
	ctx.install_node_compat(vjsx.NodeCompatConfig{ mysql: false, sqlite: false })
	entry := ctx.eval('
		import { spawn } from "node:child_process";
		globalThis.childResult = "";
		globalThis.childClosed = false;
		const child = spawn("/bin/bash", ["-c", "read -t 1 v || exit 3; printf ok; exit 0"], { stdio: "pipe" });
		child.stdout.on("data", chunk => { globalThis.childResult += chunk.toString(); });
		child.on("close", code => { globalThis.childClosed = code === 0; });
		setTimeout(() => child.stdin.write("value\\n"), 150);
	', vjsx.type_module) or { panic(err) }
	entry.free()
	session.pump_until_idle()
	closed := ctx.js_global('childClosed')
	defer { closed.free() }
	assert closed.to_bool()
	result := ctx.js_global('childResult')
	defer { result.free() }
	assert result.to_string() == 'ok'
}
