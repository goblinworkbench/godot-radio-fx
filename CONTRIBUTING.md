# Contributing

Release authorship is **Goblin Workbench**. Use the pinned Godot **4.5.1** and GUT **9.5.0** test toolchain.
The release was also verified with Godot **4.7.2**. Keep the addon independent of host projects: exported node/resource
settings, signals, no project settings, autoloads or global bus layouts.
Use synthetic fixtures. Do not submit recordings, personal data, credentials
or game assets. Preserve the original MIT notice, `.gd.uid` identities and the icon’s `.svg.import` settings.

## Develop and verify

Run from a clean checkout with Linux x86_64 rootless Podman:

```sh
bash tools/checks.sh build
bash tools/checks.sh all
bash tools/checks.sh package
```

Only `build` needs network for pinned public dependencies. Test containers use
read-only source and tmpfs engine state with networking disabled. No host package
install or engine build is required. Use task-local `RADIO_FX_PODMAN_DIR` storage
if necessary; [TOOLCHAIN.md](docs/TOOLCHAIN.md) explains the runner environment.

- `test`: licence/metadata gates, Python regressions, demo smoke, relocated addon
  project without GUT, and every GUT suite (minimum 96 tests).
- `media`: six-mode DSP benchmark, 32 real AudioServer WAV captures, passband and
  effect measurements, and a software-rendered demo screenshot.
- `all`: test and media together. Outputs go to ignored `artifacts/`.
- `license`: MIT inventory, metadata and syntax checks without engine playback.
- `package`: deterministic source tarball and installable addon ZIP, checksums,
  byte-for-byte reproducibility, and actual ZIP import/smoke at normal and relocated paths.

For DSP changes, add tests of audible properties (pitch, bands, level or time)
and paired controls. The renderer must exercise the actual receiver bus. Put UI
and render recipes in `demo/showcase.gd` so both use the same settings. Avoid
changes to existing modes' defaults when adding a new mode. Subjective listening
and other operating systems still need separate playtesting.

## Review provenance

Changes to shipped files need review in `docs/provenance.json`. Add an MIT entry
for original work; preserve the reviewed upstream path and SHA-256 for imports.
Review origin and licence before changing the manifest. Regenerate its table
inside the verification container after that review:

```sh
podman run --rm --network=none --security-opt label=disable \
  -v "$PWD:/work:rw" localhost/godot-radio-fx-checks:4.5.1-gut9.5.0-v1 \
  python tools/check_license.py --write
```

The gate rejects unaudited/missing files, stale tables, changed MIT notices,
missing SPDX headers, unaudited binaries, symlinks and host-specific text.
It records the reviewed snapshot; it cannot prove ownership independently.
Original vector artwork and the reviewed screenshots in `docs/media/` are MIT.
The licence gate checks the screenshots against their recorded SHA-256 hashes.

## Release done-check

1. Update `asset-store.json`, both READMEs, project version and `CHANGELOG.md`
   together. Use Goblin Workbench for release authorship. Keep inherited notices.
2. Run `all` and record actual pass counts, not a previous run's expectations.
   Inspect the screenshot and numerical spectrum/effect report. Listen separately.
3. Run `package` twice and compare hashes. Extract the source archive into a fresh
   scratch directory, rerun checks, and import/run the addon ZIP in a blank project.
4. Verify the addon ZIP includes only `addons/radio_fx/`, with its README,
   licence, relative resource paths and demo. Exclude tests, GUT and engine state.
5. Follow [ASSET_STORE.md](docs/ASSET_STORE.md) after publication is authorized.

The GitHub Actions workflow runs `build`, `all`, `license` and `package` on a
self-hosted runner labeled `radio-fx-rootless`. A local Podman run is sufficient
to reproduce the release checks.
