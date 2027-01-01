## A Lua 5.1 bytecode interpreter for the game's scripts (our own, from the Lua 5.1 instruction set; the
## chunks come parsed by D3Game.script_info, after d3sno luachunk.py). Enough of Lua for the scripts:
## every opcode, closures with upvalues, varargs, tables, and host functions (Callables) that may
## suspend the running thread (Hydra.Wait and the like), so a script's handler runs as a thread that
## the host resumes later.
##
## Values: nil = null, booleans, numbers as float, strings as String, tables as LuaTable, Lua
## functions as LuaClosure, host functions as Callable taking (args: Array) and returning an Array of
## results, or a Suspend to stop the thread until the host resumes it.
extends RefCounted

const MOVE := 0
const LOADK := 1
const LOADBOOL := 2
const LOADNIL := 3
const GETUPVAL := 4
const GETGLOBAL := 5
const GETTABLE := 6
const SETGLOBAL := 7
const SETUPVAL := 8
const SETTABLE := 9
const NEWTABLE := 10
const SELF := 11
const ADD := 12
const SUB := 13
const MUL := 14
const DIV := 15
const MOD := 16
const POW := 17
const UNM := 18
const NOT := 19
const LEN := 20
const CONCAT := 21
const JMP := 22
const EQ := 23
const LT := 24
const LE := 25
const TEST := 26
const TESTSET := 27
const CALL := 28
const TAILCALL := 29
const RETURN := 30
const FORLOOP := 31
const FORPREP := 32
const TFORLOOP := 33
const SETLIST := 34
const CLOSE := 35
const CLOSURE := 36
const VARARG := 37
const VARARG_NEEDS_ARG := 4  # a function's vararg flag: it reads `arg`, not `...`
const FIELDS_PER_FLUSH := 50
const MAX_STEPS := 200000  # instructions per resume: a runaway loop stops the thread


class LuaTable:
	extends RefCounted
	var hash := {}
	var fallback := Callable()  # key -> value for a key the table lacks (the host's Hydra table)

	static func key(k: Variant) -> Variant:
		if k is float and is_equal_approx(k, roundf(k)) and absf(k) < 1e15:
			return int(k)
		return k

	func get_value(k: Variant) -> Variant:
		var kk: Variant = LuaTable.key(k)
		if not hash.has(kk) and fallback.is_valid():
			return fallback.call(k)
		return hash.get(kk)

	func set_value(k: Variant, v: Variant) -> void:
		var kk: Variant = LuaTable.key(k)
		if v == null:
			hash.erase(kk)
		else:
			hash[kk] = v

	var sized := 0  # made with this many places (the table `arg`): its length, holes before the last and all

	func border() -> int:
		if sized > 0 and hash.has(sized):
			return sized
		var n := 0
		while hash.has(n + 1):
			n += 1
		return n


class UpVal:
	extends RefCounted
	var regs: Array
	var index: int
	var closed := false
	var value: Variant

	func read() -> Variant:
		return value if closed else regs[index]

	func write(v: Variant) -> void:
		if closed:
			value = v
		else:
			regs[index] = v

	func close() -> void:
		if not closed:
			value = regs[index]
			closed = true
			regs = []


class LuaClosure:
	extends RefCounted
	var proto: Dictionary
	var upvals: Array = []


## A host function's answer that stops the thread; the host resumes it with resume(thread, results).
class Suspend:
	extends RefCounted
	var reason := ""
	var seconds := 0.0
	func _init(why := "", wait := 0.0) -> void:
		reason = why
		seconds = wait


class Frame:
	extends RefCounted
	var closure: LuaClosure
	var regs: Array = []
	var pc := 0
	var varargs: Array = []
	var top := 0            # after a multiple-result call or VARARG: one past the last value
	var open: Array = []    # UpVals over these registers
	var ret_to := -1        # where the caller wants the results (register), -1: the thread's result
	var ret_count := 0      # how many it wants, -1 all


class LuaThread:
	extends RefCounted
	var frames: Array = []
	var done := false
	var failed := ""
	var results: Array = []
	var suspended: Suspend = null
	var resume_at := -1     # where a host call's results go when resumed (register in the top frame)
	var resume_count := 0
	var name := ""


var globals := LuaTable.new()
var errors: Array[String] = []


## The machine will run no more: its tables and functions, which hold one another (and so would stay for good),
## let go of each other. `keep`: tables shared with other machines, left as they are.
func release(keep: Array = []) -> void:
	var left: Array = [globals]
	while not left.is_empty():
		var v: Variant = left.pop_back()
		if v is LuaTable:
			if keep.any(func(k: Variant) -> bool: return is_same(k, v)):
				continue
			var t := v as LuaTable
			left.append_array(t.hash.values())
			t.hash = {}
			t.fallback = Callable()
		elif v is LuaClosure:
			var f := v as LuaClosure
			for u: UpVal in f.upvals:
				left.append(u.value if u.closed else null)
				if not u.closed:
					left.append_array(u.regs)
				u.value = null
				u.regs = []
				u.closed = true
			f.upvals = []


func _init() -> void:
	globals.set_value("_G", globals)
	globals.set_value("type", func(a: Array) -> Array: return [type_name(_arg(a, 0))])
	globals.set_value("tostring", func(a: Array) -> Array: return [to_text(_arg(a, 0))])
	globals.set_value("tonumber", func(a: Array) -> Array:
		var v: Variant = _arg(a, 0)
		if v is float:
			return [v]
		if v is String and (v as String).is_valid_float():
			return [(v as String).to_float()]
		return [null])
	globals.set_value("print", func(a: Array) -> Array:
		print("lua: ", " ".join(a.map(func(x: Variant) -> String: return to_text(x))))
		return [])
	# (gives back what it is given; one that fails does not end the script: ours)
	globals.set_value("assert", func(a: Array) -> Array: return a)
	globals.set_value("next", func(a: Array) -> Array: return lua_next(_arg(a, 0), _arg(a, 1)))
	globals.set_value("pairs", func(a: Array) -> Array: return [globals.get_value("next"), _arg(a, 0), null])
	globals.set_value("ipairs", func(a: Array) -> Array:
		var it := func(b: Array) -> Array:
			var i := float(_arg(b, 1)) + 1.0
			var t: Variant = _arg(b, 0)
			var v: Variant = (t as LuaTable).get_value(i) if t is LuaTable else null
			return [null] if v == null else [i, v]
		return [it, _arg(a, 0), 0.0])
	globals.set_value("unpack", func(a: Array) -> Array:
		var t: Variant = _arg(a, 0)
		var out := []
		if t is LuaTable:
			for i in range(1, (t as LuaTable).border() + 1):
				out.append((t as LuaTable).get_value(i))
		return out)
	globals.set_value("select", func(a: Array) -> Array:
		var n: Variant = _arg(a, 0)
		if n is String and n == "#":
			return [float(a.size() - 1)]
		return a.slice(int(n)))
	var math := LuaTable.new()
	math.set_value("floor", func(a: Array) -> Array: return [floorf(float(_arg(a, 0)))])
	math.set_value("ceil", func(a: Array) -> Array: return [ceilf(float(_arg(a, 0)))])
	math.set_value("abs", func(a: Array) -> Array: return [absf(float(_arg(a, 0)))])
	math.set_value("sqrt", func(a: Array) -> Array: return [sqrt(float(_arg(a, 0)))])
	math.set_value("min", func(a: Array) -> Array: return [a.reduce(func(x: Variant, y: Variant) -> float: return minf(float(x), float(y)))])
	math.set_value("max", func(a: Array) -> Array: return [a.reduce(func(x: Variant, y: Variant) -> float: return maxf(float(x), float(y)))])
	math.set_value("random", func(a: Array) -> Array:
		if a.is_empty():
			return [randf()]
		if a.size() == 1:
			return [float(randi_range(1, int(a[0])))]
		return [float(randi_range(int(a[0]), int(a[1])))])
	# the rest the power scripts use (Lua 5.1 math: pow, the angles in radians, mod as fmod)
	math.set_value("pow", func(a: Array) -> Array: return [pow(float(_arg(a, 0)), float(_arg(a, 1)))])
	math.set_value("cos", func(a: Array) -> Array: return [cos(float(_arg(a, 0)))])
	math.set_value("sin", func(a: Array) -> Array: return [sin(float(_arg(a, 0)))])
	math.set_value("tan", func(a: Array) -> Array: return [tan(float(_arg(a, 0)))])
	math.set_value("rad", func(a: Array) -> Array: return [deg_to_rad(float(_arg(a, 0)))])
	math.set_value("deg", func(a: Array) -> Array: return [rad_to_deg(float(_arg(a, 0)))])
	math.set_value("fmod", func(a: Array) -> Array: return [fmod(float(_arg(a, 0)), float(_arg(a, 1)))])
	math.set_value("mod", math.get_value("fmod"))
	math.set_value("pi", PI)
	math.set_value("huge", INF)
	globals.set_value("math", math)
	var tbl := LuaTable.new()
	tbl.set_value("insert", func(a: Array) -> Array:
		var t: LuaTable = a[0]
		if a.size() >= 3:
			var pos := int(a[1])
			for i in range(t.border(), pos - 1, -1):
				t.set_value(i + 1, t.get_value(i))
			t.set_value(pos, a[2])
		else:
			t.set_value(t.border() + 1, a[1])
		return [])
	tbl.set_value("remove", func(a: Array) -> Array:
		var t: LuaTable = a[0]
		var n := t.border()
		var pos := int(a[1]) if a.size() > 1 and a[1] != null else n
		var v: Variant = t.get_value(pos)
		for i in range(pos, n):
			t.set_value(i, t.get_value(i + 1))
		t.set_value(n, null)
		return [v])
	tbl.set_value("getn", func(a: Array) -> Array:
		if not _arg(a, 0) is LuaTable:
			_fail("bad argument to 'getn' (table expected, got %s)" % type_name(_arg(a, 0)))
			return [0.0]
		return [float((a[0] as LuaTable).border())])
	globals.set_value("table", tbl)
	var strings := LuaTable.new()
	strings.set_value("format", func(a: Array) -> Array: return [_format(a)])
	strings.set_value("len", func(a: Array) -> Array: return [float(String(a[0]).length())])
	strings.set_value("lower", func(a: Array) -> Array: return [String(a[0]).to_lower()])
	strings.set_value("upper", func(a: Array) -> Array: return [String(a[0]).to_upper()])
	strings.set_value("sub", func(a: Array) -> Array:
		var s := String(a[0])
		var i := int(_arg(a, 1)) if _arg(a, 1) != null else 1
		var j := int(_arg(a, 2)) if _arg(a, 2) != null else -1
		if i < 0:
			i = s.length() + i + 1
		if j < 0:
			j = s.length() + j + 1
		i = maxi(i, 1)
		return [s.substr(i - 1, maxi(j - i + 1, 0))])
	globals.set_value("string", strings)


static func _arg(a: Array, i: int) -> Variant:
	return a[i] if i < a.size() else null


static func truthy(v: Variant) -> bool:
	return not (v == null or (v is bool and not v))


static func type_name(v: Variant) -> String:
	if v == null:
		return "nil"
	if v is bool:
		return "boolean"
	if v is float or v is int:
		return "number"
	if v is String:
		return "string"
	if v is LuaTable:
		return "table"
	if v is LuaClosure or v is Callable:
		return "function"
	return "userdata"


static func to_text(v: Variant) -> String:
	if v == null:
		return "nil"
	if v is bool:
		return "true" if v else "false"
	if v is float:
		if is_equal_approx(v, roundf(v)) and absf(v) < 1e15:
			return str(int(v))
		return String.num(v, 14)
	if v is String:
		return v
	return "%s: %x" % [type_name(v), (v as Object).get_instance_id() if v is Object else 0]


static func _format(a: Array) -> String:
	var fmt := String(a[0])
	var out := ""
	var k := 1
	var i := 0
	while i < fmt.length():
		var ch := fmt[i]
		if ch == "%" and i + 1 < fmt.length():
			var j := i + 1
			while j < fmt.length() and "-+ #0123456789.".contains(fmt[j]):
				j += 1
			var spec := fmt.substr(i, j - i + 1)
			var conv := fmt[j]
			if conv == "%":
				out += "%"
			elif conv == "s":
				out += spec.replace("s", "s") % to_text(_arg(a, k))
				k += 1
			elif conv in ["d", "i"]:
				out += spec.replace(conv, "d") % int(_arg(a, k))
				k += 1
			else:
				out += spec % float(_arg(a, k))
				k += 1
			i = j + 1
			continue
		out += ch
		i += 1
	return out


func lua_next(t: Variant, k: Variant) -> Array:
	if not t is LuaTable:
		return [null]
	var keys: Array = (t as LuaTable).hash.keys()
	var at := 0
	if k != null:
		at = keys.find(LuaTable.key(k)) + 1
		if at == 0:
			return [null]
	if at >= keys.size():
		return [null]
	var key: Variant = keys[at]
	return [float(key) if key is int else key, (t as LuaTable).hash[key]]


## A closure over a parsed function (script_info's "chunk") with no upvalues: the chunk's main.
func load_chunk(chunk: Dictionary) -> LuaClosure:
	var cl := LuaClosure.new()
	cl.proto = chunk
	return cl


## A thread that calls a function with arguments; run it with resume().
func start(fn: Variant, args: Array, name := "") -> LuaThread:
	var th := LuaThread.new()
	th.name = name
	if fn is Callable:
		var r: Variant = (fn as Callable).call(args)
		if r is Suspend:
			th.suspended = r
		else:
			th.results = r if r is Array else []
			th.done = true
		return th
	if not fn is LuaClosure:
		th.done = true
		th.failed = "attempt to call a %s value" % type_name(fn)
		return th
	th.frames.append(_frame(fn, args, -1, -1))
	return th


## Runs a thread until it ends or a host function suspends it. `results` answer that host call.
func resume(th: LuaThread, results: Array = []) -> void:
	if th.done:
		return
	if th.suspended != null:
		th.suspended = null
		if th.frames.is_empty():
			th.done = true
			th.results = results
			return
		_place(th.frames.back(), th.resume_at, th.resume_count, results)
	_run(th)


func _frame(cl: LuaClosure, args: Array, ret_to: int, ret_count: int) -> Frame:
	var f := Frame.new()
	f.closure = cl
	var p: Dictionary = cl.proto
	var size := int(p["max_stack"]) + 2
	f.regs.resize(size)
	var params := int(p["params"])
	for i in mini(params, args.size()):
		f.regs[i] = args[i]
	if args.size() > params:
		f.varargs = args.slice(params)
	if int(p.get("vararg", 0)) & VARARG_NEEDS_ARG:  # (Lua 5.1: the further arguments as the local table `arg`)
		var extra := LuaTable.new()
		for i in f.varargs.size():
			extra.set_value(float(i + 1), f.varargs[i])
		extra.sized = f.varargs.size()
		extra.set_value("n", float(f.varargs.size()))
		f.regs[params] = extra
	f.ret_to = ret_to
	f.ret_count = ret_count
	return f


## Puts call results into a frame: count -1 places them all and sets top.
func _place(f: Frame, at: int, count: int, results: Array) -> void:
	if count < 0:
		if f.regs.size() < at + results.size() + 1:
			f.regs.resize(at + results.size() + 1)
		for i in results.size():
			f.regs[at + i] = results[i]
		f.top = at + results.size()
		return
	for i in count:
		f.regs[at + i] = results[i] if i < results.size() else null


func _rk(f: Frame, k: Array, x: int) -> Variant:
	return k[x & 0xFF] if x & 0x100 else f.regs[x]


func index(obj: Variant, key: Variant) -> Variant:
	if obj is LuaTable:
		return (obj as LuaTable).get_value(key)
	if obj is String:
		return (globals.get_value("string") as LuaTable).get_value(key)
	return null


func _close_from(f: Frame, level: int) -> void:
	var keep: Array = []
	for u: UpVal in f.open:
		if u.index >= level:
			u.close()
		else:
			keep.append(u)
	f.open = keep


func _upval(f: Frame, index_: int) -> UpVal:
	for u: UpVal in f.open:
		if u.index == index_:
			return u
	var u := UpVal.new()
	u.regs = f.regs
	u.index = index_
	f.open.append(u)
	return u


static func _num(v: Variant) -> float:
	if v is float or v is int:
		return float(v)
	if v is String and (v as String).is_valid_float():
		return (v as String).to_float()
	return NAN


static func _equal(a: Variant, b: Variant) -> bool:
	if (a is float or a is int) and (b is float or b is int):
		return float(a) == float(b)
	if typeof(a) != typeof(b):
		return false
	return a == b


func _less(a: Variant, b: Variant, or_equal: bool) -> bool:
	if (a is float or a is int) and (b is float or b is int):
		return float(a) <= float(b) if or_equal else float(a) < float(b)
	if a is String and b is String:
		return a <= b if or_equal else a < b
	_fail("attempt to compare %s with %s" % [type_name(a), type_name(b)])
	return false


var _error := ""


func _fail(message: String) -> void:
	if _error.is_empty():
		_error = message


func _run(th: LuaThread) -> void:
	var steps := 0
	_error = ""
	while not th.frames.is_empty():
		var f: Frame = th.frames.back()
		var p: Dictionary = f.closure.proto
		var code: PackedInt64Array = p["code"]
		var k: Array = p["constants"]
		if f.pc >= code.size():
			_fail("ran past the end of a function")
		if not _error.is_empty():
			_abort(th, _error)
			return
		steps += 1
		if steps > MAX_STEPS:
			_abort(th, "too many instructions (a loop that does not end)")
			return
		var i: int = code[f.pc]
		f.pc += 1
		var op := i & 0x3F
		var a := (i >> 6) & 0xFF
		var c := (i >> 14) & 0x1FF
		var b := (i >> 23) & 0x1FF
		var bx := (i >> 14) & 0x3FFFF
		var r := f.regs
		match op:
			MOVE:
				r[a] = r[b]
			LOADK:
				r[a] = k[bx]
			LOADBOOL:
				r[a] = b != 0
				if c != 0:
					f.pc += 1
			LOADNIL:
				for x in range(a, b + 1):
					r[x] = null
			GETUPVAL:
				r[a] = (f.closure.upvals[b] as UpVal).read()
			GETGLOBAL:
				r[a] = globals.get_value(k[bx])
			GETTABLE:
				if r[b] == null:  # (asked first: the field may go into the table's own register)
					_fail("attempt to index a nil value (field %s)" % to_text(_rk(f, k, c)))
				r[a] = index(r[b], _rk(f, k, c))
			SETGLOBAL:
				globals.set_value(k[bx], r[a])
			SETUPVAL:
				(f.closure.upvals[b] as UpVal).write(r[a])
			SETTABLE:
				if r[a] is LuaTable:
					(r[a] as LuaTable).set_value(_rk(f, k, b), _rk(f, k, c))
				else:
					_fail("attempt to index a %s value" % type_name(r[a]))
			NEWTABLE:
				r[a] = LuaTable.new()
			SELF:
				var obj: Variant = r[b]
				r[a + 1] = obj
				r[a] = index(obj, _rk(f, k, c))
			ADD, SUB, MUL, DIV, MOD, POW:
				var x := _num(_rk(f, k, b))
				var y := _num(_rk(f, k, c))
				if is_nan(x) or is_nan(y):
					_fail("attempt to perform arithmetic on a non-number")
				match op:
					ADD: r[a] = x + y
					SUB: r[a] = x - y
					MUL: r[a] = x * y
					DIV: r[a] = x / y if y != 0.0 else (INF if x > 0.0 else (-INF if x < 0.0 else NAN))
					MOD: r[a] = x - floorf(x / y) * y if y != 0.0 else NAN
					POW: r[a] = pow(x, y)
			UNM:
				r[a] = -_num(r[b])
			NOT:
				r[a] = not truthy(r[b])
			LEN:
				if r[b] is String:
					r[a] = float(String(r[b]).length())
				elif r[b] is LuaTable:
					r[a] = float((r[b] as LuaTable).border())
				else:
					_fail("attempt to get length of a %s value" % type_name(r[b]))
			CONCAT:
				var s := ""
				for x in range(b, c + 1):
					if not (r[x] is String or r[x] is float or r[x] is int):
						_fail("attempt to concatenate a %s value" % type_name(r[x]))
					s += to_text(r[x])
				r[a] = s
			JMP:
				f.pc += bx - 131071
			EQ:
				if _equal(_rk(f, k, b), _rk(f, k, c)) != (a != 0):
					f.pc += 1
			LT:
				if _less(_rk(f, k, b), _rk(f, k, c), false) != (a != 0):
					f.pc += 1
			LE:
				if _less(_rk(f, k, b), _rk(f, k, c), true) != (a != 0):
					f.pc += 1
			TEST:
				if truthy(r[a]) != (c != 0):
					f.pc += 1
			TESTSET:
				if truthy(r[b]) == (c != 0):
					r[a] = r[b]
				else:
					f.pc += 1
			CALL, TAILCALL:
				var fn: Variant = r[a]
				var last := (a + b) if b != 0 else f.top
				var args := r.slice(a + 1, last)
				var want := c - 1
				if op == TAILCALL:
					want = -1
				if fn is Callable:
					var res: Variant = (fn as Callable).call(args)
					if res is Suspend:
						th.suspended = res
						th.resume_at = a
						th.resume_count = want
						if op == TAILCALL:
							_finish(th, f, [], true)  # its results go to the caller on resume
						return
					var out: Array = res if res is Array else []
					if op == TAILCALL:
						_finish(th, f, out, false)
					else:
						_place(f, a, want, out)
				elif fn is LuaClosure:
					if op == TAILCALL:
						_close_from(f, 0)
						th.frames.pop_back()
						th.frames.append(_frame(fn, args, f.ret_to, f.ret_count))
					else:
						th.frames.append(_frame(fn, args, a, want))
				else:
					_fail("attempt to call a %s value" % type_name(fn))
			RETURN:
				var last := (a + b - 1) if b != 0 else f.top
				_finish(th, f, r.slice(a, last), false)
				if th.done:
					return
			FORLOOP:
				var step := float(r[a + 2])
				var idx := float(r[a]) + step
				r[a] = idx
				if (step > 0.0 and idx <= float(r[a + 1])) or (step <= 0.0 and idx >= float(r[a + 1])):
					f.pc += bx - 131071
					r[a + 3] = idx
			FORPREP:
				r[a] = _num(r[a]) - _num(r[a + 2])
				f.pc += bx - 131071
			TFORLOOP:
				var it: Variant = r[a]
				var res: Array = []
				if it is Callable:
					res = (it as Callable).call([r[a + 1], r[a + 2]])
				elif it is LuaClosure:
					# a Lua iterator: run it to its end on a thread of its own (no suspension inside)
					var inner := start(it, [r[a + 1], r[a + 2]], th.name)
					_run(inner)
					if inner.failed != "":
						_fail(inner.failed)
					res = inner.results
				for x in c:
					r[a + 3 + x] = res[x] if x < res.size() else null
				if r[a + 3] != null:
					r[a + 2] = r[a + 3]
				else:
					f.pc += 1
			SETLIST:
				var count := b if b != 0 else f.top - a - 1
				var block := c
				if block == 0:
					block = code[f.pc]
					f.pc += 1
				var t: LuaTable = r[a]
				for x in range(1, count + 1):
					t.set_value(float((block - 1) * FIELDS_PER_FLUSH + x), r[a + x])
			CLOSE:
				_close_from(f, a)
			CLOSURE:
				var proto: Dictionary = (p["protos"] as Array)[bx]
				var cl := LuaClosure.new()
				cl.proto = proto
				for x in int(proto["upvalues"]):
					var pseudo: int = code[f.pc]
					f.pc += 1
					var pb := (pseudo >> 23) & 0x1FF
					if pseudo & 0x3F == MOVE:
						cl.upvals.append(_upval(f, pb))
					else:
						cl.upvals.append(f.closure.upvals[pb])
				r[a] = cl
			VARARG:
				if b == 0:
					if r.size() < a + f.varargs.size() + 1:
						r.resize(a + f.varargs.size() + 1)
					for x in f.varargs.size():
						r[a + x] = f.varargs[x]
					f.top = a + f.varargs.size()
				else:
					for x in b - 1:
						r[a + x] = f.varargs[x] if x < f.varargs.size() else null
			_:
				_fail("unknown opcode %d" % op)


## A frame returns: its results go to the caller's registers, or end the thread.
func _finish(th: LuaThread, f: Frame, results: Array, pending: bool) -> void:
	_close_from(f, 0)
	th.frames.pop_back()
	if th.frames.is_empty():
		if pending:
			th.resume_at = -1
			return
		th.done = true
		th.results = results
		return
	var caller: Frame = th.frames.back()
	if pending:
		th.resume_at = f.ret_to
		th.resume_count = f.ret_count
		return
	_place(caller, f.ret_to, f.ret_count, results)


func _abort(th: LuaThread, message: String) -> void:
	th.done = true
	th.failed = message
	th.frames.clear()
	errors.append("%s: %s" % [th.name, message])
