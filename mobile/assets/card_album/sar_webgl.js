/* Native WebGL1 3D SAR Memorial Card Renderer (ES2017 + GLSL ES 1.00).
 * Interactive spring-damper physics: drag or tap to physically pull the 3D character
 * off the card plane and past the outer border, with elastic snap-back + gyro control.
 */
(function (global) {
  "use strict";

  var HoloPack = (global.HoloPack = global.HoloPack || {});

  var VS_SRC = [
    "attribute vec2 a_pos;",
    "void main() {",
    "  gl_Position = vec4(a_pos, 0.0, 1.0);",
    "}"
  ].join("\n");

  var FS_SRC = [
    "#ifdef GL_FRAGMENT_PRECISION_HIGH",
    "precision highp float;",
    "#else",
    "precision mediump float;",
    "#endif",
    "",
    "uniform vec2 u_res;",
    "uniform vec2 u_cardSize;",
    "uniform float u_dCam;",
    "uniform float u_time;",
    "uniform float u_yaw;",
    "uniform float u_pitch;",
    "uniform float u_hoverY;",
    "uniform float u_fade;",
    "uniform float u_popAmt;",
    "uniform float u_popPull;",
    "uniform vec2 u_charPull;",
    "uniform float u_cardScale;",
    "uniform vec2 u_gyroVel;",
    "uniform int u_holoPattern;",
    "uniform int u_materialPreset;",
    "uniform int u_lightingPreset;",
    "uniform int u_bgMode;",
    "uniform int u_breakoutOn;",
    "uniform vec3 u_studioCol;",
    "uniform vec2 u_astroCenter;",
    "uniform mat3 u_R;",
    "uniform mat3 u_RT;",
    "uniform vec4 u_glints[15];",
    "uniform int u_glintCount;",
    "",
    "uniform vec3 u_edgeBase;",
    "uniform vec3 u_edgeSpec;",
    "uniform vec3 u_metalTint;",
    "uniform vec3 u_auraCol;",
    "uniform vec3 u_sandCol1;",
    "uniform vec3 u_sandCol2;",
    "uniform vec3 u_seqCol0;",
    "uniform vec3 u_seqCol1;",
    "uniform vec3 u_seqCol2;",
    "uniform vec3 u_seqCol3;",
    "uniform vec3 u_partCol1;",
    "uniform vec3 u_partCol2;",
    "",
    "uniform int u_propEnabled;",
    "uniform vec2 u_propTip;",
    "uniform vec3 u_propTint;",
    "uniform float u_propGain;",
    "uniform int u_motifKind;",
    "uniform vec4 u_faceLock;",
    "",
    "uniform sampler2D u_bg;",
    "uniform sampler2D u_mid;",
    "uniform sampler2D u_fg;",
    "uniform sampler2D u_map;",
    "uniform sampler2D u_spec;",
    "",
    "const float PI = 3.14159265;",
    "",
    "float hash12(vec2 p) {",
    "  vec3 p3 = fract(vec3(p.xyx) * 0.1031);",
    "  p3 += dot(p3, p3.yzx + 33.33);",
    "  return fract((p3.x + p3.y) * p3.z);",
    "}",
    "",
    "vec3 hash32(vec2 p) {",
    "  vec3 p3 = fract(vec3(p.xyx) * vec3(0.1031, 0.1030, 0.0973));",
    "  p3 += dot(p3, p3.yxz + 33.33);",
    "  return fract((p3.xxy + p3.yzz) * p3.zyx);",
    "}",
    "",
    "float sdRoundedBox(vec2 p, vec2 b, float r) {",
    "  vec2 q = abs(p) - b + r;",
    "  return length(max(q, 0.0)) + min(max(q.x, q.y), 0.0) - r;",
    "}",
    "",
    "vec3 spectral(float phase) {",
    "  float p = phase * 2.0 * PI;",
    "  return 0.5 + 0.5 * cos(p + vec3(0.0, 2.0944, 4.1888));",
    "}",
    "",
    "vec2 planeUV(float zPlane, vec3 oLoc, vec3 dLoc, float cw, float ch) {",
    "  float dz = abs(dLoc.z) < 1e-4 ? -1e-4 : dLoc.z;",
    "  float tp = (zPlane - oLoc.z) / dz;",
    "  vec2 p = oLoc.xy + tp * dLoc.xy;",
    "  float comp = u_dCam / (u_dCam - zPlane);",
    "  return vec2(0.5) + (p * comp) / vec2(cw, ch);",
    "}",
    "",
    "vec2 applyCharPullUV(vec2 uv) {",
    "  float sc = 1.0 + 0.085 * max(0.0, u_popPull);",
    "  vec2 anchor = vec2(0.5, 0.86);",
    "  return anchor + (uv - anchor - u_charPull) / sc;",
    "}",
    "",
    "vec3 evalCrackedIce(vec2 uv, vec3 halfVec, float tiltShift) {",
    "  vec2 g = uv * vec2(10.0, 13.0);",
    "  vec2 cell = floor(g);",
    "  float d1 = 8.0;",
    "  float d2 = 8.0;",
    "  vec2 bestId = cell;",
    "  for (int dy = -1; dy <= 1; dy++) {",
    "    for (int dx = -1; dx <= 1; dx++) {",
    "      vec2 nc = cell + vec2(float(dx), float(dy));",
    "      vec3 r = hash32(nc + 31.7);",
    "      vec2 pt = nc + 0.14 + 0.72 * r.xy;",
    "      float d = length(g - pt);",
    "      if (d < d1) {",
    "        d2 = d1;",
    "        d1 = d;",
    "        bestId = nc;",
    "      } else if (d < d2) {",
    "        d2 = d;",
    "      }",
    "    }",
    "  }",
    "  vec3 rCell = hash32(bestId * 2.13 + 19.4);",
    "  vec2 nXY = (rCell.xy * 2.0 - 1.0) * 0.72;",
    "  vec3 nLoc = normalize(vec3(nXY, sqrt(max(0.12, 1.0 - dot(nXY, nXY)))));",
    "  vec3 nW = normalize(u_R * nLoc);",
    "  float ndh = clamp(abs(dot(nW, halfVec)), 0.0, 1.0);",
    "  float spec = pow(ndh, 7.5);",
    "  float flash = smoothstep(0.32, 0.88, spec);",
    "  float edge = exp(-pow((d2 - d1) / 0.036, 2.0)) * (0.28 + 0.85 * spec);",
    "  vec3 prism = spectral(rCell.z * 2.4 + tiltShift * 1.9 + 0.45 * ndh);",
    "  return prism * (0.08 + 0.92 * flash) + vec3(0.98, 0.99, 1.0) * (edge * 0.58 + pow(ndh, 24.0) * 0.55);",
    "}",
    "",
    "vec3 evalHoloPattern(vec2 uv, int patId, float tiltShift, vec3 halfVec, float aspect) {",
    "  vec2 dAstro = (uv - u_astroCenter) * vec2(1.0, aspect);",
    "  float safeAtanX = (abs(dAstro.x) + abs(dAstro.y) < 1e-4) ? 1.0 : dAstro.x;",
    "  float angA = atan(dAstro.y, safeAtanX);",
    "  float radA = length(dAstro);",
    "  if (patId == 1) {",
    "    vec2 g = uv * vec2(9.0, 12.0);",
    "    vec2 tid = floor(g);",
    "    vec2 tf = fract(g);",
    "    float tileMask = smoothstep(0.0, 0.08, tf.x) * smoothstep(0.0, 0.08, 1.0 - tf.x)",
    "                   * smoothstep(0.0, 0.08, tf.y) * smoothstep(0.0, 0.08, 1.0 - tf.y);",
    "    float cph = hash12(tid + 7.13);",
    "    float sh = pow(0.5 + 0.5 * cos(cph * 6.283 + u_yaw * 0.20 + u_pitch * 0.15), 2.2);",
    "    vec3 col = spectral(cph * 1.9 + tiltShift * 1.8);",
    "    float gridLine = (1.0 - tileMask) * 0.25;",
    "    return col * (tileMask * (0.12 + 0.95 * sh)) + vec3(0.95, 0.98, 1.0) * gridLine;",
    "  } else if (patId == 2) {",
    "    float wave = pow(0.5 + 0.5 * sin(radA * 32.0 - angA * 4.0 + u_yaw * 0.18), 2.3);",
    "    vec3 col = spectral(radA * 2.1 - tiltShift * 1.5 + 0.18 * wave);",
    "    return col * (0.10 + 0.95 * wave);",
    "  } else if (patId == 3) {",
    "    return evalCrackedIce(uv, halfVec, tiltShift);",
    "  } else if (patId == 4) {",
    "    float diag = uv.x - uv.y * 1.35;",
    "    float band = pow(0.5 + 0.5 * cos(diag * 24.0 + u_yaw * 0.22 + u_pitch * 0.12), 2.4);",
    "    float brush = 0.72 + 0.28 * sin((uv.x * 95.0 + uv.y * 125.0) * PI);",
    "    vec3 col = spectral(diag * 1.55 + tiltShift * 1.85);",
    "    return col * (0.10 + 0.95 * band * brush);",
    "  } else if (patId == 5) {",
    "    float d1 = abs(sin((uv.x * 11.0 + uv.y * 14.5) * PI));",
    "    float d2 = abs(sin((uv.x * 11.0 - uv.y * 14.5) * PI));",
    "    float ridge = max(1.0 - smoothstep(0.0, 0.24, d1), 1.0 - smoothstep(0.0, 0.24, d2));",
    "    float sweepMod = 0.35 + 0.65 * pow(0.5 + 0.5 * cos((uv.x * 5.0 - uv.y * 6.5) * PI + u_yaw * 0.18), 1.6);",
    "    vec3 col = spectral(uv.x * 1.35 + uv.y * 1.10 + tiltShift * 1.7);",
    "    return col * (ridge * sweepMod * 1.05);",
    "  }",
    "  float rays = pow(0.5 + 0.5 * cos(angA * 24.0 + u_yaw * 0.14), 2.4);",
    "  float micro = 0.76 + 0.24 * sin((uv.x * 110.0 + uv.y * 145.0) * PI + u_yaw * 0.14);",
    "  vec3 col = spectral(angA / (2.0 * PI) + radA * 1.35 + tiltShift * 1.6);",
    "  return col * (0.10 + 0.95 * rays * micro);",
    "}",
    "",
    "vec3 pickSeqCol(float sel) {",
    "  if (sel < 0.35) return u_seqCol0;",
    "  if (sel < 0.68) return u_seqCol1;",
    "  if (sel < 0.85) return u_seqCol2;",
    "  return u_seqCol3;",
    "}",
    "",
    "vec3 evalQuicksandSequins(vec2 uv, vec2 grid, vec3 lightDir, vec3 halfVec, float ang, vec2 extraGrav) {",
    "  vec2 grav = vec2(0.026 * sin(radians(u_yaw)), 0.020 * sin(radians(u_pitch))) + extraGrav;",
    "  vec2 guv = (uv + grav) * grid;",
    "  vec2 baseCell = floor(guv - 0.5);",
    "  vec3 acc = vec3(0.0);",
    "  for (int dy = 0; dy <= 1; dy++) {",
    "    for (int dx = 0; dx <= 1; dx++) {",
    "      vec2 nc = baseCell + vec2(float(dx), float(dy));",
    "      if (nc.x < 0.0 || nc.x >= grid.x || nc.y < 0.0 || nc.y >= grid.y) continue;",
    "      vec3 r3 = hash32(nc + 17.3);",
    "      if (r3.x < 0.08) continue;",
    "      float speed = r3.y > 0.65 ? 2.0 : 1.0;",
    "      float ph = r3.z * 2.0 * PI;",
    "      float zShift = (r3.x - 0.5) * 0.35;",
    "      vec2 center = nc + vec2(0.24 + 0.52 * r3.y, 0.24 + 0.52 * r3.z)",
    "                  + grav * zShift * grid",
    "                  + vec2(0.14 * sin(ang * speed + ph), 0.14 * cos(ang * speed + ph));",
    "      vec2 delta = center - guv;",
    "      float dist2 = dot(delta, delta);",
    "      float rad = 0.09 + 0.07 * hash12(nc + 9.1);",
    "      if (dist2 > rad * rad * 8.0) continue;",
    "      float spot = exp(-dist2 / (2.0 * rad * rad));",
    "      vec3 rn = hash32(nc * 3.17 + 41.0) * 2.0 - 1.0;",
    "      rn.z = abs(rn.z) + 0.35;",
    "      vec3 nWorld = normalize(u_R * normalize(rn));",
    "      float spec = pow(clamp(abs(dot(nWorld, halfVec)), 0.0, 1.0), 34.0);",
    "      float diff = 0.22 + 0.78 * clamp(abs(dot(nWorld, lightDir)), 0.0, 1.0);",
    "      float br = diff * 0.36 + spec * 1.80;",
    "      acc += spot * pickSeqCol(r3.y) * br * 1.15;",
    "    }",
    "  }",
    "  return acc;",
    "}",
    "",
    "vec4 evalBespokeMotif(vec2 dp, float sizePx, float rotAngle, float tumblePhase, float seedId, float isSubBubble) {",
    "  float cR = cos(rotAngle);",
    "  float sR = sin(rotAngle);",
    "  vec2 rp = vec2(dp.x * cR + dp.y * sR, -dp.x * sR + dp.y * cR);",
    "  float foreshorten = 0.48 + 0.52 * abs(cos(tumblePhase));",
    "  rp.y /= max(0.35, foreshorten);",
    "",
    "  float aa = max(1.0, sizePx * 0.095);",
    "  float fillA = 0.0;",
    "  float rimGlow = 0.0;",
    "  float gradT = 0.5;",
    "",
    "  if (u_motifKind == 0) {",
    "    if (isSubBubble > 0.5) {",
    "      float r = length(rp);",
    "      float rad = sizePx * 0.58;",
    "      float ring = exp(-pow((r - rad) / max(1.1, sizePx * 0.14), 2.0));",
    "      vec2 hiD = rp - vec2(-rad * 0.38, -rad * 0.38);",
    "      float hi = exp(-dot(hiD, hiD) / max(1.0, pow(rad * 0.28, 2.0)));",
    "      fillA = clamp(ring * 0.72 + hi * 0.85, 0.0, 1.0);",
    "      rimGlow = hi * 0.9;",
    "      gradT = 0.25 + 0.75 * hi;",
    "    } else {",
    "      float x = rp.x / max(sizePx * 1.15, 1.0);",
    "      if (abs(x) <= 1.05) {",
    "        float y = rp.y / max(sizePx * 0.38, 1.0) - 0.34 * (x * x);",
    "        float profile = max(0.0, 1.0 - x * x);",
    "        float d = (abs(y) - profile) * sizePx * 0.38;",
    "        fillA = 1.0 - smoothstep(-aa, aa, d);",
    "        rimGlow = exp(-(y * y) / 0.032) * profile * 0.55;",
    "        gradT = clamp(0.5 + 0.5 * x, 0.0, 1.0);",
    "      }",
    "    }",
    "  } else if (u_motifKind == 1) {",
    "    vec2 q = abs(rp) / max(sizePx * 0.96, 1.0);",
    "    if (q.x < 1.25 && q.y < 1.25) {",
    "      float ast = pow(max(q.x, 1e-4), 0.56) + pow(max(q.y, 1e-4), 0.56);",
    "      float d = (ast - 1.0) * sizePx * 0.75;",
    "      fillA = 1.0 - smoothstep(-aa, aa, d);",
    "      rimGlow = exp(-dot(q, q) * 9.0) * 0.65;",
    "      gradT = clamp(0.5 + 0.5 * (rp.x - rp.y) / max(sizePx, 1.0), 0.0, 1.0);",
    "    }",
    "  } else if (u_motifKind == 2) {",
    "    float x = rp.x / max(sizePx * 1.12, 1.0);",
    "    if (abs(x) <= 1.08) {",
    "      float y = rp.y / max(sizePx * 0.44, 1.0);",
    "      float w = clamp(1.0 - x * x, 0.0, 1.0) * (0.64 + 0.36 * sin((x + 1.0) * 1.35)) * (1.0 - 0.14 * exp(-pow((x - 0.92) / 0.22, 2.0)));",
    "      float d = (abs(y) - w) * sizePx * 0.44;",
    "      fillA = 1.0 - smoothstep(-aa, aa, d);",
    "      rimGlow = exp(-(y * y) / 0.045) * w * 0.35;",
    "      gradT = clamp(0.5 + 0.5 * x, 0.0, 1.0);",
    "    }",
    "  } else if (u_motifKind == 3) {",
    "    vec2 q = vec2(abs(rp.x) / max(sizePx * 1.15, 1.0), abs(rp.y) / max(sizePx * 0.45, 1.0));",
    "    float d = (q.x + q.y - 1.0) * sizePx * 0.45;",
    "    fillA = 1.0 - smoothstep(-aa, aa, d);",
    "    rimGlow = exp(-dot(q, q) * 5.0) * 0.75;",
    "    gradT = clamp(q.x, 0.0, 1.0);",
    "  } else {",
    "    float r = length(rp);",
    "    if (r < sizePx * 1.15) {",
    "      float safeX = (abs(rp.x) + abs(rp.y) < 1e-4) ? 1.0 : rp.x;",
    "      float a6 = mod(atan(rp.y, safeX) + PI / 6.0, PI / 3.0) - PI / 6.0;",
    "      vec2 p6 = r * vec2(cos(a6), abs(sin(a6)));",
    "      float arm = max(p6.x - sizePx, p6.y - sizePx * 0.11);",
    "      float barb = max(abs(p6.x - 0.55 * sizePx - p6.y * 0.7) - sizePx * 0.08, p6.y - 0.38 * sizePx);",
    "      float d = min(arm, barb);",
    "      fillA = 1.0 - smoothstep(-aa, aa, d);",
    "      rimGlow = exp(-(r * r) / max(1.0, pow(sizePx * 0.25, 2.0))) * 0.6;",
    "      gradT = clamp(r / max(sizePx, 1.0), 0.0, 1.0);",
    "    }",
    "  }",
    "",
    "  vec3 baseCol = mix(u_partCol1, u_partCol2, gradT);",
    "  float shimmer = 0.72 + 0.28 * sin(u_time * 2.0 + seedId * 3.1 + tumblePhase);",
    "  vec3 col = clamp(baseCol * (0.85 + 0.35 * shimmer) + vec3(0.98, 0.98, 1.0) * rimGlow * 0.42, 0.0, 1.0);",
    "  return vec4(col, fillA);",
    "}",
    "",
    "void main() {",
    "  float cw = u_cardSize.x * u_cardScale;",
    "  float ch = u_cardSize.y * u_cardScale;",
    "  float cornerR = 0.045 * cw;",
    "  float tNorm = u_time / (2.0 * PI);",
    "  float cyc = fract(tNorm);",
    "  float pullLift = max(0.0, u_popPull);",
    "",
    "  vec2 pxBase = vec2(gl_FragCoord.x - 0.5 * u_res.x, (u_res.y - gl_FragCoord.y) - 0.5 * u_res.y);",
    "  vec2 radNorm = pxBase / (u_res * 0.62);",
    "  float vig = clamp(1.0 - 0.62 * pow(length(radNorm), 1.55), 0.08, 1.0);",
    "  vec2 spotUV = vec2(pxBase.x / max(u_res.x * 0.44, 1.0), (pxBase.y + u_res.y * 0.30) / max(u_res.y * 0.72, 1.0));",
    "  float overheadCone = exp(-dot(spotUV, spotUV) * 1.55);",
    "  vec3 studioNeutral = mix(vec3(0.026, 0.028, 0.036), vec3(0.072, 0.078, 0.092), clamp(0.42 * vig + 0.58 * overheadCone, 0.0, 1.0));",
    "  vec3 studioWhisper = u_studioCol * (0.14 + 0.24 * overheadCone) + u_auraCol * (0.03 * overheadCone);",
    "  vec3 bgStudio = clamp(studioNeutral + studioWhisper, 0.0, 1.0);",
    "  float floorSheen = exp(-pow((pxBase.y - u_res.y * 0.34) / max(u_res.y * 0.20, 1.0), 2.0)) * 0.040;",
    "  vec3 bgObsidian = mix(vec3(0.008, 0.009, 0.012), vec3(0.024, 0.026, 0.032), clamp(0.45 * vig + 0.55 * overheadCone, 0.0, 1.0)) + vec3(floorSheen * 0.55);",
    "  vec3 bgGallery = mix(vec3(0.872, 0.884, 0.906), vec3(0.960, 0.964, 0.974), clamp(0.32 * vig + 0.68 * overheadCone, 0.0, 1.0));",
    "  vec3 backdrop = u_bgMode == 2 ? bgGallery : (u_bgMode == 1 ? bgObsidian : bgStudio);",
    "",
    "  float shCy = 0.5 * ch + 0.095 * cw;",
    "  vec2 shRad = vec2(cw * 0.44, 0.056 * cw);",
    "  vec2 shDelta = vec2(pxBase.x + u_yaw * (cw / 510.0) * 1.4, pxBase.y - shCy) / shRad;",
    "  float shD2 = dot(shDelta, shDelta);",
    "  float groundSh = (exp(-shD2 * 2.2) * 0.62 + exp(-shD2 * 0.72) * 0.38) * (u_bgMode == 2 ? 0.25 : 0.64);",
    "",
    "  vec2 auraDelta = vec2(pxBase.x / (cw * 0.60), (pxBase.y - u_hoverY) / (ch * 0.56));",
    "  float auraPulse = 0.82 + 0.18 * sin(2.0 * u_time);",
    "  float aura = exp(-dot(auraDelta, auraDelta) / 0.62) * (0.14 + 0.08 * pullLift) * auraPulse;",
    "  vec3 canvasCol = backdrop * (1.0 - groundSh) + u_auraCol * aura * (u_bgMode == 2 ? 0.0 : (u_bgMode == 1 ? 0.40 : 1.0));",
    "",
    "  bool insideBox = abs(pxBase.x) <= cw * 0.80 && abs(pxBase.y - u_hoverY) <= ch * 0.80;",
    "  if (insideBox) {",
    "    vec3 lightDir = normalize(vec3(",
    "      0.36 * cos(u_time) - 0.25 * sin(u_time) + 0.28 * sin(radians(u_yaw)),",
    "      -0.42 + 0.14 * sin(2.0 * u_time) - 0.20 * sin(radians(u_pitch)),",
    "      0.84",
    "    ));",
    "    vec3 lightLoc = normalize(u_RT * lightDir);",
    "    vec3 halfCam = normalize(lightDir + vec3(0.0, 0.0, 1.0));",
    "    vec3 dCam = normalize(vec3(pxBase.x, pxBase.y, -u_dCam));",
    "    vec3 oLoc = u_RT * vec3(0.0, -u_hoverY, u_dCam);",
    "    vec3 dLoc = u_RT * dCam;",
    "    float invDlz = 1.0 / (abs(dLoc.z) < 1e-4 ? -1e-4 : dLoc.z);",
    "",
    "    float t0 = -oLoc.z * invDlz;",
    "    vec2 p0 = oLoc.xy + t0 * dLoc.xy;",
    "    float sd0 = sdRoundedBox(p0, vec2(0.5 * cw, 0.5 * ch), cornerR);",
    "    float aaW = max(1.1, cw / 450.0);",
    "    float frontMask = 1.0 - smoothstep(-aaW, aaW, sd0);",
    "",
    "    float matThick = u_materialPreset == 1 ? 1.85 : (u_materialPreset == 3 ? 1.14 : 1.0);",
    "    float matHolo = u_materialPreset == 1 ? 0.35 : (u_materialPreset == 2 ? 0.85 : (u_materialPreset == 3 ? 0.65 : (u_materialPreset == 5 ? 1.45 : 1.0)));",
    "    float matSand = u_materialPreset == 0 ? 1.0 : (u_materialPreset == 1 ? 0.78 : (u_materialPreset == 2 ? 0.15 : 0.0));",
    "    float matSeq = u_materialPreset == 0 ? 1.0 : (u_materialPreset == 1 ? 1.85 : (u_materialPreset == 2 ? 0.30 : 0.0));",
    "    float matEmboss = u_materialPreset == 1 ? 0.75 : (u_materialPreset == 2 ? 1.15 : (u_materialPreset == 3 ? 2.60 : (u_materialPreset == 5 ? 1.05 : 1.0)));",
    "    float matMetal = u_materialPreset == 1 ? 0.95 : (u_materialPreset == 2 ? 1.15 : (u_materialPreset == 3 ? 1.75 : 1.05));",
    "    float matPearl = u_materialPreset == 1 ? 0.65 : (u_materialPreset == 2 ? 0.75 : (u_materialPreset == 3 ? 0.35 : (u_materialPreset == 5 ? 0.90 : 1.0)));",
    "    float matGlass = u_materialPreset == 1 ? 1.60 : (u_materialPreset == 2 ? 0.95 : (u_materialPreset == 3 ? 0.80 : (u_materialPreset == 5 ? 1.25 : 1.0)));",
    "    bool useIceOverlay = (u_materialPreset == 2);",
    "",
    "    vec3 litKeyCol = u_lightingPreset == 1 ? vec3(0.96, 0.99, 1.05)",
    "                   : (u_lightingPreset == 2 ? vec3(1.06, 0.96, 0.82)",
    "                   : (u_lightingPreset == 3 ? vec3(0.86, 0.94, 1.07) : vec3(1.0)));",
    "    float litDiffBase = u_lightingPreset == 1 ? 0.76 : (u_lightingPreset == 2 ? 0.88 : (u_lightingPreset == 3 ? 0.84 : 0.90));",
    "    float litDiffAmp  = u_lightingPreset == 1 ? 0.32 : (u_lightingPreset == 2 ? 0.20 : (u_lightingPreset == 3 ? 0.22 : 0.16));",
    "    float litRimStr   = u_lightingPreset == 1 ? 0.48 : (u_lightingPreset == 2 ? 0.28 : (u_lightingPreset == 3 ? 0.34 : 0.14));",
    "    vec3 litRimCol    = u_lightingPreset == 1 ? mix(u_auraCol, u_sandCol2, 0.45)",
    "                    : (u_lightingPreset == 2 ? vec3(1.00, 0.84, 0.48)",
    "                    : (u_lightingPreset == 3 ? vec3(0.58, 0.82, 1.00) : u_auraCol));",
    "    float litShadowStr = u_lightingPreset == 1 ? 0.56 : (u_lightingPreset == 2 ? 0.46 : (u_lightingPreset == 3 ? 0.52 : 0.44));",
    "",
    "    float edgeAlpha = 0.0;",
    "    vec3 edgeCol = vec3(0.0);",
    "    if (frontMask < 0.995) {",
    "      float thickness = 0.036 * cw * matThick;",
    "      float tb = (-thickness - oLoc.z) * invDlz;",
    "      float sdb = sdRoundedBox(oLoc.xy + tb * dLoc.xy, vec2(0.5 * cw, 0.5 * ch), cornerR);",
    "      if (sdb <= aaW || sd0 <= aaW + thickness * 0.65) {",
    "        vec2 edgeHitXY = vec2(0.0);",
    "        float edgeHitS = 0.0;",
    "        for (int s = 1; s <= 6; s++) {",
    "          float fs = float(s) / 6.0;",
    "          float sz = -thickness * fs;",
    "          float ts = (sz - oLoc.z) * invDlz;",
    "          vec2 ps = oLoc.xy + ts * dLoc.xy;",
    "          float sds = sdRoundedBox(ps, vec2(0.5 * cw, 0.5 * ch), cornerR);",
    "          float sm = 1.0 - smoothstep(-aaW, aaW, sds);",
    "          float w = clamp(sm * (1.0 - edgeAlpha), 0.0, 1.0);",
    "          edgeHitXY += ps * w;",
    "          edgeHitS += fs * w;",
    "          edgeAlpha = clamp(edgeAlpha + w, 0.0, 1.0);",
    "        }",
    "        if (edgeAlpha > 0.005) {",
    "          vec2 nXY = sign(edgeHitXY) * smoothstep(vec2(cw * 0.42, ch * 0.42), vec2(cw * 0.5, ch * 0.5), abs(edgeHitXY));",
    "          vec3 nEdge = normalize(vec3(nXY, 0.25 + 0.35 * (1.0 - edgeHitS)));",
    "          vec3 hLocEdge = normalize(lightLoc - vec3(0.0, 0.0, -1.0));",
    "          float ndotlE = clamp(dot(nEdge, lightLoc), 0.0, 1.0);",
    "          float ndothE = clamp(dot(nEdge, hLocEdge), 0.0, 1.0);",
    "          float grain = 0.88 + 0.12 * sin((edgeHitXY.x + edgeHitXY.y) * 0.55 + edgeHitS * 14.0);",
    "          if (u_materialPreset == 1) {",
    "            vec3 crystBase = mix(vec3(0.74, 0.82, 0.92), u_edgeSpec, 0.35);",
    "            edgeCol = (crystBase * (0.48 + 0.52 * ndotlE) + vec3(0.96, 0.99, 1.0) * 1.05 * pow(ndothE, 24.0)) * (0.94 + 0.06 * grain) * (1.0 - 0.16 * edgeHitS);",
    "          } else {",
    "            edgeCol = (u_edgeBase * (0.45 + 0.65 * ndotlE) + u_edgeSpec * 0.85 * pow(ndothE, 18.0)) * grain * (1.0 - 0.28 * edgeHitS);",
    "          }",
    "        }",
    "      }",
    "    }",
    "",
    "    vec3 cardCol = vec3(0.0);",
    "    if (frontMask > 0.004) {",
    "      vec3 vLoc = -dLoc;",
    "      vec3 hLoc = normalize(vLoc + lightLoc);",
    "      vec2 ug = planeUV(0.0, oLoc, dLoc, cw, ch);",
    "      float tiltShift = 0.016 * u_yaw + 0.012 * u_pitch;",
    "",
    "      // LAYER 1: Embossed Cast-Metal Frame using baked fgBevel normals + ridge mask",
    "      vec3 fgAccCol = vec3(0.0);",
    "      float fgAccA = 0.0;",
    "      for (int fi = 0; fi < 2; fi++) {",
    "        float zf = (fi == 0 ? 0.006 : 0.012) * cw;",
    "        vec2 uf = planeUV(zf, oLoc, dLoc, cw, ch);",
    "        float inFg = step(0.0, uf.x) * step(uf.x, 1.0) * step(0.0, uf.y) * step(uf.y, 1.0);",
    "        vec2 ufc = clamp(uf, 0.0, 1.0);",
    "        vec4 fgS = texture2D(u_fg, ufc);",
    "        float fa = fgS.a * inFg;",
    "        if (fa > 0.005) {",
    "          vec3 fBev = texture2D(u_spec, ufc).rgb;",
    "          if (fi == 1) fa *= smoothstep(0.18, 0.45, fBev.r);",
    "          vec2 fNxy = fBev.gb * 2.0 - 1.0;",
    "          vec3 fn = normalize(vec3(fNxy, sqrt(max(0.08, 1.0 - dot(fNxy, fNxy)))));",
    "          float fNdotL = clamp(dot(fn, lightLoc), 0.0, 1.0);",
    "          float fNdotH = clamp(dot(fn, hLoc), 0.0, 1.0);",
    "          vec3 iridFg = spectral(uf.x * 0.8 + uf.y * 1.1 + 0.022 * u_yaw + 0.015 * u_pitch);",
    "          vec3 sheenTint = 0.62 * u_metalTint + 0.22 * u_edgeSpec + 0.16 * iridFg;",
    "          vec3 fCol = fgS.rgb * (0.76 + 0.24 * fNdotL) + sheenTint * 0.48 * pow(fNdotH, 16.0);",
    "          fCol = mix(fCol, 0.85 + (fCol - 0.85) / (1.0 + 1.5 * max(fCol - 0.85, 0.0)), step(0.85, fCol));",
    "          if (fi == 0) fCol *= 0.86;",
    "          fgAccCol = mix(fgAccCol, clamp(fCol, 0.0, 1.0), fa);",
    "          fgAccA = clamp(fgAccA + fa * (1.0 - fgAccA), 0.0, 1.0);",
    "        }",
    "      }",
    "",
    "      // LAYER 2: Interactive Spring Pull-Out 3D Subject (u_mid)",
    "      vec3 mLit = vec3(0.0);",
    "      float mA = 0.0;",
    "      float boM = 0.0;",
    "      float pullBreak = 0.0;",
    "      if (fgAccA < 0.99 || u_breakoutOn == 1 || pullLift > 0.03) {",
    "        float liveBreath = 0.004 * cw * sin(u_time * 1.4);",
    "        float zMidBase = mix(-0.022, -0.004, u_popAmt) * cw + 0.038 * pullLift * cw + liveBreath;",
    "        float zMidAmp = mix(0.036, 0.070, u_popAmt) * cw + 0.024 * pullLift * cw;",
    "        vec2 um = applyCharPullUV(ug);",
    "        bool hitFound = false;",
    "        if (abs(u_yaw) + abs(u_pitch) < 0.15) {",
    "          float inMid = step(0.0, um.x) * step(um.x, 1.0) * step(0.0, um.y) * step(um.y, 1.0);",
    "          float midA0 = texture2D(u_mid, clamp(um, 0.0, 1.0)).a;",
    "          hitFound = (midA0 * inMid) > 0.02;",
    "        } else {",
    "          float zStart = zMidBase + zMidAmp;",
    "          float zEnd = zMidBase;",
    "          float dzStep = (zEnd - zStart) / 10.0;",
    "          float zLo = zEnd;",
    "          float zHi = zStart;",
    "          for (int i = 0; i <= 10; i++) {",
    "            float zTest = zStart + float(i) * dzStep;",
    "            vec2 ut = applyCharPullUV(planeUV(zTest, oLoc, dLoc, cw, ch));",
    "            float inUV = step(0.0, ut.x) * step(ut.x, 1.0) * step(0.0, ut.y) * step(ut.y, 1.0);",
    "            vec2 utc = clamp(ut, 0.0, 1.0);",
    "            float dSurf = texture2D(u_map, utc).r;",
    "            float mMask = texture2D(u_mid, utc).a;",
    "            float zSurf = zMidBase + dSurf * zMidAmp;",
    "            if (!hitFound && zTest <= zSurf && (mMask * inUV) > 0.14) {",
    "              hitFound = true;",
    "              zLo = zTest;",
    "              zHi = zTest - dzStep;",
    "            }",
    "          }",
    "          if (hitFound) {",
    "            for (int b = 0; b < 3; b++) {",
    "              float zMidB = 0.5 * (zLo + zHi);",
    "              vec2 ut = applyCharPullUV(planeUV(zMidB, oLoc, dLoc, cw, ch));",
    "              float inUV = step(0.0, ut.x) * step(ut.x, 1.0) * step(0.0, ut.y) * step(ut.y, 1.0);",
    "              vec2 utc = clamp(ut, 0.0, 1.0);",
    "              float dSurf = texture2D(u_map, utc).r;",
    "              float mMask = texture2D(u_mid, utc).a;",
    "              float zSurf = zMidBase + dSurf * zMidAmp;",
    "              if (zMidB <= zSurf && (mMask * inUV) > 0.14) zLo = zMidB;",
    "              else zHi = zMidB;",
    "            }",
    "            um = applyCharPullUV(planeUV(0.5 * (zLo + zHi), oLoc, dLoc, cw, ch));",
    "          }",
    "        }",
    "",
    "        if (hitFound) {",
    "          float inMid = step(0.0, um.x) * step(um.x, 1.0) * step(0.0, um.y) * step(um.y, 1.0);",
    "          vec2 umc = clamp(um, 0.0, 1.0);",
    "          vec4 midTex = texture2D(u_mid, umc);",
    "          mA = midTex.a * inMid;",
    "          if (mA > 0.005) {",
    "            vec2 dEps = vec2(1.0 / 192.0, 1.0 / 256.0);",
    "            float dC = texture2D(u_map, umc).r;",
    "            float dX = texture2D(u_map, clamp(umc + vec2(dEps.x, 0.0), 0.0, 1.0)).r;",
    "            float dY = texture2D(u_map, clamp(umc + vec2(0.0, dEps.y), 0.0, 1.0)).r;",
    "            vec2 mNxy = clamp(vec2((dC - dX) * 4.5, (dC - dY) * 4.5), -0.84, 0.84);",
    "            vec3 mNorm = normalize(vec3(mNxy, sqrt(max(0.08, 1.0 - dot(mNxy, mNxy)))));",
    "            float mMetal = texture2D(u_spec, umc).a;",
    "",
    "            float halfLambert = clamp(0.5 * dot(mNorm, lightLoc) + 0.5, 0.0, 1.0);",
    "            float diffGain = litDiffBase + litDiffAmp * halfLambert;",
    "            float ndoth = clamp(dot(mNorm, hLoc), 0.0, 1.0);",
    "            float ndotv = clamp(dot(mNorm, vLoc), 0.0, 1.0);",
    "",
    "            float metalSpec = pow(ndoth, 28.0) * mMetal * 0.78 * matMetal;",
    "            float metalBrushed = (0.5 + 0.5 * sin((um.x * 95.0 - um.y * 35.0) * PI + u_yaw * 0.1)) * mMetal * 0.14 * matMetal;",
    "            float sarEmboss = clamp(0.42 + 0.58 * dot(mNxy, lightLoc.xy), 0.0, 1.0) * smoothstep(0.12, 0.72, mMetal + 0.25) * 0.16 * matEmboss;",
    "            float fresnel = pow(1.0 - ndotv, 3.2);",
    "            vec3 pearlRim = spectral(um.x + um.y + 0.015 * u_yaw) * (fresnel * 0.22 * matPearl) * 0.55;",
    "            vec3 litRim = litRimCol * (fresnel * (litRimStr + 0.22 * pullLift));",
    "",
    "            mLit = midTex.rgb * (diffGain * litKeyCol)",
    "                 + u_metalTint * (metalSpec + metalBrushed)",
    "                 + vec3(sarEmboss)",
    "                 + pearlRim",
    "                 + litRim;",
    "            mLit = mix(mLit, 0.85 + (mLit - 0.85) / (1.0 + 1.4 * max(mLit - 0.85, 0.0)), step(0.85, mLit));",
    "",
    "            vec2 ufSh = planeUV(0.009 * cw, oLoc, dLoc, cw, ch) + lightLoc.xy * 0.018;",
    "            float fgShA = texture2D(u_fg, clamp(ufSh, 0.0, 1.0)).a * step(0.0, ufSh.x) * step(ufSh.x, 1.0) * step(0.0, ufSh.y) * step(ufSh.y, 1.0);",
    "            if (u_breakoutOn == 1) boM = texture2D(u_map, umc).g;",
    "            pullBreak = smoothstep(0.84, 0.66, umc.y) * smoothstep(0.06, 0.42, pullLift);",
    "            float topOcclusion = max(boM, pullBreak);",
    "            mLit *= (1.0 - 0.18 * fgShA * (1.0 - topOcclusion));",
    "          }",
    "        }",
    "      }",
    "",
    "      // LAYER 3: Deep Background + Holo Foil + Inner Motifs + Quicksand Streams + 3D Sequins + Dynamic Pull Shadow",
    "      vec3 bgWithSand = vec3(0.0);",
    "      if (fgAccA < 0.99 && mA < 0.985) {",
    "        vec2 ub = planeUV(-0.082 * cw, oLoc, dLoc, cw, ch);",
    "        vec2 ubOs = clamp(vec2(0.5) + (ub - 0.5) / 1.07, 0.0, 1.0);",
    "        vec3 bgCol = texture2D(u_bg, ubOs).rgb;",
    "        float rHoloMask = max(0.30, texture2D(u_map, ubOs).b);",
    "        vec3 holoPatBg = evalHoloPattern(ubOs, u_holoPattern, tiltShift, halfCam, ch / cw);",
    "        vec3 bgLit = bgCol + holoPatBg * (rHoloMask * 0.52 * matHolo);",
    "        if (useIceOverlay && u_holoPattern != 3) {",
    "          bgLit += evalCrackedIce(ubOs, halfCam, tiltShift) * (rHoloMask * 0.42);",
    "        }",
    "",
    "        if (u_motifKind >= 0) {",
    "          vec2 udMotif = planeUV(-0.044 * cw, oLoc, dLoc, cw, ch);",
    "          for (int db = 0; db < 2; db++) {",
    "            float fdb = float(db);",
    "            float dirX = u_motifKind == 2 ? -1.0 : (u_motifKind == 1 ? 1.0 : 0.0);",
    "            float dirY = (u_motifKind == 0 || u_motifKind == 3) ? -1.0 : 1.0;",
    "            vec2 posUv = vec2(",
    "              0.12 + 0.76 * fract(hash12(vec2(fdb, 11.3)) + tNorm * dirX + ((u_motifKind == 0 || u_motifKind == 3) ? 0.03 * sin(u_time + fdb * 2.0) : 0.0)),",
    "              0.12 + 0.76 * fract(hash12(vec2(fdb, 23.7)) + tNorm * dirY)",
    "            );",
    "            vec2 dpUv = (udMotif - posUv) * vec2(cw, ch);",
    "            float sz = (0.014 + 0.005 * hash12(vec2(fdb, 3.1))) * cw;",
    "            if (abs(dpUv.x) < sz * 2.2 && abs(dpUv.y) < sz * 2.2) {",
    "              float rotA = hash12(vec2(fdb, 5.2)) * 6.283 + u_time * (db == 0 ? 1.0 : -1.0);",
    "              vec4 mRes = evalBespokeMotif(dpUv, sz, rotA, u_time + fdb * 1.7, fdb, 0.0);",
    "              bgLit = mix(bgLit, mRes.rgb, mRes.a * 0.72);",
    "            }",
    "          }",
    "        }",
    "",
    "        vec2 us1 = planeUV(-0.058 * cw, oLoc, dLoc, cw, ch);",
    "        vec3 sandStreams = vec3(0.0);",
    "        if (matSand > 0.01) {",
    "          vec2 us2 = planeUV(-0.036 * cw, oLoc, dLoc, cw, ch);",
    "          vec2 grav = vec2(0.028 * sin(radians(u_yaw)), 0.022 * sin(radians(u_pitch))) + u_gyroVel * 0.018 + u_charPull * 0.45;",
    "          float f1 = sin((us1.x + grav.x) * 18.0 + us1.y * 9.0 + u_time) * cos((us1.y + grav.y) * 14.0 - us1.x * 7.0 - u_time);",
    "          float silk1 = pow(clamp(0.5 + 0.5 * f1, 0.0, 1.0), 3.2) * (0.4 + 0.6 * rHoloMask);",
    "          float f2 = sin((us2.x - grav.x * 1.3) * 24.0 - us2.y * 13.0 - 2.0 * u_time) * cos((us2.y + grav.y * 1.2) * 19.0 + us2.x * 11.0 + u_time);",
    "          float silk2 = pow(clamp(0.5 + 0.5 * f2, 0.0, 1.0), 3.6) * (0.35 + 0.65 * rHoloMask);",
    "          sandStreams = (silk1 * u_sandCol1 * 0.24 + silk2 * u_sandCol2 * 0.22) * matSand;",
    "        }",
    "",
    "        vec3 seq = vec3(0.0);",
    "        if (matSeq > 0.01) {",
    "          vec2 seqGrid = u_materialPreset == 1 ? vec2(17.0, 22.0) : vec2(14.0, 18.0);",
    "          seq = evalQuicksandSequins(us1, seqGrid, lightDir, halfCam, u_time, u_gyroVel * 0.015 + u_charPull * 0.35) * (0.85 * matSeq);",
    "        }",
    "        bgWithSand = bgLit + sandStreams + seq;",
    "",
    "        vec2 shBase = applyCharPullUV(us1) + lightLoc.xy * (0.042 + 0.036 * pullLift) * vec2(1.0, cw / ch);",
    "        float inSh = step(0.0, shBase.x) * step(shBase.x, 1.0) * step(0.0, shBase.y) * step(shBase.y, 1.0);",
    "        float shBlur = texture2D(u_map, clamp(shBase, 0.0, 1.0)).a * inSh;",
    "        bgWithSand *= (1.0 - litShadowStr * shBlur);",
    "      }",
    "",
    "      // LAYER 4: Composite bg -> mid -> fg -> BREAKOUT & PULLED SUBJECT OVER FRAME!",
    "      cardCol = mix(bgWithSand, clamp(mLit, 0.0, 1.0), mA);",
    "      cardCol = mix(cardCol, fgAccCol, fgAccA);",
    "      float effBo = max(boM, pullBreak);",
    "      if (u_breakoutOn == 1 || pullLift > 0.03) {",
    "        vec2 ubo = clamp(applyCharPullUV(ug) + lightLoc.xy * (0.014 + 0.018 * pullLift), 0.0, 1.0);",
    "        float boSh = texture2D(u_map, ubo).a * max(texture2D(u_map, ubo).g, smoothstep(0.06, 0.45, pullLift));",
    "        cardCol *= 1.0 - 0.38 * boSh * fgAccA * (1.0 - mA * effBo);",
    "        cardCol = mix(cardCol, clamp(mLit, 0.0, 1.0), mA * effBo);",
    "      }",
    "",
    "      // LAYER 5: Face-protected Top Holo Lamination + Craft Coat",
    "      vec2 ugC = clamp(ug, 0.0, 1.0);",
    "      vec2 fCenC = 0.5 * (u_faceLock.xy + u_faceLock.zw);",
    "      vec2 fRadC = max(0.5 * (u_faceLock.zw - u_faceLock.xy), vec2(0.08));",
    "      float faceProtect = smoothstep(0.66, 1.38, length((ugC - fCenC) / fRadC));",
    "      float sweepU = 0.62 + 0.78 * sin(u_time);",
    "      float bandD = (ug.x * 0.72 + ug.y * 0.52) - sweepU;",
    "      float broadSweep = 0.28 + 0.72 * exp(-(bandD * bandD) / 0.14);",
    "",
    "      float topHoloBase = u_materialPreset == 5 ? 0.44 : (u_materialPreset == 1 ? 0.12 : (u_materialPreset == 3 ? 0.16 : 0.28));",
    "      vec3 topHoloRgb = evalHoloPattern(ugC, u_holoPattern, tiltShift, halfCam, ch / cw);",
    "      float topHoloAmt = topHoloBase * faceProtect * broadSweep;",
    "      cardCol += topHoloRgb * topHoloAmt * (1.0 - 0.52 * cardCol);",
    "",
    "      if (u_materialPreset == 1) {",
    "        float innerGlass = smoothstep(-15.0, -1.2, sd0) * (1.0 - smoothstep(-1.5, 0.5, sd0));",
    "        vec3 prismRim = mix(vec3(0.92, 0.97, 1.0), spectral(ug.x * 2.0 + ug.y * 2.0 + tiltShift * 2.5), 0.38);",
    "        cardCol += prismRim * innerGlass * (0.28 + 0.35 * broadSweep);",
    "        vec2 uFront = planeUV(0.015 * cw, oLoc, dLoc, cw, ch);",
    "        vec3 frontGlitter = evalQuicksandSequins(uFront, vec2(11.0, 15.0), lightDir, halfCam, u_time + 1.4, u_gyroVel * 0.018);",
    "        cardCol += frontGlitter * (0.62 * faceProtect);",
    "      } else if (u_materialPreset == 2) {",
    "        vec3 iceTop = evalCrackedIce(ugC, halfCam, tiltShift);",
    "        float iceAmt = (0.32 + 0.16 * (1.0 - mA)) * faceProtect;",
    "        cardCol += iceTop * iceAmt * (1.0 - 0.56 * cardCol);",
    "      } else if (u_materialPreset == 3) {",
    "        float dTop = texture2D(u_map, ugC).r;",
    "        float lumaTop = dot(cardCol, vec3(0.299, 0.587, 0.114));",
    "        float ridgeWave = sin(dTop * 130.0 + (ugC.x * 20.0 - ugC.y * 16.0) + lumaTop * 14.0 + u_yaw * 0.14);",
    "        float etchLine = pow(0.5 + 0.5 * ridgeWave, 5.0);",
    "        vec3 foilCol = mix(u_metalTint, u_edgeSpec, 0.45);",
    "        cardCol += foilCol * (etchLine * faceProtect * (0.22 + 0.44 * broadSweep));",
    "      }",
    "",
    "      float glassBand = exp(-(bandD * bandD) / 0.0085) * 0.11 + exp(-(bandD * bandD) / 0.0009) * 0.13;",
    "      if (u_materialPreset == 1) {",
    "        float bandD2 = (ug.x * 0.72 + ug.y * 0.52) - (sweepU - 0.24);",
    "        glassBand += exp(-(bandD2 * bandD2) / 0.0022) * 0.14;",
    "      }",
    "      vec2 spotC = vec2(0.5 + 0.28 * sin(u_time), 0.44 + 0.22 * cos(2.0 * u_time));",
    "      vec2 spotD = (ug - spotC) * vec2(1.0, ch / cw);",
    "      float spotlight = exp(-dot(spotD, spotD) / 0.16) * 0.08;",
    "      float bevelRim = smoothstep(-4.5, -0.5, sd0) * (0.09 + 0.20 * max(0.0, sin(u_time) * (ug.x - 0.5) * 2.0 + 0.5));",
    "      vec3 sheenCol = vec3(0.92, 0.96, 1.0) * ((glassBand + spotlight + bevelRim) * matGlass);",
    "      cardCol = clamp(cardCol + sheenCol * (1.0 - 0.72 * cardCol), 0.0, 1.0);",
    "    }",
    "",
    "    float totalCardA = clamp(frontMask + edgeAlpha * (1.0 - frontMask), 0.0, 1.0);",
    "    vec3 totalCardCol = mix(edgeCol, cardCol, frontMask);",
    "",
    "    // LAYER 6: 15x 3D Spatial Cross-Star Glints & Prop/Staff Tip Flare",
    "    if (totalCardA > 0.005) {",
    "      float sweepU = 0.62 + 0.78 * sin(u_time);",
    "      for (int i = 0; i < 15; i++) {",
    "        if (i >= u_glintCount) break;",
    "        vec4 g = u_glints[i];",
    "        float zg = g.w < 0.0 ? -0.082 * cw : (g.w > 0.5 ? 0.012 * cw : 0.016 * cw);",
    "        float compG = (u_dCam - zg) / u_dCam;",
    "        vec3 gLoc = vec3((g.x - 0.5) * cw * compG, (g.y - 0.5) * ch * compG, zg);",
    "        vec3 gCam = u_R * gLoc;",
    "        vec2 gPx = vec2(gCam.x, gCam.y + u_hoverY) * (u_dCam / (u_dCam - gCam.z));",
    "        float arm = g.z * cw;",
    "        vec2 d = pxBase - gPx;",
    "        if (abs(d.x) < arm * 1.4 && abs(d.y) < arm * 1.4) {",
    "          float distBand = abs((g.x * 0.72 + g.y * 0.52) - sweepU);",
    "          float sweepTrig = exp(-(distBand * distBand) / 0.018);",
    "          float twinkle = 0.25 + 0.75 * (0.5 + 0.5 * sin(2.0 * u_time + abs(g.w) * 6.283));",
    "          float glintCap = u_propEnabled == 1 ? 0.92 : 1.35;",
    "          float inten = min(glintCap, (u_propEnabled == 1 ? 0.20 : 0.28) * twinkle + (u_propEnabled == 1 ? 0.68 : 1.05) * sweepTrig);",
    "          float curArm = arm * (0.65 + 0.55 * sweepTrig);",
    "          float sig = max(1.1, curArm * 0.045);",
    "          float ah = exp(-(d.y * d.y) / (2.0 * sig * sig)) * exp(-abs(d.x) / (curArm * 0.36));",
    "          float av = exp(-(d.x * d.x) / (2.0 * sig * sig)) * exp(-abs(d.y) / (curArm * 0.36));",
    "          float core = exp(-dot(d, d) / (2.0 * pow(curArm * 0.14, 2.0)));",
    "          vec3 tint = g.w < 0.0 ? vec3(0.82, 0.95, 1.0) : vec3(1.0, 0.96, 0.86);",
    "          totalCardCol += clamp((ah + av + core * 1.1) * inten, 0.0, glintCap) * tint * totalCardA;",
    "        }",
    "      }",
    "      canvasCol = mix(canvasCol, clamp(totalCardCol, 0.0, 1.0), totalCardA * u_fade);",
    "",
    "      if (u_propEnabled == 1) {",
    "        float fLife = (cyc - 0.43) / 0.22;",
    "        if (fLife > 0.0 && fLife < 1.0) {",
    "          float zf = 0.018 * cw;",
    "          float compF = (u_dCam - zf) / u_dCam;",
    "          vec3 fLoc = vec3((u_propTip.x - 0.5) * cw * compF, (u_propTip.y - 0.5) * ch * compF, zf);",
    "          vec3 fCam = u_R * fLoc;",
    "          vec2 fPx = vec2(fCam.x, fCam.y + u_hoverY) * (u_dCam / (u_dCam - fCam.z));",
    "          vec2 df = pxBase - fPx;",
    "          float distF = length(df);",
    "          if (distF < 0.16 * cw) {",
    "            float fadeIn = smoothstep(0.0, 0.10, fLife);",
    "            float fadeOut = pow(1.0 - fLife, 1.75);",
    "            float ringStr = fadeIn * fadeOut * u_propGain;",
    "            float curR = (0.014 + 0.105 * pow(fLife, 0.58)) * cw;",
    "            float ringW = max(1.1, cw * 0.0018);",
    "            float safeDfX = (abs(df.x) + abs(df.y) < 1e-4) ? 1.0 : df.x;",
    "            float ang = atan(df.y, safeDfX);",
    "            float arcMod = 0.70 + 0.30 * sin(ang * 2.0 + 0.65 + u_time);",
    "            float ring = exp(-pow((distF - curR) / ringW, 2.0)) * arcMod * ringStr * 0.62;",
    "            float flareEnv = fadeIn * pow(1.0 - fLife, 2.05) * u_propGain;",
    "            float cArm = (0.052 + 0.075 * (1.0 - fLife)) * cw;",
    "            float cSig = max(0.85, cArm * 0.022);",
    "            float needleH = exp(-(df.y * df.y) / (2.0 * cSig * cSig)) * exp(-abs(df.x) / (cArm * 0.44));",
    "            float needleV = exp(-(df.x * df.x) / (2.0 * cSig * cSig)) * exp(-abs(df.y) / (cArm * 0.44));",
    "            float pinhole = exp(-dot(df, df) / (2.0 * pow(max(1.2, cArm * 0.042), 2.0)));",
    "            vec3 flareTint = mix(u_propTint, vec3(1.0, 0.99, 0.96), 0.55);",
    "            vec3 propAdd = ring * u_propTint + clamp(needleH + needleV + pinhole * 0.65, 0.0, 0.92) * flareTint * flareEnv * 0.94;",
    "            canvasCol += propAdd * u_fade;",
    "          }",
    "        }",
    "      }",
    "    }",
    "",
    "    // LAYER 6B: Out-of-Border Pop-Out Character Silhouette! (extends beyond rounded edge when pulled)",
    "    if (frontMask < 0.995 && pullLift > 0.03) {",
    "      vec2 uOut = applyCharPullUV(planeUV((0.028 + 0.038 * pullLift) * cw, oLoc, dLoc, cw, ch));",
    "      if (uOut.x > 0.004 && uOut.x < 0.996 && uOut.y > 0.004 && uOut.y < 0.84) {",
    "        vec4 outTex = texture2D(u_mid, uOut);",
    "        float outMask = outTex.a * smoothstep(0.84, 0.68, uOut.y) * smoothstep(0.03, 0.24, pullLift);",
    "        if (outMask > 0.01) {",
    "          vec2 dEpsO = vec2(1.0 / 192.0, 1.0 / 256.0);",
    "          float dCO = texture2D(u_map, uOut).r;",
    "          float dXO = texture2D(u_map, clamp(uOut + vec2(dEpsO.x, 0.0), 0.0, 1.0)).r;",
    "          float dYO = texture2D(u_map, clamp(uOut + vec2(0.0, dEpsO.y), 0.0, 1.0)).r;",
    "          vec2 oNxy = clamp(vec2((dCO - dXO) * 4.5, (dCO - dYO) * 4.5), -0.84, 0.84);",
    "          vec3 oNorm = normalize(vec3(oNxy, sqrt(max(0.08, 1.0 - dot(oNxy, oNxy)))));",
    "          float oHL = clamp(0.5 * dot(oNorm, lightLoc) + 0.5, 0.0, 1.0);",
    "          float oDiff = litDiffBase + litDiffAmp * oHL;",
    "          vec3 oH = normalize(-dLoc + lightLoc);",
    "          float oNdh = clamp(dot(oNorm, oH), 0.0, 1.0);",
    "          float oNdv = clamp(dot(oNorm, -dLoc), 0.0, 1.0);",
    "          float oMet = texture2D(u_spec, uOut).a;",
    "          float oFr = pow(1.0 - oNdv, 3.0);",
    "          vec3 outLit = outTex.rgb * (oDiff * litKeyCol) + u_metalTint * (pow(oNdh, 26.0) * oMet * 0.72 * matMetal) + litRimCol * (oFr * (litRimStr + 0.24 * pullLift));",
    "          outLit = clamp(outLit, 0.0, 1.0);",
    "          canvasCol = mix(canvasCol, outLit, outMask * (1.0 - frontMask) * u_fade);",
    "        }",
    "      }",
    "    }",
    "  }",
    "",
    "  // LAYER 7: 4x Bespoke Floating Motifs IN FRONT OF THE GLASS (+0.024 * cw)",
    "  if (u_motifKind >= 0 && u_fade > 0.1) {",
    "    for (int fp = 0; fp < 4; fp++) {",
    "      float ffp = float(fp);",
    "      float isBubble = (u_motifKind == 0 && fp >= 2) ? 1.0 : 0.0;",
    "      float dirX = u_motifKind == 2 ? -1.0 : (u_motifKind == 1 ? 1.0 : 0.0);",
    "      float dirY = (u_motifKind == 0 || u_motifKind == 3) ? -1.0 : 1.0;",
    "      vec2 fpUv = vec2(",
    "        0.08 + 0.84 * fract(hash12(vec2(ffp, 4.1)) + tNorm * dirX + ((u_motifKind == 0 || u_motifKind == 3) ? 0.035 * sin(u_time + ffp * 1.9) : 0.0)),",
    "        0.08 + 0.84 * fract(hash12(vec2(ffp, 8.9)) + tNorm * dirY)",
    "      );",
    "      vec2 fCen = 0.5 * (u_faceLock.xy + u_faceLock.zw);",
    "      vec2 fRad = max(0.5 * (u_faceLock.zw - u_faceLock.xy), vec2(0.08));",
    "      float faceSafe = mix(0.14, 1.0, smoothstep(0.85, 1.55, length((fpUv - fCen) / fRad)));",
    "      float zp = 0.024 * cw;",
    "      float compP = (u_dCam - zp) / u_dCam;",
    "      vec3 pLoc = vec3((fpUv.x - 0.5) * cw * compP, (fpUv.y - 0.5) * ch * compP, zp);",
    "      vec3 pCam = u_R * pLoc;",
    "      vec2 pPx = vec2(pCam.x, pCam.y + u_hoverY) * (u_dCam / (u_dCam - pCam.z));",
    "      vec2 dp = pxBase - pPx;",
    "      float pSize = (isBubble > 0.5 ? 0.011 : (0.016 + 0.005 * hash12(vec2(ffp, 2.3)))) * cw;",
    "      if (abs(dp.x) < pSize * 2.0 && abs(dp.y) < pSize * 2.0) {",
    "        float rotA = hash12(vec2(ffp, 7.1)) * 6.283 + u_time * (mod(ffp, 2.0) < 0.5 ? 1.0 : -1.0);",
    "        vec4 mRes = evalBespokeMotif(dp, pSize, rotA, u_time + ffp * 2.1, ffp + 3.0, isBubble);",
    "        canvasCol = mix(canvasCol, mRes.rgb, mRes.a * faceSafe * 0.90 * u_fade);",
    "      }",
    "    }",
    "  }",
    "",
    "  float dither = (hash12(gl_FragCoord.xy) - 0.5) * (1.2 / 255.0);",
    "  gl_FragColor = vec4(clamp(canvasCol + dither, 0.0, 1.0), 1.0);",
    "}"
  ].join("\n");

  function compileShader(gl, type, src) {
    var sh = gl.createShader(type);
    gl.shaderSource(sh, src);
    gl.compileShader(sh);
    if (!gl.getShaderParameter(sh, gl.COMPILE_STATUS)) {
      var err = gl.getShaderInfoLog(sh);
      gl.deleteShader(sh);
      throw new Error("Shader compile error: " + err);
    }
    return sh;
  }

  function makeRotMats(matR, matRT, yawDeg, pitchDeg, rollDeg) {
    var rad = 0.017453292519943295;
    var ry = yawDeg * rad;
    var rx = pitchDeg * rad;
    var rz = rollDeg * rad;
    var cy = Math.cos(ry), sy = Math.sin(ry);
    var cx = Math.cos(rx), sx = Math.sin(rx);
    var cz = Math.cos(rz), sz = Math.sin(rz);
    var r00 = cz * cy - sz * sx * sy, r01 = -sz * cx, r02 = cz * sy + sz * sx * cy;
    var r10 = sz * cy + cz * sx * sy, r11 =  cz * cx, r12 = sz * sy - cz * sx * cy;
    var r20 = -cx * sy,               r21 =  sx,      r22 = cx * cy;
    matR[0] = r00; matR[1] = r10; matR[2] = r20;
    matR[3] = r01; matR[4] = r11; matR[5] = r21;
    matR[6] = r02; matR[7] = r12; matR[8] = r22;
    matRT[0] = r00; matRT[1] = r01; matRT[2] = r02;
    matRT[3] = r10; matRT[4] = r11; matRT[5] = r12;
    matRT[6] = r20; matRT[7] = r21; matRT[8] = r22;
  }

  function createPlaceholderTex(gl, rgba) {
    var tex = gl.createTexture();
    gl.bindTexture(gl.TEXTURE_2D, tex);
    gl.texParameteri(gl.TEXTURE_2D, gl.TEXTURE_WRAP_S, gl.CLAMP_TO_EDGE);
    gl.texParameteri(gl.TEXTURE_2D, gl.TEXTURE_WRAP_T, gl.CLAMP_TO_EDGE);
    gl.texParameteri(gl.TEXTURE_2D, gl.TEXTURE_MIN_FILTER, gl.LINEAR);
    gl.texParameteri(gl.TEXTURE_2D, gl.TEXTURE_MAG_FILTER, gl.LINEAR);
    gl.texImage2D(
      gl.TEXTURE_2D, 0, gl.RGBA, 1, 1, 0,
      gl.RGBA, gl.UNSIGNED_BYTE, new Uint8Array(rgba || [0, 0, 0, 0])
    );
    return tex;
  }

  function mountSarWebGL(containerEl, card) {
    if (!containerEl || !card || !card.layers || !card.layers.bg || !card.layers.mid || !card.layers.fg || !card.layers.map) {
      return null;
    }

    var canvas = global.document.createElement("canvas");
    canvas.className = "inspect-webgl-canvas";
    var ctxOpts = { alpha: true, antialias: false, depth: false, stencil: false, powerPreference: "high-performance" };
    var gl = null;
    try {
      gl = canvas.getContext("webgl", ctxOpts) || canvas.getContext("experimental-webgl", ctxOpts);
    } catch (eCtx) {
      return null;
    }
    if (!gl) return null;

    var prog = null;
    var vs = null;
    var fs = null;
    var vbo = null;
    try {
      vs = compileShader(gl, gl.VERTEX_SHADER, VS_SRC);
      fs = compileShader(gl, gl.FRAGMENT_SHADER, FS_SRC);
      prog = gl.createProgram();
      gl.attachShader(prog, vs);
      gl.attachShader(prog, fs);
      gl.linkProgram(prog);
      if (!gl.getProgramParameter(prog, gl.LINK_STATUS)) {
        throw new Error("Program link error: " + gl.getProgramInfoLog(prog));
      }
      vbo = gl.createBuffer();
      gl.bindBuffer(gl.ARRAY_BUFFER, vbo);
      gl.bufferData(gl.ARRAY_BUFFER, new Float32Array([-1, -1, 1, -1, -1, 1, 1, 1]), gl.STATIC_DRAW);
    } catch (eCompile) {
      if (vs) gl.deleteShader(vs);
      if (fs) gl.deleteShader(fs);
      if (prog) gl.deleteProgram(prog);
      if (vbo) gl.deleteBuffer(vbo);
      return null;
    }

    containerEl.appendChild(canvas);
    gl.useProgram(prog);
    var posLoc = gl.getAttribLocation(prog, "a_pos");
    gl.enableVertexAttribArray(posLoc);
    gl.bindBuffer(gl.ARRAY_BUFFER, vbo);
    gl.vertexAttribPointer(posLoc, 2, gl.FLOAT, false, 0, 0);

    var uNames = [
      "u_res", "u_cardSize", "u_dCam", "u_time", "u_yaw", "u_pitch", "u_hoverY", "u_fade",
      "u_popAmt", "u_popPull", "u_charPull", "u_cardScale", "u_gyroVel",
      "u_holoPattern", "u_materialPreset", "u_lightingPreset", "u_bgMode", "u_breakoutOn",
      "u_studioCol", "u_astroCenter", "u_R", "u_RT", "u_glintCount",
      "u_edgeBase", "u_edgeSpec", "u_metalTint", "u_auraCol",
      "u_sandCol1", "u_sandCol2", "u_seqCol0", "u_seqCol1", "u_seqCol2", "u_seqCol3",
      "u_partCol1", "u_partCol2",
      "u_propEnabled", "u_propTip", "u_propTint", "u_propGain", "u_motifKind",
      "u_faceLock", "u_bg", "u_mid", "u_fg", "u_map", "u_spec"
    ];
    var loc = {};
    for (var ui = 0; ui < uNames.length; ui++) {
      loc[uNames[ui]] = gl.getUniformLocation(prog, uNames[ui]);
    }
    loc.u_glints = gl.getUniformLocation(prog, "u_glints[0]") || gl.getUniformLocation(prog, "u_glints");

    var sh = card.shader || {};
    var origHoloPattern = typeof sh.holoPattern === "number" ? sh.holoPattern : 0;
    var origMaterialPreset = typeof sh.materialPreset === "number" ? sh.materialPreset : 0;
    var lightingPreset = typeof sh.lightingPreset === "number" ? sh.lightingPreset : 0;
    var activeHoloPattern = origHoloPattern;
    var activeMaterialPreset = origMaterialPreset;
    var activeBgMode = 0;

    var seqs = sh.sequins || [[1.0, 0.85, 0.48], [0.55, 0.90, 1.0], [0.95, 0.95, 1.0], [0.82, 0.70, 1.0]];
    var edgeBase = sh.edgeBase || [0.52, 0.42, 0.28];
    var edgeSpec = sh.edgeSpec || [1.0, 0.90, 0.72];
    var metalTint = sh.metalTint || [1.0, 0.86, 0.62];
    var auraCol = sh.aura || [0.55, 0.75, 0.95];
    var sand1 = sh.sand1 || [1.0, 0.85, 0.48];
    var sand2 = sh.sand2 || [0.55, 0.90, 1.0];
    var studioCol = sh.studioCol || [0.06, 0.08, 0.14];
    var astroCenter = sh.astroCenter || [0.5, 0.42];
    var faceBox = sh.faceBox || [0.34, 0.12, 0.66, 0.38];

    var gList = sh.glints || [];
    var glintsArr = new Float32Array(60);
    var glintCount = Math.min(15, gList.length);
    for (var gi = 0; gi < glintCount; gi++) {
      glintsArr[gi * 4] = Number(gList[gi][0]) || 0.5;
      glintsArr[gi * 4 + 1] = Number(gList[gi][1]) || 0.5;
      glintsArr[gi * 4 + 2] = Number(gList[gi][2]) || 0.03;
      glintsArr[gi * 4 + 3] = Number(gList[gi][3]) || 0.0;
    }

    var motifCfg = sh.motif || {};
    var motifKind = typeof motifCfg.kind === "number" ? motifCfg.kind : -1;
    var partCol1 = motifCfg.col1 || sand1;
    var partCol2 = motifCfg.col2 || sand2;
    var propCfg = sh.prop || {};
    var propTip = propCfg.tip || [0.5, 0.25];
    var propTint = propCfg.tint || edgeSpec;

    gl.uniform1i(loc.u_breakoutOn, sh.breakout ? 1 : 0);
    gl.uniform1i(loc.u_lightingPreset, lightingPreset);
    gl.uniform3f(loc.u_studioCol, studioCol[0], studioCol[1], studioCol[2]);
    gl.uniform2f(loc.u_astroCenter, astroCenter[0], astroCenter[1]);
    gl.uniform3f(loc.u_edgeBase, edgeBase[0], edgeBase[1], edgeBase[2]);
    gl.uniform3f(loc.u_edgeSpec, edgeSpec[0], edgeSpec[1], edgeSpec[2]);
    gl.uniform3f(loc.u_metalTint, metalTint[0], metalTint[1], metalTint[2]);
    gl.uniform3f(loc.u_auraCol, auraCol[0], auraCol[1], auraCol[2]);
    gl.uniform3f(loc.u_sandCol1, sand1[0], sand1[1], sand1[2]);
    gl.uniform3f(loc.u_sandCol2, sand2[0], sand2[1], sand2[2]);
    gl.uniform3f(loc.u_seqCol0, seqs[0][0], seqs[0][1], seqs[0][2]);
    gl.uniform3f(loc.u_seqCol1, seqs[1][0], seqs[1][1], seqs[1][2]);
    gl.uniform3f(loc.u_seqCol2, seqs[2][0], seqs[2][1], seqs[2][2]);
    gl.uniform3f(loc.u_seqCol3, seqs[3][0], seqs[3][1], seqs[3][2]);
    gl.uniform3f(loc.u_partCol1, partCol1[0], partCol1[1], partCol1[2]);
    gl.uniform3f(loc.u_partCol2, partCol2[0], partCol2[1], partCol2[2]);
    gl.uniform1i(loc.u_motifKind, motifKind);
    gl.uniform1i(loc.u_propEnabled, propCfg.enabled ? 1 : 0);
    gl.uniform2f(loc.u_propTip, propTip[0], propTip[1]);
    gl.uniform3f(loc.u_propTint, propTint[0], propTint[1], propTint[2]);
    gl.uniform1f(loc.u_propGain, typeof propCfg.gain === "number" ? propCfg.gain : 0.9);
    gl.uniform4f(loc.u_faceLock, faceBox[0], faceBox[1], faceBox[2], faceBox[3]);
    gl.uniform1i(loc.u_glintCount, glintCount);
    if (loc.u_glints) gl.uniform4fv(loc.u_glints, glintsArr);

    gl.uniform1i(loc.u_bg, 0);
    gl.uniform1i(loc.u_mid, 1);
    gl.uniform1i(loc.u_fg, 2);
    gl.uniform1i(loc.u_map, 3);
    gl.uniform1i(loc.u_spec, 4);

    var texSlots = [
      { unit: 0, url: card.layers.bg, tex: createPlaceholderTex(gl, [0, 0, 0, 255]) },
      { unit: 1, url: card.layers.mid, tex: createPlaceholderTex(gl, [0, 0, 0, 0]) },
      { unit: 2, url: card.layers.fg, tex: createPlaceholderTex(gl, [0, 0, 0, 0]) },
      { unit: 3, url: card.layers.map, tex: createPlaceholderTex(gl, [128, 0, 128, 0]) },
      { unit: 4, url: card.layers.spec || null, tex: createPlaceholderTex(gl, [128, 128, 128, 0]) }
    ];

    var destroyed = false;
    var loadedCount = 0;
    var requiredCount = card.layers.spec ? 5 : 4;
    var fadeVal = 0;
    var popProgress = 0;

    for (var ti = 0; ti < texSlots.length; ti++) {
      if (!texSlots[ti].url) continue;
      (function (slot) {
        var img = new global.Image();
        img.onload = function () {
          if (destroyed) return;
          gl.activeTexture(gl.TEXTURE0 + slot.unit);
          gl.bindTexture(gl.TEXTURE_2D, slot.tex);
          gl.pixelStorei(gl.UNPACK_FLIP_Y_WEBGL, false);
          gl.texImage2D(gl.TEXTURE_2D, 0, gl.RGBA, gl.RGBA, gl.UNSIGNED_BYTE, img);
          loadedCount++;
        };
        img.src = slot.url;
      })(texSlots[ti]);
    }

    function resize() {
      if (destroyed) return;
      var rect = containerEl.getBoundingClientRect();
      var dpr = Math.min(global.devicePixelRatio || 1, 2.0);
      var w = Math.max(240, Math.round((rect.width || 360) * dpr));
      var h = Math.max(300, Math.round((rect.height || 520) * dpr));
      var maxDim = 1600;
      if (w > maxDim || h > maxDim) {
        var s = maxDim / Math.max(w, h);
        w = Math.round(w * s);
        h = Math.round(h * s);
      }
      if (canvas.width !== w || canvas.height !== h) {
        canvas.width = w;
        canvas.height = h;
      }
      gl.viewport(0, 0, canvas.width, canvas.height);
    }
    resize();

    var matR = new Float32Array(9);
    var matRT = new Float32Array(9);

    // Bouncy 2nd-order spring state for tilt + character pull-out + card scale
    var curYaw = 0, vYaw = 0, targetYaw = 0;
    var curPitch = 0, vPitch = 0, targetPitch = 0;
    var curPull = 0, vPull = 0, targetPull = 0;
    var curPullX = 0, vPullX = 0, targetPullX = 0;
    var curPullY = 0, vPullY = 0, targetPullY = 0;
    var curScale = 1, vScale = 0, targetScale = 1;

    var gyroVelX = 0;
    var gyroVelY = 0;
    var timeAcc = 0;
    var dragging = false;
    var downX = 0, downY = 0, downTs = 0, movedDuringDrag = false;
    var lastTouchTs = 0;
    var lastGyroTs = 0;
    var cachedRect = containerEl.getBoundingClientRect();
    var rafId = 0;
    var lastTs = performance.now();

    function onPointerDown(e) {
      cachedRect = containerEl.getBoundingClientRect();
      dragging = true;
      downX = e.clientX;
      downY = e.clientY;
      downTs = Date.now();
      movedDuringDrag = false;
      lastTouchTs = downTs;
      targetPull = 0.92;
      targetScale = 1.045;
      if (typeof HoloPack.haptic === "function") HoloPack.haptic("light");
      onPointerMove(e);
    }
    function onPointerMove(e) {
      if (!dragging && e.pointerType === "touch") return;
      var r = cachedRect && cachedRect.width ? cachedRect : (cachedRect = containerEl.getBoundingClientRect());
      var nx = Math.max(-1, Math.min(1, ((e.clientX - r.left) / Math.max(1, r.width)) * 2 - 1));
      var ny = Math.max(-1, Math.min(1, ((e.clientY - r.top) / Math.max(1, r.height)) * 2 - 1));
      if (dragging && Math.hypot(e.clientX - downX, e.clientY - downY) > 7) {
        movedDuringDrag = true;
      }
      targetYaw = nx * 30;
      targetPitch = -ny * 22;
      lastTouchTs = Date.now();
      if (dragging) {
        var mag = Math.min(1.2, Math.hypot(nx, ny));
        targetPull = Math.min(1.18, 0.90 + mag * 0.26);
        targetPullX = nx * 0.068;
        targetPullY = ny * 0.052;
        targetScale = 1.045;
      } else {
        targetPull = 0.24 * Math.hypot(nx, ny);
        targetPullX = nx * 0.022;
        targetPullY = ny * 0.016;
        targetScale = 1.015;
      }
    }
    function onPointerUp() {
      if (!dragging) return;
      var elapsed = Date.now() - downTs;
      dragging = false;
      lastTouchTs = Date.now();
      if (!movedDuringDrag && elapsed < 280) {
        vPull += 7.5;
        vScale += 0.42;
      }
      targetPull = 0;
      targetPullX = 0;
      targetPullY = 0;
      targetScale = 1.0;
      targetYaw = 0;
      targetPitch = 0;
    }
    function onPointerLeave() {
      dragging = false;
      targetPull = 0;
      targetPullX = 0;
      targetPullY = 0;
      targetScale = 1.0;
      targetYaw = 0;
      targetPitch = 0;
    }

    containerEl.addEventListener("pointerdown", onPointerDown);
    containerEl.addEventListener("pointermove", onPointerMove);
    global.addEventListener("pointerup", onPointerUp);
    global.addEventListener("pointercancel", onPointerUp);
    containerEl.addEventListener("pointerleave", onPointerLeave);
    global.addEventListener("resize", resize);

    var unsubGyro = null;
    if (HoloPack.gyro && typeof HoloPack.gyro.subscribe === "function") {
      HoloPack.gyro.reset();
      unsubGyro = HoloPack.gyro.subscribe(function (g) {
        if (destroyed || dragging) return;
        if (Date.now() - lastTouchTs < 750) return;
        var mag = Math.hypot(g.nx, g.ny);
        targetYaw = g.nx * 28;
        targetPitch = -g.ny * 21;
        targetPull = Math.min(0.75, Math.max(0, (mag - 0.10) * 0.90));
        targetPullX = g.nx * 0.032;
        targetPullY = g.ny * 0.024;
        targetScale = 1.0 + Math.min(0.025, mag * 0.03);
        gyroVelX = g.vx || 0;
        gyroVelY = g.vy || 0;
        if (mag > 0.05 || Math.hypot(gyroVelX, gyroVelY) > 0.08) {
          lastGyroTs = Date.now();
        }
      });
    }

    function renderFrame(now) {
      if (destroyed) return;
      var dt = Math.min(0.038, Math.max(0.004, (now - lastTs) / 1000));
      lastTs = now;
      timeAcc += dt * 1.15;

      var popAmt = 1.0;
      if (loadedCount >= requiredCount) {
        if (fadeVal < 1) fadeVal = Math.min(1, fadeVal + dt * 5.2);
        if (popProgress < 1) popProgress = Math.min(1, popProgress + dt * 1.45);
        if (popProgress < 1) {
          var tP = popProgress;
          popAmt = 1.0 - Math.exp(-5.8 * tP) * (Math.cos(8.5 * tP) + 0.12 * Math.sin(8.5 * tP));
        }
      }

      var nowWall = Date.now();
      var idlePose = !dragging && (nowWall - lastTouchTs > 1800) && (nowWall - lastGyroTs > 1800);
      var goalYaw = idlePose ? (13.5 * Math.sin(timeAcc * 0.92)) : targetYaw;
      var goalPitch = idlePose ? (7.5 * Math.cos(timeAcc * 0.72)) : targetPitch;

      // Second-order bouncy spring integration
      var kAng = 195, cAng = 17;
      vYaw += ((goalYaw - curYaw) * kAng - vYaw * cAng) * dt;
      vPitch += ((goalPitch - curPitch) * kAng - vPitch * cAng) * dt;
      curYaw += vYaw * dt;
      curPitch += vPitch * dt;

      var kPull = 225, cPull = 16;
      vPull += ((targetPull - curPull) * kPull - vPull * cPull) * dt;
      vPullX += ((targetPullX - curPullX) * kPull - vPullX * cPull) * dt;
      vPullY += ((targetPullY - curPullY) * kPull - vPullY * cPull) * dt;
      curPull += vPull * dt;
      curPullX += vPullX * dt;
      curPullY += vPullY * dt;

      vScale += ((targetScale - curScale) * 210 - vScale * 18) * dt;
      curScale += vScale * dt;

      gyroVelX *= Math.exp(-dt * 4.0);
      gyroVelY *= Math.exp(-dt * 4.0);

      var w = canvas.width;
      var h = canvas.height;
      var cw = Math.min(w * 0.70, h * 0.82 * 0.75);
      var ch = cw * (4.0 / 3.0);
      var dCam = 3.8 * cw;
      var yawNorm = Math.max(-1, Math.min(1, curYaw / 24.0));
      var roll = 1.6 * yawNorm;
      var hoverY = -0.011 * h * yawNorm;
      makeRotMats(matR, matRT, curYaw, curPitch, roll);

      for (var u = 0; u < texSlots.length; u++) {
        gl.activeTexture(gl.TEXTURE0 + texSlots[u].unit);
        gl.bindTexture(gl.TEXTURE_2D, texSlots[u].tex);
      }

      gl.uniform2f(loc.u_res, w, h);
      gl.uniform2f(loc.u_cardSize, cw, ch);
      gl.uniform1f(loc.u_dCam, dCam);
      gl.uniform1f(loc.u_time, timeAcc);
      gl.uniform1f(loc.u_yaw, curYaw);
      gl.uniform1f(loc.u_pitch, curPitch);
      gl.uniform1f(loc.u_hoverY, hoverY);
      gl.uniform1f(loc.u_fade, fadeVal);
      gl.uniform1f(loc.u_popAmt, popAmt);
      gl.uniform1f(loc.u_popPull, curPull);
      gl.uniform2f(loc.u_charPull, curPullX, curPullY);
      gl.uniform1f(loc.u_cardScale, curScale);
      gl.uniform2f(loc.u_gyroVel, gyroVelX, gyroVelY);
      gl.uniform1i(loc.u_holoPattern, activeHoloPattern);
      gl.uniform1i(loc.u_materialPreset, activeMaterialPreset);
      gl.uniform1i(loc.u_bgMode, activeBgMode);
      gl.uniformMatrix3fv(loc.u_R, false, matR);
      gl.uniformMatrix3fv(loc.u_RT, false, matRT);

      gl.drawArrays(gl.TRIANGLE_STRIP, 0, 4);
      rafId = requestAnimationFrame(renderFrame);
    }

    rafId = requestAnimationFrame(renderFrame);

    return {
      setCraft: function (mode) {
        if (mode === "starburst") {
          activeHoloPattern = 0;
          activeMaterialPreset = 0;
        } else if (mode === "cracked") {
          activeHoloPattern = 3;
          activeMaterialPreset = 2;
        } else if (mode === "gold") {
          activeHoloPattern = 4;
          activeMaterialPreset = 3;
        } else {
          activeHoloPattern = origHoloPattern;
          activeMaterialPreset = origMaterialPreset;
        }
      },
      setBgMode: function (mode) {
        var m = Number(mode);
        activeBgMode = isNaN(m) ? 0 : Math.max(0, Math.min(2, Math.round(m)));
      },
      resize: resize,
      destroy: function () {
        if (destroyed) return;
        destroyed = true;
        if (rafId) {
          cancelAnimationFrame(rafId);
          rafId = 0;
        }
        if (unsubGyro) {
          unsubGyro();
          unsubGyro = null;
        }
        containerEl.removeEventListener("pointerdown", onPointerDown);
        containerEl.removeEventListener("pointermove", onPointerMove);
        global.removeEventListener("pointerup", onPointerUp);
        global.removeEventListener("pointercancel", onPointerUp);
        containerEl.removeEventListener("pointerleave", onPointerLeave);
        global.removeEventListener("resize", resize);

        try {
          for (var d = 0; d < texSlots.length; d++) {
            gl.deleteTexture(texSlots[d].tex);
          }
          if (vbo) gl.deleteBuffer(vbo);
          if (prog) gl.deleteProgram(prog);
          if (vs) gl.deleteShader(vs);
          if (fs) gl.deleteShader(fs);
          var loseExt = gl.getExtension("WEBGL_lose_context");
          if (loseExt) loseExt.loseContext();
        } catch (eFree) {}
        if (canvas.parentNode) canvas.parentNode.removeChild(canvas);
      }
    };
  }

  HoloPack.sarWebGL = {
    mount: mountSarWebGL
  };
})(window);
