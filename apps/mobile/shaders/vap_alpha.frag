#include <flutter/runtime_effect.glsl>

// DNK Radio v6.1 — GPU Split-Alpha VAP & Luma-Key Shader (TikTok / Bigo Live style)
//
// Uniform contract for `ui.ImageFilter.shader(FragmentShader)`:
//  - u_size          (vec2)      : Auto-populated by Impeller with child texture size.
//  - u_mode          (float)     : 0.0 = Split-Alpha VAP ([RGB left | Alpha right]),
//                                  1.0 = Luma-Key transparency for dark-backdrop clips.
//  - u_texture_input (sampler2D) : Auto-populated by Impeller with VideoPlayer texture.

uniform vec2 u_size;
uniform float u_mode;
uniform sampler2D u_texture_input;

out vec4 frag_color;

void main() {
  vec2 uv = FlutterFragCoord().xy / max(u_size, vec2(1.0));

#ifdef IMPELLER_TARGET_OPENGLES
  uv.y = 1.0 - uv.y;
#endif

  if (u_mode < 0.5) {
    // True Tencent VAP Split-Alpha: Left half [0.0..0.5) = straight RGB,
    // Right half [0.5..1.0) = exact pixel alpha mask.
    if (uv.x >= 0.5) {
      frag_color = vec4(0.0);
      return;
    }
    vec4 rgb = texture(u_texture_input, uv);
    vec2 alphaUv = vec2(min(uv.x + 0.5, 0.999), uv.y);
    vec4 mask = texture(u_texture_input, alphaUv);
    float alpha = clamp((mask.r + mask.g + mask.b) / 3.0, 0.0, 1.0);
    // Slight knee cleanup removes H.264 YUV420 near-zero compression dust (< 3/255).
    alpha = smoothstep(0.015, 0.985, alpha);
    frag_color = vec4(rgb.rgb * alpha, alpha);
  } else {
    // Legacy dark-backdrop video clips: key pure black background smoothly to alpha.
    vec4 src = texture(u_texture_input, uv);
    float luma = max(src.r, max(src.g, src.b));
    float alpha = smoothstep(0.035, 0.24, luma);
    frag_color = vec4(src.rgb * alpha, alpha);
  }
}
