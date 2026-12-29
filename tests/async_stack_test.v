import vjsx

fn test_async_stack_reaches_session_error_and_diagnostic() {
	mut session := vjsx.new_runtime_session(unhandled_rejection: false)
	defer { session.close() }
	setup := session.context().eval('
		async function leafTask() {
			await 0;
			throw new TypeError("async failure");
		}
		async function middleTask() { await leafTask() }
		async function entryTask() { await middleTask() }
	')!
	setup.free()
	result := session.call_global_resolved('entryTask') or {
		assert err is vjsx.JSError
		if err is vjsx.JSError {
			assert err.name == 'TypeError'
			assert err.message.contains('async failure')
			assert err.stack.contains('leafTask')
			assert err.stack.contains('middleTask')
			assert err.stack.contains('entryTask')
			diagnostic := session.last_diagnostic() or { panic('missing diagnostic') }
			assert diagnostic.message.contains(err.stack)
		}
		return
	}
	result.free()
	assert false
}

fn test_async_rejection_survives_replaced_global_promise() {
	mut session := vjsx.new_runtime_session(unhandled_rejection: false)
	defer { session.close() }
	promise := session.context().eval('
		globalThis.Promise = class Replacement {};
		async function failAfterAwait() { await 0; throw Error("rejected") }
		async function outerTask() { await failAfterAwait() }
		outerTask()
	')!
	defer { promise.free() }
	result := session.resolve_value(promise) or {
		assert err.msg().contains('rejected')
		assert err.msg().contains('outerTask')
		return
	}
	result.free()
	assert false
}
