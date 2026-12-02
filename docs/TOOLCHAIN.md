# Toolchain and dependency notices

Runtime dependency: Godot 4.5.1 or later. Tested versions: 4.5.1 and 4.7.2. Tests and media use Linux x86_64, rootless Podman,
Bash and a host runner with enough memory for 640 MiB tmpfs plus engine overhead.
The default image is `localhost/godot-radio-fx-checks:4.5.1-gut9.5.0-v1`; build it
locally from `tools/Containerfile`. The base is Python 3.12.12 slim Bookworm pinned
by SHA-256. Every additionally installed Debian/Python package is pinned in the
three lock files. Godot 4.5.1 and GUT 9.5.0 archives are SHA-256 verified by
`tools/download_dependencies.py`. Optional cached archives go in ignored
`tools/downloads/` and must match the same hashes. No floating dependency tags.

| Component | Version / provenance | Licence / distribution |
| --- | --- | --- |
| Godot engine | 4.5.1, official binary archive, hash in downloader | MIT plus engine third-party notices; external build tool, not vendored |
| GUT | 9.5.0, tagged upstream archive, hash in downloader | MIT; upstream licence retained in `/opt/radio-fx-gut/`; not vendored |
| Python | 3.12.12, base image digest in Containerfile | PSF; external build tool |
| NumPy / Matplotlib and transitive wheels | exact versions in `tools/requirements.lock` | respective BSD/Matplotlib/PSF and other upstream licences retained in image metadata; analysis only |
| Debian libraries / Xvfb / software OpenGL | exact versions in `tools/apt.lock` and `tools/desktop_apt.lock` | upstream Debian copyright files under `/usr/share/doc`; not runtime addon assets |
| ShellCheck (optional review lint) | 0.11.0, `docker.io/koalaman/shellcheck:v0.11.0` | External tool; no files bundled in the addon |
| Gitea checkout action | v4.2.2 pinned commit in workflow | MIT upstream; only fetched by CI |
| Godot export image (optional consumer check) | 4.5.1, pinned digest in Consumer.Containerfile | External tool image, preserves engine notices; not part of addon distribution |

The addon uses Godot's built-in font for UI; no font file is copied into the repo.
DSP uses an original implementation of standard Hilbert/windowing/filter formulas,
not copied third-party source code. Original code comments and MIT licence agree.
Imported resources, UIDs, tests and scripts are covered by that addon MIT notice.
The per-file audit identifies the exact reviewed source bytes before edits.

## CI runner

Register a **host** Gitea runner label `radio-fx-rootless` with rootless Podman,
Bash, Git, Node 20 (for checkout v4) and Linux x86_64. This repository does not
install or modify runners. Docker job containers normally cannot start nested
rootless Podman without extra setup, so the workflow deliberately requests a
host label. Its sole checkout action is pinned to a full upstream commit.

The Gitea and GitHub workflows build the pinned image, then run `all`, `license`
and `package`. `all` includes 32 actual AudioServer WAV captures, spectra, effect
checks and a software screenshot. Timing depends on the host; the job has a
45-minute timeout and the DSP benchmark allows a 0.75 CPU/audio fraction. Packages need public registry/archive access only at build.
Test containers mount source read-only, use tmpfs, disable networking, drop
capabilities and copy only results out. No credentials enter the test image.

`artifacts/engine-version.txt`, `container-image.txt`, `debian-packages.txt` and
`python-packages.txt` record the executed environment. Output logs are checked for
engine errors even when Godot exits zero. GUT XML must contain tests, zero failures,
zero errors and no skipped tests.

The GitHub workflow uses `[self-hosted, linux, x64, radio-fx-rootless]` labels
with the same requirements. Neither workflow installs runners or publishes
packages. Workflow execution on a hosted runner is separate from local command
verification.

## Source and addon archives

`python tools/package_release.py --output /output/godot-radio-fx-0.1.1.tar.gz` creates a
reproducible gzip/tar from the reviewed inventory, with fixed timestamps and no
usernames. Run it inside the test container. Engine state, downloaded tools,
media and Git metadata cannot enter the archive. Extract into a new directory
and run the same checks there to rehearse a fresh checkout without Git writes.
This is an archive rehearsal, not a claim that a Git clone was executed.

`bash tools/checks.sh package` writes both source and addon packages and
`SHA256SUMS` under ignored `artifacts/`. The addon ZIP uses fixed DOS timestamps,
Unix regular-file permissions and `addons/radio_fx/` paths for installation.
The command repeats both packages, compares bytes, validates extracted source,
then imports and runs the actual addon ZIP in blank and relocated projects
without GUT. `archive-rehearsal.json` and `addon-zip/` logs retain the results.
Provider archives use `.gitattributes` to select that same addon subtree; custom
source tarballs deliberately retain all audited development files. No package
is uploaded by these commands.

## Isolated rootless storage

For a busy shared host or a slow default storage driver, set
`RADIO_FX_PODMAN_DIR=/path/to/scratch/container-store` consistently for `build`,
`test`, `media` and `license`. The wrapper then uses a task-local overlay store,
run directory, temporary directory and file event backend. It does not alter
system Podman configuration. Container builds use chroot isolation; engine runs
still execute in ordinary rootless containers. The optional consumer build/run
commands must use the same Podman storage arguments to see that store's images.
