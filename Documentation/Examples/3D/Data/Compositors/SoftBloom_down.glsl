#version 120
// SoftBloom: half the size of the source
uniform sampler2D image;
uniform vec4 texel;      // 1 / source width, 1 / source height
varying vec2 uv;

void main()
{
  vec2 t = texel.xy;
  vec3 sum = texture2D(image, uv + vec2(-t.x, -t.y)).rgb + texture2D(image, uv + vec2(t.x, -t.y)).rgb +
             texture2D(image, uv + vec2(-t.x, t.y)).rgb + texture2D(image, uv + vec2(t.x, t.y)).rgb;
  gl_FragColor = vec4(sum * 0.25, 1.0);
}
