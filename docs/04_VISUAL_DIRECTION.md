# 04 - Art direction and user experience

## Target aesthetic

A handcrafted, stylized 3D medieval-fantasy diorama: warm wood, pale plaster, varied roofs, winding paths, lush forests, softly rolling hills, a sparkling river, smoke from chimneys and tiny people with distinct silhouettes. Cozy and inviting at peace, dramatic during disasters. Reference the atmosphere of Tiny Glade, Foundation, Fabledom and Black & White without replicating proprietary art or interface elements.

Visual quality is a P0 deliverable. A working debug view of boxes is not a release. Prioritize a small, polished asset kit and coherent lighting over dozens of poorly modeled buildings.

## Rendering design

- Babylon.js scene with perspective orbital camera, pan, zoom, smooth follow, edge/drag controls, close inspection and overview. Optional orthographic toggle. Pointer picking and terrain raycast. Camera collision/clamps.
- Seeded heightfield with natural terrain contours and material blending; logical tiles remain invisible by default. Flat buildable regions, passable routes and visible rivers must agree with simulation. A visual river is not passable unless a bridge/ford is represented in rules.
- Reusable modular building kit: cottages, farm, market, workshop, shrine, storehouse. Varied roof shapes, windows, doors, shutters, chimneys, material palettes; interior simulation may be abstracted. Procedural dressing: fences, carts, barrels, hay, flowers, rocks and signage.
- Characters: stylized silhouettes, varied hair/clothing/colors, occupation-specific props, selectable names; shared skeleton/animation sets or convincing procedural walk/work/carry/idle animations. Transition between states and interpolate positions. Do not promise full animation library in one week.
- Vegetation: clustered trees with variation, grass/flowers at close range, wind motion; use instances and distance culling. Water: animated normals/reflections or inexpensive shader approximation. Subtle ambient occlusion, tasteful bloom, fog, directional sun, shadows. Day/night sky color, lantern emissives, window lights. Weather effects for rain/drought/fire, visible local miracle effects.
- Atmosphere: layered ambient audio (wind, birds, water, market, rain, footsteps, workshop), user volume controls; audio starts only following user interaction. P1 if time constrained. Original or licensed assets only; respect audio/asset licensing.

## UI layout

Central world occupies most screen. Compact top bar: day/time, population, reserves, pause/speed, settings. Left or bottom god palette with large readable icons grouped by hand, creation, nature, miracles, mind, society. Right collapsible character/structure inspector with portrait, needs, traits, possessions, action rationale, beliefs, relationships, memories. Bottom collapsible world history and alerts; prayer notifications lead to petition location. Optional relationship graph and economy chart. Hover details, search/filter characters, keyboard shortcuts, pause while editing optional. Avoid dashboard clutter; show deeper data on demand.

## God-mode interaction

Make powers physical and satisfying: cursor hand silhouette, hovered outline, grab/lift feedback, valid drop ghost, animated carry, brush radius preview, drag painting, visible particles, sound, confirmation for large destructive interventions, clear affected counts, cancel before commit. Simulation controls remain usable while AI is offline. Natural-language console is supplementary, never the main interaction method. Player actions preview explicit changes and show success/rejection. Implement one polished interaction end to end before broadening.

## Asset pipeline

T00 creates a visual target screenshot and a small art bible: palette, silhouettes, scale, terrain material, lighting presets. Asset engineer builds procedural Blender Python generators or Babylon mesh generators, exports GLB, checks scale/origin/materials, stores seeds and sources, generates thumbnails. Prefer curated CC0/public-domain or compatible licensed free asset packs where faster than procedural authoring; verify each actual license and attribution, keep source URL/license/author in `assets/LICENSES.md`. No unlicensed models or fabricated asset availability. Procedural assets may be generated offline by script. No dependency on image generation APIs at runtime. If Blender is absent, use engine geometry with intentional design, not basic placeholders.

## Performance and profiles

Target 60 FPS at 1080p on a reasonable discrete GPU and 30 FPS minimum on tested lower profile; report actual hardware and measured frame times, not universal promises. Test 30 and 100 characters. Default same-machine profile: 30 FPS cap (or 60 when user chooses), medium/low shadows, modest particles, no expensive reflections; remote inference profile can default higher. Configurable resolution scale, shadow resolution/distance, vegetation density, particles, AA and post-processing. Instancing, shared materials, merged static meshes where useful, LODs, spatial culling, animation reuse, texture atlases, avoid per-frame React updates and allocations. Reduce graphics quality gracefully rather than throttling simulation silently. Render only when visible or use low FPS while unfocused; do not assume hidden browser means inference should continue.

## Visual acceptance

Capture screenshots from actual browser at wide overview and close market, noon/night, rain/fire/miracle, character inspector and god hand. Compare to art bible, check clipping, readability, cohesion, aliasing, repeated obvious assets, pop-in and frame pacing. Use Playwright for repeatable screenshots with fixed seed/time/camera. Human visual review mandatory; screenshots are evidence, not automatic proof of artistic quality. Include final screenshots and hardware settings in release report.

## Original concept-art references

Read [the concept-art guide](../references/README.md) before creating the art bible. The primary environment reference is the settlement scene below; the other two images cover divine interaction and close-up marketplace detail.

![Primary settlement art direction](../references/02-settlement-art-direction.png)

![Divine interaction](../references/01-divine-hand.png)

![Marketplace detail](../references/03-marketplace-detail.png)

These images are generated aspirational concept art, not rendered gameplay or production-ready meshes. T00 must translate their composition, palette, materials and silhouettes into a measured real-time prototype. Prioritize a small polished environment and good lighting over cinematic complexity. Preserve the same-machine Ollama performance requirements.
