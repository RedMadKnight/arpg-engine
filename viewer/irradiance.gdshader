// The light that falls on bodies from around them, from the world's irradiance cube (irradiance.gd): only the
// ambient light is taken from this sky, it is never drawn.
shader_type sky;

uniform sampler2DArray faces : filter_linear, repeat_disable; // +x -x +y -y +z -z of the game's space, stored values
uniform float middle = 1.0; // the light of it that gives the plain ambient
uniform float energy = 1.0;

void sky() {
	vec3 d = vec3(EYEDIR.x, -EYEDIR.z, EYEDIR.y); // the game's +z is up
	vec3 a = abs(d);
	float face;
	vec2 at;
	if (a.x >= a.y && a.x >= a.z) {
		face = d.x > 0.0 ? 0.0 : 1.0;
		at = vec2(d.x > 0.0 ? -d.z : d.z, -d.y) / a.x;
	} else if (a.y >= a.z) {
		face = d.y > 0.0 ? 2.0 : 3.0;
		at = vec2(d.x, d.y > 0.0 ? d.z : -d.z) / a.y;
	} else {
		face = d.z > 0.0 ? 4.0 : 5.0;
		at = vec2(d.z > 0.0 ? d.x : -d.x, -d.y) / a.z;
	}
	COLOR = pow(texture(faces, vec3(at * 0.5 + 0.5, face)).rgb, vec3(2.2)) / middle * energy;
}
