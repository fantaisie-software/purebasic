#version 120
// SoftBloom: the bright parts of the image, at half its size
uniform sampler2D image;
uniform vec4 texel;      // 1 / source width, 1 / source height
uniform float Threshold;
varying vec2 uv;

// What is above the threshold, with the same colour. The strongest component is compared, so a pure red or blue
// glows like a white; the transition around the threshold is smooth.
vec3 bright(vec2 position)
{
  vec3 color = texture2D(image, position).rgb;
  float level = max(color.r, max(color.g, color.b));
  float knee = clamp(1.0 - Threshold, 0.0, 0.1); // Narrower near 1: nothing glows with a threshold of 1
  float soft = clamp(level - Threshold + knee, 0.0, 2.0 * knee);
  float kept = max(soft * soft / max(4.0 * knee, 0.0001), level - Threshold);
  return color * kept / (max(level, 0.0001) * max(1.0 - Threshold, 0.05));
}

void main()
{
  // 4 samples between the source pixels: small bright objects don't flicker when they move
  vec2 t = texel.xy;
  vec3 sum = bright(uv + vec2(-t.x, -t.y)) + bright(uv + vec2(t.x, -t.y)) +
             bright(uv + vec2(-t.x, t.y)) + bright(uv + vec2(t.x, t.y));
  gl_FragColor = vec4(sum * 0.25, 1.0);
}
