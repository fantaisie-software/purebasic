#version 120
// SoftBloom: a 9 pixels Gaussian blur in one direction, with 5 samples (the linear filtering reads 2 pixels at once)
uniform sampler2D image;
uniform vec4 texel;      // 1 / source width, 1 / source height
uniform vec2 direction;  // (1, 0) or (0, 1)
varying vec2 uv;

void main()
{
  vec2 step = direction * texel.xy;
  vec3 sum = texture2D(image, uv).rgb * 0.227027;
  sum += (texture2D(image, uv + step * 1.384615).rgb + texture2D(image, uv - step * 1.384615).rgb) * 0.316216;
  sum += (texture2D(image, uv + step * 3.230769).rgb + texture2D(image, uv - step * 3.230769).rgb) * 0.070270;
  gl_FragColor = vec4(sum, 1.0);
}
