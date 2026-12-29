module vjsx

// RuntimeClock callbacks run synchronously on the runtime owner. Omitted
// callbacks use QuickJS's system defaults. Do not re-enter JS from a callback.
@[heap]
pub struct RuntimeClock {
pub:
	// Unix milliseconds, representable as signed 64-bit nanoseconds.
	realtime_ms RuntimeSessionNowFn = unsafe { nil }
	// Nondecreasing nanoseconds from an arbitrary origin.
	monotonic_ns fn () i64 = unsafe { nil }
	// Minutes west of UTC at the given Unix millisecond (UTC+2 is -120).
	timezone_offset fn (i64) int = unsafe { nil }
}

type ClockReadFn = fn (voidptr) i64
type ClockOffsetFn = fn (voidptr, i64) i32

fn C.vjsx_new_runtime_with_clock(voidptr, ClockReadFn, ClockReadFn, ClockOffsetFn) &C.JSRuntime

fn clock_realtime(opaque voidptr) i64 {
	clock := unsafe { &RuntimeClock(opaque) }
	return clock.realtime_ms() * 1_000_000
}

fn clock_monotonic(opaque voidptr) i64 {
	clock := unsafe { &RuntimeClock(opaque) }
	return clock.monotonic_ns()
}

fn clock_timezone_offset(opaque voidptr, ms i64) i32 {
	clock := unsafe { &RuntimeClock(opaque) }
	return i32(clock.timezone_offset(ms))
}

// Create a runtime with a clock shared by all its contexts. The runtime keeps
// the callbacks alive while QuickJS borrows the opaque pointer.
pub fn new_runtime_with_clock(config RuntimeClock) !Runtime {
	clock := &RuntimeClock{ ...config }
	mut realtime := ClockReadFn(unsafe { nil })
	mut monotonic := ClockReadFn(unsafe { nil })
	mut offset := ClockOffsetFn(unsafe { nil })
	if !isnil(clock.realtime_ms) {
		realtime = clock_realtime
	}
	if !isnil(clock.monotonic_ns) {
		monotonic = clock_monotonic
	}
	if !isnil(clock.timezone_offset) {
		offset = clock_timezone_offset
	}
	ref := C.vjsx_new_runtime_with_clock(clock, realtime, monotonic, offset)
	if isnil(ref) {
		return error('failed to create runtime with clock (requires quickjs-ng 0.19.0 or newer)')
	}
	return init_runtime(ref, clock)
}

// Create a session whose event loop defaults to the same wall clock as Date.
pub fn new_runtime_session_with_clock(clock RuntimeClock, config ContextConfig) !RuntimeSession {
	return init_runtime_session(new_runtime_with_clock(clock)!, config)
}

fn (rt Runtime) with_default_clock(config RuntimeSessionEventLoopConfig) RuntimeSessionEventLoopConfig {
	if !isnil(rt.clock) && !isnil(rt.clock.realtime_ms) && config.now_fn == runtime_session_default_now {
		return RuntimeSessionEventLoopConfig{
			...config
			now_fn: rt.clock.realtime_ms
		}
	}
	return config
}
