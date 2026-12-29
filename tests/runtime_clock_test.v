import time
import vjsx

@[heap]
struct TestClock {
mut:
	wall  i64
	ticks i64
}

fn test_runtime_clock_controls_date_performance_and_timer_jobs() {
	mut source := &TestClock{ wall: 1700000000000, ticks: 5000000 }
	mut session := vjsx.new_runtime_session_with_clock(vjsx.RuntimeClock{
		realtime_ms:     fn [source] () i64 { return source.wall }
		monotonic_ns:    fn [source] () i64 { return source.ticks }
		timezone_offset: fn (ms i64) int { return if ms == 0 { 60 } else { -120 } }
	})!
	defer { session.close() }
	assert session.now_ms() == source.wall
	session.configure_event_loop(runtime_owned_timers: true)
	ctx := session.context()
	ctx.install_timer_globals()
	initial := ctx.eval('[Date.now(), +new Date(), performance.timeOrigin, performance.now(),
		new Date().getTimezoneOffset(), new Date(0).getTimezoneOffset()].join(",")')!
	assert initial.str() == '1700000000000,1700000000000,1700000000000,0,-120,60'
	initial.free()
	setup := ctx.eval('
		globalThis.observed = "pending";
		setTimeout(async () => {
			await 0;
			observed = [Date.now(), performance.now()].join(",");
		}, 20)
	')!
	setup.free()
	assert session.next_wakeup_at()? == source.wall + 20
	source.wall += 19
	assert session.deliver_wakeup(session.wakeup_generation())! == 0
	source.wall++
	source.ticks += 1250000
	assert session.deliver_wakeup(session.wakeup_generation())! == 1
	result := ctx.js_global('observed')
	assert result.str() == '1700000000020,1.25'
	result.free()
}

fn test_explicit_event_loop_clock_overrides_only_session_time() {
	mut session := vjsx.new_runtime_session_with_clock(vjsx.RuntimeClock{
		realtime_ms: fn () i64 { return 1234 }
	})!
	defer { session.close() }
	session.configure_event_loop(now_fn: fn () i64 { return 555 })
	assert session.now_ms() == 555
	now := session.context().eval('Date.now()')!
	assert now.to_int() == 1234
	now.free()
	session.configure_event_loop(vjsx.RuntimeSessionEventLoopConfig{})
	assert session.now_ms() == 1234
}

fn test_frozen_runtime_clock_does_not_freeze_execution_deadline() {
	mut session := vjsx.new_runtime_session_with_clock(vjsx.RuntimeClock{
		realtime_ms:  fn () i64 { return 0 }
		monotonic_ns: fn () i64 { return 0 }
	})!
	defer { session.close() }
	session.set_deadline(time.now().add(30 * time.millisecond))
	session.context().eval('while (true) {}') or {
		assert session.interrupt_reason() == .deadline
		return
	}
	assert false
}

fn test_runtime_clock_drives_host_timeouts_and_is_isolated() {
	mut source := &TestClock{ wall: 100 }
	mut session := vjsx.new_runtime_session_with_clock(vjsx.RuntimeClock{
		realtime_ms: fn [source] () i64 { return source.wall }
	}, unhandled_rejection: false)!
	defer { session.close() }
	mut other := vjsx.new_runtime_session_with_clock(vjsx.RuntimeClock{
		realtime_ms: fn () i64 { return 42 }
	})!
	defer { other.close() }
	op := session.start_host_async_operation(kind: 'clock', timeout_ms: 10)!
	defer { op.promise.free() }
	source.wall += 9
	assert session.drain_host_async_events()! == 0
	source.wall++
	assert session.drain_host_async_events()! == 1
	assert op.cancel.reason() == 'host operation timed out'
	assert other.now_ms() == 42
	now := other.context().eval('Date.now()')!
	assert now.to_int() == 42
	now.free()
}
