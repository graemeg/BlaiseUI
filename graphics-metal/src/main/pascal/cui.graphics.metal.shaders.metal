// Blaise Canvas UI
// Copyright (c) 2026 Graeme Geldenhuys
// SPDX-License-Identifier: Apache-2.0 WITH Swift-exception
// Licensed under the Apache License v2.0 with Runtime Library Exception.
// See LICENSE file in the project root for full license terms.
//
// The GPU renderer's shader (docs/rendering-design.adoc, D32, D35).
//
// One pipeline draws every instance of a TGpuFrame.  The fragment function
// is cui.graphics.gpu.reference's ShadePixel: keep the two in step.  It
// works in the software renderer's integer arithmetic (8-bit coverage,
// MulDiv255, premultiplied ARGB), and only the final blend is done by the
// GPU.  Compiled at run time from this source (embedded with {$EMBEDSTR}).

#include <metal_stdlib>
using namespace metal;

// TGpuInstance in cui.graphics.gpu.frame.
struct Inst {
  float4 quad;      // x0, y0, x1, y1
  float4 shape;     // left, top, right, bottom
  float4 radii;     // tl, tr, br, bl
  float4 inv0;      // a, b, c, d
  float4 inv1;      // e, f, g0x, g0y
  float4 grad;      // g1x, g1y, radius, -
  uint4 kinds;      // coverage kind, paint kind, flags, colour (ARGB)
  uint4 data;       // opacity, data offset, image width, image height
  int4 mask;        // offset, left, top, stride
  int4 clip;        // offset, left, top, stride
};

constant uint ckFull = 0, ckRect = 1, ckRoundRect = 2, ckMask = 3;
constant uint gpSolid = 0, gpLinear = 1, gpRadial = 2, gpImageNearest = 3,
              gpImageBilinear = 4, gpLayer = 5;
constant uint gfClipMask = 1;

struct VOut {
  float4 pos [[position]];
  uint iid [[flat]];
};

vertex VOut quad_vs(uint vid [[vertex_id]], uint iid [[instance_id]],
                    device const Inst *insts [[buffer(0)]],
                    constant float2 &viewport [[buffer(1)]]) {
  float4 q = insts[iid].quad;
  float2 c = float2(float(vid & 1), float(vid >> 1));
  float2 p = mix(q.xy, q.zw, c);
  VOut o;
  o.pos = float4(p.x / viewport.x * 2.0 - 1.0, 1.0 - p.y / viewport.y * 2.0, 0.0, 1.0);
  o.iid = iid;
  return o;
}

static uint muldiv255(uint a, uint b) {
  uint t = a * b + 128;
  return (t + (t >> 8)) >> 8;
}

static uint scale255(uint px, uint f) {
  if (f >= 255) return px;
  if (f == 0) return 0;
  return (muldiv255((px >> 24) & 255, f) << 24) | (muldiv255((px >> 16) & 255, f) << 16)
       | (muldiv255((px >> 8) & 255, f) << 8) | muldiv255(px & 255, f);
}

static uint lerp8(uint a, uint b, uint f) {
  return min(muldiv255(a, 255 - f) + muldiv255(b, f), 255u);
}

static uint lerppx(uint a, uint b, uint f) {
  return (lerp8((a >> 24) & 255, (b >> 24) & 255, f) << 24)
       | (lerp8((a >> 16) & 255, (b >> 16) & 255, f) << 16)
       | (lerp8((a >> 8) & 255, (b >> 8) & 255, f) << 8)
       | lerp8(a & 255, b & 255, f);
}

static int round_half_up(float v) {
  return v >= 0.0 ? int(floor(v + 0.5)) : -int(floor(-v + 0.5));
}

static float rect_coverage(int px, int py, float4 s) {
  float cx = saturate(min(float(px + 1), s.z) - max(float(px), s.x));
  float cy = saturate(min(float(py + 1), s.w) - max(float(py), s.y));
  return cx * cy;
}

static float round_rect_coverage(int px, int py, float4 s, float4 radii) {
  float result = rect_coverage(px, py, s);
  float cx = float(px) + 0.5;
  float cy = float(py) + 0.5;
  bool left = cx < (s.x + s.z) * 0.5;
  bool top = cy < (s.y + s.w) * 0.5;
  float r = top ? (left ? radii.x : radii.y) : (left ? radii.w : radii.z);
  if (r <= 0.0) return result;
  float ccx = left ? s.x + r : s.z - r;
  float ccy = top ? s.y + r : s.w - r;
  bool in_corner = (left ? cx < ccx : cx > ccx) && (top ? cy < ccy : cy > ccy);
  if (!in_corner) return result;
  float dx = cx - ccx;
  float dy = cy - ccy;
  float d = sqrt(dx * dx + dy * dy) - r;
  return min(result, saturate(0.5 - d));
}

static uint image_pixel(device const Inst &I, device const uint *pixels, int x, int y) {
  int w = int(I.data.z), h = int(I.data.w);
  x = clamp(x, 0, w - 1);
  y = clamp(y, 0, h - 1);
  return pixels[I.data.y + uint(y) * uint(w) + uint(x)];
}

static uint pack(float4 c) {
  uint4 b = uint4(round(saturate(c) * 255.0));
  return (b.a << 24) | (b.r << 16) | (b.g << 8) | b.b;
}

static uint paint_at(device const Inst &I, device const uint *pixels, int px, int py,
                     texture2d<float, access::read> layer) {
  uint kind = I.kinds.y;
  if (kind == gpSolid) return I.kinds.w;
  if (kind == gpLayer) return pack(layer.read(uint2(px, py)));
  float x = float(px) + 0.5, y = float(py) + 0.5;
  float ppx = I.inv0.x * x + I.inv0.z * y + I.inv1.x;
  float ppy = I.inv0.y * x + I.inv0.w * y + I.inv1.y;
  if (kind == gpLinear || kind == gpRadial) {
    float t;
    if (kind == gpLinear) {
      float dx = I.grad.x - I.inv1.z, dy = I.grad.y - I.inv1.w;
      float len2 = dx * dx + dy * dy;
      t = len2 == 0.0 ? 0.0 : ((ppx - I.inv1.z) * dx + (ppy - I.inv1.w) * dy) / len2;
    } else {
      float dx = ppx - I.inv1.z, dy = ppy - I.inv1.w;
      t = I.grad.z <= 0.0 ? 1.0 : sqrt(dx * dx + dy * dy) / I.grad.z;
    }
    uint spread = (I.kinds.z >> 1) & 3;
    if (spread == 1) {
      t = t - floor(t);
    } else if (spread == 2) {
      float f = t - 2.0 * floor(t / 2.0);
      t = f > 1.0 ? 2.0 - f : f;
    }
    int idx = clamp(round_half_up(t * 255.0), 0, 255);
    return pixels[I.data.y + uint(idx)];
  }
  if (I.data.z == 0 || I.data.w == 0) return 0;
  if (kind == gpImageNearest)
    return image_pixel(I, pixels, int(floor(ppx)), int(floor(ppy)));
  float fx = ppx - 0.5, fy = ppy - 0.5;
  int ix = int(floor(fx)), iy = int(floor(fy));
  uint wx = uint(round_half_up((fx - float(ix)) * 255.0));
  uint wy = uint(round_half_up((fy - float(iy)) * 255.0));
  return lerppx(lerppx(image_pixel(I, pixels, ix, iy), image_pixel(I, pixels, ix + 1, iy), wx),
                lerppx(image_pixel(I, pixels, ix, iy + 1), image_pixel(I, pixels, ix + 1, iy + 1), wx),
                wy);
}

fragment float4 quad_fs(VOut in [[stage_in]],
                        device const Inst *insts [[buffer(0)]],
                        device const uchar *coverage [[buffer(1)]],
                        device const uint *pixels [[buffer(2)]],
                        texture2d<float, access::read> layer [[texture(0)]]) {
  device const Inst &I = insts[in.iid];
  int px = int(floor(in.pos.x));
  int py = int(floor(in.pos.y));
  uint cov;
  switch (I.kinds.x) {
    case ckFull: cov = 255; break;
    case ckRect: cov = uint(floor(rect_coverage(px, py, I.shape) * 255.0 + 0.5)); break;
    case ckRoundRect:
      cov = uint(floor(round_rect_coverage(px, py, I.shape, I.radii) * 255.0 + 0.5));
      break;
    default:
      cov = coverage[I.mask.x + (py - I.mask.z) * I.mask.w + (px - I.mask.y)];
      break;
  }
  if ((I.kinds.z & gfClipMask) != 0)
    cov = muldiv255(cov, coverage[I.clip.x + (py - I.clip.z) * I.clip.w + (px - I.clip.y)]);
  if (I.data.x < 255)
    cov = muldiv255(cov, I.data.x);
  if (cov == 0) discard_fragment();
  uint src = scale255(paint_at(I, pixels, px, py, layer), cov);
  return float4(float((src >> 16) & 255), float((src >> 8) & 255), float(src & 255),
                float(src >> 24)) / 255.0;
}
