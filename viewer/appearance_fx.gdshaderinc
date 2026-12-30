// A material's FX function (its tags FX Function 0x30300, FX Val 0 and 1, FX Time; the clean-room descriptions of the
// actors' programs and of the lit gloss): sine val1 + val0 (0.5 + 0.5 sin), linear from val0 to val1, log
// val0 (1 - t^val1). Ours, from the names and the data: exp as log (the ghosts'
// look "a_dissipate" goes out by it, from 0.3 with an exponent of 0.5), random a new value between them each period,
// set val0; a time below 0 runs once from the look's switch and stays (a sine goes on by the clock).
uniform vec4 fx = vec4(0.0, 1.0, 1.0, 1.0);  // function, val0, val1, seconds
uniform float fx_since = -1.0;               // seconds since the look was put on; below 0: long ago

float fx_value(float clock) {
	int what = int(fx.x);
	if (what == 0) {
		return 1.0;
	} else if (what == 7) {
		return fx.y;
	}
	float turns = clock / max(abs(fx.w), 0.01);
	float t = fract(turns);
	if (what == 1) {
		return fx.z + fx.y * (0.5 + 0.5 * sin(6.2831853 * t));
	} else if (what == 6) {
		return mix(fx.y, fx.z, fract(sin(floor(turns) * 78.233) * 43758.5453));
	}
	if (fx.w < 0.0) {
		t = fx_since < 0.0 ? 1.0 : clamp(fx_since / -fx.w, 0.0, 1.0);
	}
	if (what == 3 || what == 4) {
		return fx.y * (1.0 - pow(t, max(fx.z, 0.001)));
	}
	return mix(fx.y, fx.z, t);
}
