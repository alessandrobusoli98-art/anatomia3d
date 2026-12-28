# Contributing

Issues and pull requests are welcome in English or Italian.

## Anatomical corrections

Open an issue with the structure's identifier (it is in the page address, for example `FMA22558`), what is wrong, and a source that supports the correction.

Use sources you are allowed to use. Do not paste text or figures from copyrighted atlases or course material, and do not trace geometry from them. For new geometry, state the source and its licence. If a shape uses Z-Anatomy in any way, say so in its description: the licence check relies on it (see `Docs/DATASETS.md`).

## Code

1. Keep each pull request to one change.
2. Run `swift test`. For the website, run `npm run typecheck` and `npm test` in `web/`.
3. Add a test when you fix a bug that a test can catch.

Code contributions are accepted under the Apache License 2.0, and text for the entries under CC BY 4.0.
