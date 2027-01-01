// The maps drawn from above the hero (viewer/ripple_maps.gd): the rings on the water or what parts the mist.
global uniform vec4 rings_at;  // the middle (x, z), whether the water's map and the mist's are drawn now
uniform sampler2D ring_map : filter_linear, repeat_disable, hint_default_black;
const float RINGS_WIDE = 154.0;

float ring_at(vec2 place, float on) {
	vec2 q = 0.5 + (place - rings_at.xy) / RINGS_WIDE;
	if (on < 0.5 || any(lessThan(q, vec2(0.0))) || any(greaterThan(q, vec2(1.0)))) {
		return 0.0;
	}
	return min(textureLod(ring_map, q, 0.0).r, 1.0);
}

// The rings' slope: the differences over one dot of the map to each side
vec2 ring_slope(vec2 place) {
	const float e = RINGS_WIDE / 768.0;
	return rings_at.z < 0.5 ? vec2(0.0) : vec2(
			ring_at(place + vec2(e, 0.0), rings_at.z) - ring_at(place - vec2(e, 0.0), rings_at.z),
			ring_at(place + vec2(0.0, e), rings_at.z) - ring_at(place - vec2(0.0, e), rings_at.z));
}
