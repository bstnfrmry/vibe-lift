#include <SwiftUI/SwiftUI_Metal.h>
using namespace metal;

/// A wave that starts where you tapped, and bends and lights what it passes over.
[[ stitchable ]] half4 ripple(float2 position, SwiftUI::Layer layer, float2 origin, float time) {
    float2 away = position - origin;
    float d = length(away);
    float t = time - d / 1100.0;
    if (t <= 0 || d < 0.001) return layer.sample(position);
    float wave = 9.0 * sin(16.0 * t) * exp(-7.0 * t);
    half4 c = layer.sample(position + wave * away / d);
    c.rgb += half3(0.035 * wave) * c.a;
    return c;
}
