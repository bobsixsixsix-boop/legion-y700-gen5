#version 140

uniform sampler2D previousTexture;
uniform sampler2D currentTexture;
uniform float blendFactor;
uniform float brightness;
uniform float cover;   // y700: 1 = the blurred cover layer behind the turning picture

in vec2 texcoord0;

out vec4 fragColor;

vec4 sampleMix(vec2 uv, float bias)
{
    return mix(texture(previousTexture, uv, bias), texture(currentTexture, uv, bias), blendFactor);
}

void main()
{
    vec4 c;
    if (cover > 0.5) {
        // 3 x 3 taps on mip level ~4.5: a soft blur of roughly 60 px on the 2560 px side
        c = vec4(0.0);
        for (int i = -1; i <= 1; i++) {
            for (int j = -1; j <= 1; j++) {
                c += sampleMix(texcoord0 + vec2(float(i), float(j)) * 0.018, 4.5);
            }
        }
        c /= 9.0;
    } else {
        c = sampleMix(texcoord0, 0.0);
    }
    fragColor = c * vec4(vec3(brightness), 1.0);
}
