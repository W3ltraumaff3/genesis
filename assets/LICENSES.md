# Asset and license manifest

This manifest records the provenance of visual and audio material used by GENESIS. The project source code and original procedural content are licensed under the repository's [MIT LICENSE](../LICENSE).

## Runtime assets

All in-game art, meshes, terrain, characters, buildings, vegetation, effects and the divine hand are generated procedurally at runtime by original code in this repository. They are original works covered by the MIT license. No texture, model, animation, audio or font files are loaded from `assets/` at runtime.

- Third-party textures: none.
- Third-party 3D models or rigs: none.
- Third-party animation clips: none.
- Third-party audio or music: none.
- Third-party fonts shipped with the game runtime: none.

The `assets/` directory contains this manifest only.

## Concept references (not shipped)

The three PNG files in `references/` are original AI-generated concept references supplied with the project. They document art direction only. They are not game assets, are not loaded by the game, and are excluded from Docker builds by `.dockerignore`.

| File | SHA-256 | Role | Shipped at runtime |
| --- | --- | --- | --- |
| `references/01-divine-hand.png` | `5ae760da83f7aad3b862077e6aae61c8f5d764aa25d4e3a877c2e09e029c362a` | Divine hand interaction reference | No |
| `references/02-settlement-art-direction.png` | `45e4758b4601257637147d7aea01c21762db9c4cd27d55c48a5e562d0db062bf` | Settlement and environment art direction | No |
| `references/03-marketplace-detail.png` | `6cf77b5b8f54761f2c5494d4f195741627fc8c59c23c6f80635dc182a3c55720` | Marketplace and character detail reference | No |

See `references/README.md` for the intended use of these images.

## Third-party dependencies

The runtime uses npm packages, including Babylon.js, React, Fastify and Zod. Their licenses are declared by each package and resolved in `package-lock.json`, which is the authoritative dependency record.

- Babylon.js: Apache-2.0.
- React and React DOM: MIT.
- Fastify and its plugins: MIT.
- Zod: MIT.
- Vite, Vitest and Playwright: MIT or Apache-2.0 as declared by each package; development tools are not part of the game runtime.

This manifest does not replace the license texts distributed with those packages. Before upgrading or adding a dependency, check its declared license and any bundled notices.

## Adding a licensed asset

Do not add an asset unless its license allows redistribution in this repository and in built game packages. For every new third-party asset:

1. Record the source URL, author or rights holder, license name and version, and the exact file path in this repository.
2. Record whether the asset was modified and describe the modification.
3. Compute and record a SHA-256 hash of the committed file.
4. Add the license text or notice to `assets/licenses/` when the license requires it, and add the required attribution here.
5. Update the table below and confirm that the runtime actually loads the file.
6. Confirm that the asset is included in the Docker build only when it is a runtime asset.

Example entry:

| File | SHA-256 | Source | Author | License | Modified | Shipped |
| --- | --- | --- | --- | --- | --- | --- |
| `assets/models/example.glb` | `<sha256>` | `<source URL>` | `<author>` | CC-BY-4.0 | No | Yes |

Hash commands:

```bash
# Linux and macOS
sha256sum path/to/asset

# Windows PowerShell
Get-FileHash -Algorithm SHA256 path\to\asset
```

Do not commit assets whose license is unknown, whose terms forbid redistribution, or that were copied from another game without permission.
