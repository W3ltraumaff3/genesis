# GENESIS original concept art

These three AI-generated images are aspirational art-direction references, not screenshots, production-ready assets, or evidence of achieved rendering performance. Use them as a coherent style target. Do not copy the images into the playable world as substitutes for real 3D geometry.

## Primary environment reference

![Settlement art direction](02-settlement-art-direction.png)

Use this as the principal target for the art bible: warm terracotta roofs, cream plaster, dark timber, stone foundations, irregular paths, layered vegetation, saturated foliage, golden sunlight and a landmark shrine. Start with one compact valley and a modular asset kit rather than attempting the full distant landscape.

## Divine interaction reference

![Divine hand](01-divine-hand.png)

Use the luminous hand, gold-blue particle trails and lift feedback as inspiration for a readable physical interaction. Implement a reusable hand mesh or stylized cursor, emissive material, selection highlight and bounded particle effects. The enormous cinematic hand and high-detail effects are aspirational; a smaller responsive game-scale version is acceptable.

## Close-up reference

![Marketplace detail](03-marketplace-detail.png)

Use the occupational silhouettes, shared clothing palettes, market stalls, props and village activity as close-camera references. Use simplified geometry, reusable rigs and animations, texture atlases and instancing rather than reproducing every detail.

## Feasible implementation target

- Babylon.js with WebGL 2 fallback; WebGPU is optional when supported.
- Stylized low-to-mid-poly meshes with strong silhouettes, beveled edges, modular buildings and consistent palette; avoid photorealism.
- One sun light with configurable shadows, environment lighting, fog, inexpensive water and selective emissive effects. Avoid expensive real-time global illumination and mandatory screen-space reflections.
- Instance foliage and repeated props, share materials and animations, use LOD and culling. Keep graphics and local inference independent.
- Build the primary settlement overview first. Capture actual fixed-camera screenshots at wide and close views and compare for color, composition, readability and atmosphere, not pixel-perfect fidelity.
- Measure actual performance with Ollama active on the same machine; reduce decorative density and shadow quality before compromising the core interaction and visual identity.

These references define aesthetic direction, not a promise of cinematic fidelity within the first week.
