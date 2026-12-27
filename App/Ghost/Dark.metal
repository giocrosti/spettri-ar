#include <metal_stdlib>
using namespace metal;

// Il buio della partita, in un solo passaggio sull'immagine finita. Tutto e' nello spazio della
// telecamera (z negativa davanti); `z` e' sempre la distanza lungo lo sguardo, positiva.

struct DarkRoom {
    float4 light;   // luce della stanza, torcia, luce minima dell'arma, larghezza su altezza
    float4 lens;    // proiezione: P00, P11, P20, P21
    float4 depth;   // proiezione: P22, P32; esponente della luce; profondita' disponibile
    float4 floor;   // piano del pavimento: normale e distanza
    uint4 counts;   // segni, occhi
};

struct DarkSign {
    float4 center;  // xyz, raggio interno (solo tondi)
    float4 across;  // meta' larghezza divisa per il suo quadrato; w = 1 se tondo
    float4 up;
    float4 normal;
};

struct DarkEye {
    float4 place;   // xyz, raggio
    float4 color;
};

kernel void darkRoom(texture2d<float, access::read> source [[texture(0)]],
                     depth2d<float, access::read> depths [[texture(1)]],
                     texture2d<float, access::write> target [[texture(2)]],
                     constant DarkRoom &room [[buffer(0)]],
                     constant DarkSign *signs [[buffer(1)]],
                     constant DarkEye *eyes [[buffer(2)]],
                     uint2 at [[thread_position_in_grid]]) {
    const float2 size = float2(target.get_width(), target.get_height());
    const float2 place = (float2(at) + 0.5) / size;
    const float2 ndc = float2(place.x * 2 - 1, 1 - place.y * 2);
    const float3 ray = float3((ndc + room.lens.zw) / room.lens.xy, -1);

    // Dove il gioco non ha disegnato niente la profondita' manca: vale il pavimento, che si conosce, o una stanza media.
    // Un numero enorme e non l'infinito: la matematica veloce di Metal non lo garantisce.
    float solid = 1e6;
    if (room.depth.w > 0) {
        const uint2 extent = uint2(depths.get_width(), depths.get_height());
        const float raw = depths.read(min(uint2(place * float2(extent)), extent - 1));
        const float z = room.depth.y / (raw + room.depth.x);
        if (z > 0.01 && z < 60) { solid = z; }
    }
    float z = solid;
    if (z > 1e5) {
        const float slope = dot(room.floor.xyz, ray);
        const float ground = abs(slope) > 1e-4 ? room.floor.w / slope : -1;
        z = ground > 0.2 ? min(ground, 4.0) : 4.0;
    }

    // Lo stesso conto di `Darkness.beam`.
    const float offset = length(float2(ndc.x * room.light.w, ndc.y)) * 0.5;
    const float cone = 1 - smoothstep(0.22, 0.45, offset);
    const float fall = 1 - 0.65 * saturate((z * length(ray) - 2) / 3);
    const float ambient = room.light.x;
    float light = mix(ambient, 1.0, cone * fall * room.light.y);
    if (solid < 0.75) { light = max(light, room.light.z); }

    // Vortici, urli e cerchi a terra si vedono anche fuori dal cono.
    for (uint index = 0; index < room.counts.x; index++) {
        constant DarkSign &sign = signs[index];
        const float slope = dot(sign.normal.xyz, ray);
        if (abs(slope) < 1e-4) { continue; }
        const float t = dot(sign.normal.xyz, sign.center.xyz) / slope;
        if (t < 0.05 || t > solid + 0.15) { continue; }
        const float3 way = ray * t - sign.center.xyz;
        const float2 local = float2(dot(way, sign.across.xyz), dot(way, sign.up.xyz));
        const bool round = sign.across.w > 0;
        const float reach = round ? length(local) : max(abs(local.x), abs(local.y));
        if (reach < 1 && (!round || reach > sign.center.w)) { light = max(light, 0.92); }
    }

    const float3 seen = source.read(at).rgb;
    // Al buio l'occhio perde i colori e vira al freddo.
    const float grey = dot(seen, float3(0.30, 0.59, 0.11));
    const float3 cold = mix(seen, grey * float3(0.82, 0.94, 1.16), 0.45 * (1 - light));
    float3 color = cold * pow(light, room.depth.z);

    const float dark = 1 - ambient;
    for (uint index = 0; index < room.counts.y; index++) {
        const float3 eye = eyes[index].place.xyz;
        const float away = -eye.z;
        // Una mano di margine: la stoffa sta appena davanti alla pupilla.
        if (away < 0.1 || solid < away - 0.12) { continue; }
        const float far = distance(ray.xy, eye.xy / away);
        const float wide = max(eyes[index].place.w / away, 0.0022);
        if (far > wide * 6) { continue; }
        const float core = 1 - smoothstep(wide * 0.6, wide * 1.2, far);
        const float halo = exp(-far * far / (wide * wide * 5)) * 0.35;
        color = max(color, eyes[index].color.rgb * (core + halo) * dark);
    }
    target.write(float4(color, 1), at);
}
