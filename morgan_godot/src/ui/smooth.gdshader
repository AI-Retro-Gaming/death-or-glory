// The modern look (GraphicsMode.gd): pictures in the pixels of the original get smooth outlines at the resolution of
// the window, by the rules of the xBR filter: where an edge runs through a corner of a pixel, that corner takes the
// colour of the other side; the raster of two colours that stands for a third one becomes that one. Pictures that are
// finer than the pixels they stand for (OwnPictures.gd) and letters (BookFont.gd) are drawn as they are.
shader_type canvas_item;

const vec3 WEIGHT = vec3(0.299, 0.587, 0.114);

varying vec4 tint;

void vertex() {
	tint = COLOR;
}

float dist(vec4 a, vec4 b) {
	vec3 d = abs(a.rgb * a.a - b.rgb * b.a);
	return dot(d, WEIGHT) + 0.5 * max(d.r, max(d.g, d.b)) + 2.0 * abs(a.a - b.a);
}

bool same(vec4 a, vec4 b) {
	return dist(a, b) < 0.06;
}

// A pixel of the picture. In a raster, where its four neighbours have one other, not too different colour, it takes
// half of that.
vec4 pixel(sampler2D picture, ivec2 at, ivec2 low, ivec2 high) {
	at = clamp(at, low, high);
	vec4 e = texelFetch(picture, at, 0);
	vec4 a = texelFetch(picture, clamp(at + ivec2(1, 0), low, high), 0);
	vec4 b = texelFetch(picture, clamp(at - ivec2(1, 0), low, high), 0);
	vec4 c = texelFetch(picture, clamp(at + ivec2(0, 1), low, high), 0);
	vec4 d = texelFetch(picture, clamp(at - ivec2(0, 1), low, high), 0);
	bool raster = same(a, b) && same(c, d) && same(a, c) && dist(e, a) < 0.45 && a.a == e.a;
	return raster ? mix(e, a, 0.5) : e;
}

void fragment() {
	vec2 cells = 1.0 / TEXTURE_PIXEL_SIZE;
	float detail = float(textureSize(TEXTURE, 0).x) * TEXTURE_PIXEL_SIZE.x;
	vec2 at = UV * cells;
	bool is_enlarged = max(fwidth(at).x, fwidth(at).y) < 0.9;
	if (detail > 0.0 && detail < 1.5 && is_enlarged) {
		ivec2 low = ivec2(floor(REGION_RECT.xy * cells + 0.01));
		ivec2 high = ivec2(ceil((REGION_RECT.xy + REGION_RECT.zw) * cells - 0.01)) - 1;
		ivec2 cell = clamp(ivec2(floor(at)), low, high);
		vec2 inside = at - vec2(cell);
		float soft = clamp(0.75 * length(fwidth(at)), 0.02, 0.7);
		vec4 e = pixel(TEXTURE, cell, low, high);
		vec4 color = e;
		// The same rule for the four corners, turned by 90 degrees each time.
		ivec2 right = ivec2(1, 0);
		ivec2 down = ivec2(0, 1);
		for (int corner = 0; corner < 4; corner++) {
			vec2 p = inside - 0.5;
			p = vec2(dot(p, vec2(right)), dot(p, vec2(down))) + 0.5;
			if (p.x + p.y > 0.9) {
				vec4 f = pixel(TEXTURE, cell + right, low, high);
				vec4 h = pixel(TEXTURE, cell + down, low, high);
				if (!same(e, f) && !same(e, h)) {
					vec4 b = pixel(TEXTURE, cell - down, low, high);
					vec4 d = pixel(TEXTURE, cell - right, low, high);
					vec4 c = pixel(TEXTURE, cell + right - down, low, high);
					vec4 g = pixel(TEXTURE, cell - right + down, low, high);
					vec4 i = pixel(TEXTURE, cell + right + down, low, high);
					vec4 f4 = pixel(TEXTURE, cell + right * 2, low, high);
					vec4 i4 = pixel(TEXTURE, cell + right * 2 + down, low, high);
					vec4 h5 = pixel(TEXTURE, cell + down * 2, low, high);
					vec4 i5 = pixel(TEXTURE, cell + down * 2 + right, low, high);
					float along = dist(e, c) + dist(e, g) + dist(i, h5) + dist(i, f4) + 4.0 * dist(h, f);
					float across = dist(h, d) + dist(h, i5) + dist(f, i4) + dist(f, b) + 4.0 * dist(e, i);
					bool edge = (!same(f, b) && !same(f, c)) || (!same(h, d) && !same(h, g))
						|| (same(e, i) && ((!same(f, f4) && !same(f, i4)) || (!same(h, h5) && !same(h, i5))))
						|| same(e, g) || same(e, c);
					if (along < across && edge) {
						float shallow = dist(f, g);
						float steep = dist(h, c);
						float share = smoothstep(1.5 - soft, 1.5 + soft, p.x + p.y);
						if (2.0 * shallow <= steep && !same(e, g) && !same(d, g)) {
							share = max(share, smoothstep(1.0 - soft, 1.0 + soft, p.y + 0.5 * p.x));
						}
						if (shallow >= 2.0 * steep && !same(e, c) && !same(b, c)) {
							share = max(share, smoothstep(2.0 - 2.0 * soft, 2.0 + 2.0 * soft, p.y + 2.0 * p.x));
						}
						vec4 other = dist(e, f) <= dist(e, h) ? f : h;
						// Transparent pixels have no colour of their own.
						if (other.a == 0.0) {
							other.rgb = e.rgb;
						} else if (color.a == 0.0) {
							color.rgb = other.rgb;
						}
						color = mix(color, other, share);
					}
				}
			}
			ivec2 turned = -right;
			right = down;
			down = turned;
		}
		COLOR = color * tint;
	}
}
