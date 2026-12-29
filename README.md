# Anatomy 3D Pro: open source 3D human anatomy atlas

English · [Italiano](README.it.md)

A free, interactive 3D atlas of the human body for students, teachers, physiotherapists and trainers: a native app for macOS, iPhone and iPad with a custom Metal renderer, the website [anatomia3d.app](https://anatomia3d.app), and an MCP server that lets AI assistants look up a structure and open its 3D model in the conversation.

![Muscles fade away to the skeleton, which then separates into its bones](Docs/images/atlas.gif)

**[Open the atlas in your browser](https://anatomia3d.app)** · **[Download for Mac](https://github.com/alessandrobusoli98-art/anatomia3d/releases/latest)** (macOS 15 or later, Apple Silicon, notarized by Apple) · **[Add it to Claude](#connect-the-mcp-server)**

*Rendered with the app's own engine from the published atlas.*

## What it does

- **2,655 separately selectable structures.** All have English names, 1,723 have Italian names and 717 have Latin names.
- **Study tools:** search, isolation, transparency by system, layers from skin to bone, clipping planes, exploded view, measurement in millimetres, notes, bookmarks and image export.
- **Biomechanics:** 29 animated joint movements showing agonists, antagonists and stabilisers, with declared simplifications and sources. See [Docs/BIOMECCANICA.md](Docs/BIOMECCANICA.md).
- **Web:** a page and a glTF model for each structure, plus an embeddable panel at `/embed/<id>`.
- **Dataset pipeline:** `a3dtool` imports BodyParts3D and glTF, USD, STL, PLY or OBJ files, checks nomenclature and geometry, and renders off screen.

The app interface and most documentation are in Italian. The website is in Italian and English.

This is a study tool. It is not a medical device and gives no diagnosis or treatment advice.

![Skeleton, translucent muscles, arteries and veins](Docs/images/hero.png)

## Build the app

Requirements: a Mac with Apple Silicon, macOS 15 or later, and Xcode 26 (the interface uses the Liquid Glass SDK).

```bash
git clone https://github.com/alessandrobusoli98-art/anatomia3d.git
cd anatomia3d
swift test
Scripts/make-app.sh release
open build/Anatomy3DPro.app
```

On first launch the app offers to download the published atlas. To build a dataset from the original BodyParts3D files instead, follow the import steps in [README.it.md](README.it.md#importare-bodyparts3d).

For iPhone and iPad, open `iOS/Anatomy3DProiOS.xcodeproj`. Set your own team in `iOS/Signing.xcconfig` to run on a device.

## Work on the website

```bash
cd web
npm ci
echo '{}' > lib/model-versions.json
node scripts/build-widget.mjs
npm run typecheck && npm test
```

Models and entries are generated, so they are not in the repository. With an atlas installed, `a3dtool export-web --out web/public --lod 1` creates them for a full local run.

## Connect the MCP server

```bash
claude mcp add --transport http anatomia3d https://anatomia3d.app/api/mcp
```

It exposes three read-only tools: search, structure entry and 3D panel. No account is needed.

## Repository layout

| Path | Contents |
|---|---|
| `Sources/AnatomyCore` | data model, SQLite database, geometry pack, biomechanics |
| `Sources/AnatomyImport` | dataset importers and curated entries |
| `Sources/AnatomyRender` | Metal renderer |
| `Sources/AnatomyUI` | SwiftUI interface |
| `Sources/a3dtool` | command-line tool |
| `Scripts/dataset` | steps used to build and extend the atlas |
| `web` | website, embeddable panel and MCP server |
| `iOS` | iPhone and iPad project |

More detail: [architecture](Docs/ARCHITECTURE.md), [data and coverage](Docs/DATASETS.md).

## Licences

- **Code:** [Apache License 2.0](LICENSE).
- **BodyParts3D geometry:** CC BY 4.0. *BodyParts3D, © The Database Center for Life Science licensed under CC Attribution 4.0 International.*
- **Everything derived from Z-Anatomy**, including modifications and reconstructions: [CC BY-SA 4.0](Docs/licenze/CC-BY-SA-4.0.txt). *Z-Anatomy (Okubo K., Kervyn G.), doi:10.5281/zenodo.4953712, from BodyParts3D, © The Database Center for Life Science; modified for Anatomia 3D.* Export these models with `a3dtool export-open-models`.
- **Entries written by this project:** CC BY 4.0.

[NOTICE](NOTICE) lists every source and what was changed.

## Contributing

Corrections to names, entries and geometry are welcome, and so is code. Start with [CONTRIBUTING.md](CONTRIBUTING.md).
