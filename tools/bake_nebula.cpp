// Offline bake of the two original domain-warped sky fields. See docs/world.md.
#include <png.h>
#include <cmath>
#include <cstdio>
#include <vector>

struct Vec { float x, y, z; };

static float fract(float x) { return x - std::floor(x); }

// Same float hash and cubic interpolation as hash13/vnoise in sky.gdshader.
static float hash13(float x, float y, float z) {
    x = fract(x * 0.1031f);
    y = fract(y * 0.1031f);
    z = fract(z * 0.1031f);
    float k = x * (z + 31.32f) + y * (y + 31.32f) + z * (x + 31.32f);
    return fract(((x + k) + (y + k)) * (z + k));
}

static float smooth(float x) { return x * x * (3 - 2 * x); }
static float mix(float a, float b, float t) { return a + (b - a) * t; }

static float noise(Vec p) {
    float x = std::floor(p.x), y = std::floor(p.y), z = std::floor(p.z);
    float u = smooth(p.x - x), v = smooth(p.y - y), w = smooth(p.z - z);
    auto slice = [&](float h) {
        return mix(mix(hash13(x, y, h), hash13(x + 1, y, h), u),
                   mix(hash13(x, y + 1, h), hash13(x + 1, y + 1, h), u), v);
    };
    return mix(slice(z), slice(z + 1), w);
}

static float fbm(Vec p, int octaves) {
    float value = 0, weight = 0.5f;
    for (int i = 0; i < octaves; ++i) {
        value += weight * noise(p);
        p = {p.x * 2.13f + 7.7f, p.y * 2.13f + 7.7f, p.z * 2.13f + 7.7f};
        weight *= 0.5f;
    }
    return value;
}

static unsigned char field(Vec d, Vec seed) {
    float warp = 1.35f * fbm({d.x * 1.35f + seed.x * 1.71f,
                              d.y * 1.35f + seed.y * 1.71f,
                              d.z * 1.35f + seed.z * 1.71f}, 2);
    float density = fbm({d.x * 2.45f + seed.x + warp,
                         d.y * 2.45f + seed.y + warp,
                         d.z * 2.45f + seed.z + warp}, 3);
    return static_cast<unsigned char>(std::lround(255 * density));
}

int main() {
    constexpr int width = 1024, height = 512;
    constexpr double pi = 3.141592653589793;
    std::vector<unsigned char> pixels(width * height * 3);
    for (int y = 0; y < height; ++y) {
        double lat = pi * ((y + 0.5) / height - 0.5);
        for (int x = 0; x < width; ++x) {
            double lon = 2 * pi * ((x + 0.5) / width - 0.5);
            Vec d = {float(std::cos(lat) * std::cos(lon)), float(std::sin(lat)),
                     float(std::cos(lat) * std::sin(lon))};
            int i = 3 * (y * width + x);
            pixels[i] = field(d, {0, 0, 0});
            pixels[i + 1] = field(d, {5.3f, 1.2f, 8.4f});
        }
    }
    png_image image{};
    image.version = PNG_IMAGE_VERSION;
    image.width = width;
    image.height = height;
    image.format = PNG_FORMAT_RGB;
    if (!png_image_write_to_file(&image, "nebula_density.png", 0, pixels.data(), 0, nullptr)) {
        std::fprintf(stderr, "%s\n", image.message);
        return 1;
    }
}
