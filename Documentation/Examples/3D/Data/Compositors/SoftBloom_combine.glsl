#version 120
// SoftBloom: the glow of the 4 sizes over the image
uniform sampler2D image;
uniform sampler2D glow1;
uniform sampler2D glow2;
uniform sampler2D glow3;
uniform sampler2D glow4;
uniform float BlurWeight;
uniform float OriginalImageWeight;
varying vec2 uv;

void main()
{
  vec3 color = texture2D(image, uv).rgb * OriginalImageWeight;
  // The small sizes weigh more, so a small object (a few pixels) also gets a visible halo
  vec3 glow = texture2D(glow1, uv).rgb * 1.3 + texture2D(glow2, uv).rgb * 1.0 +
              texture2D(glow3, uv).rgb * 0.8 + texture2D(glow4, uv).rgb * 0.7;
  glow = clamp(glow * BlurWeight, 0.0, 1.0);

  // The glow is added where the image is dark: a bright object keeps its colour instead of turning white
  float level = clamp(max(color.r, max(color.g, color.b)), 0.0, 1.0);
  gl_FragColor = vec4(color + glow * (1.0 - 0.85 * level), 1.0);
}
