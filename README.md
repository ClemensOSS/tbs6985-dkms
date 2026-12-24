# tbs6985-dkms

[![build](https://github.com/ClemensOSS/tbs6985-dkms/actions/workflows/build.yml/badge.svg)](https://github.com/ClemensOSS/tbs6985-dkms/actions/workflows/build.yml)

DKMS driver package for the **TBS 6985** quad DVB-S/S2 PCIe card
(NXP SAA7160 bridge, 4× TAS2101 demodulator, 4× AV2012 tuner), for current
kernels (7.x).

It combines:

- the saa716x bridge driver from [s-moch/linux-saa716x](https://github.com/s-moch/linux-saa716x)
  (maintained per kernel series, branch `saa716x-<series>`),
- the `tas2101` and `av201x` frontends from [tbsdtv/linux_media](https://github.com/tbsdtv/linux_media),
- small patches in `patches/`: the TBS 6985 board (PCI subsystems
  `6985:0001` and `6985:0002`), building `tas2101` against the stock kernel
  `dvb-core`, a DiSEqC fix for switches behind a freshly powered LNB supply,
  and suspend/resume support.

Everything builds against the kernel's own `dvb-core`, so it coexists with the
in-kernel DVB drivers and with `dddvb-dkms`.

Modules: `saa716x_core`, `saa716x_budget`, `tas2101`, `av201x`, installed to
`/lib/modules/<kver>/updates/dkms`, signed by DKMS with the enrolled MOK key.

## Supported systems

| System | Status |
|---|---|
| Debian 13 (trixie) with the trixie-backports kernel | maintained, built in CI |
| Debian 13 with its stock 6.12 kernel | not supported: the sources follow the current kernel series |
| Debian testing / unstable | built in CI, untested on hardware |
| other distributions | not packaged, see the DKMS and manual installs below |

This repository normally follows the Debian backports kernel: when
trixie-backports moves to a new kernel series, the sources are updated to
the matching upstream branch. CI builds against the current backports
headers on every push and once a week, so a backports kernel that breaks the
build shows up even without a new commit.

## Installing the backports kernel (Debian stable)

Enable trixie-backports:

```sh
sudo tee /etc/apt/sources.list.d/debian-backports.sources <<EOF
Types: deb
URIs: http://deb.debian.org/debian
Suites: trixie-backports
Components: main non-free-firmware
Signed-By: /usr/share/keyrings/debian-archive-keyring.gpg
EOF
sudo apt update
```

Install the kernel and its headers from backports, then reboot into it:

```sh
sudo apt install -t trixie-backports linux-image-amd64 linux-headers-amd64
sudo reboot
uname -r        # e.g. 7.3.4+deb13-amd64
```

Once installed from backports, both packages are upgraded from backports by
a normal `apt upgrade`, and DKMS rebuilds the driver for every new kernel.
The backports kernel is signed by Debian, so it boots with Secure Boot.

## Secure Boot

With Secure Boot the kernel only loads signed modules. DKMS signs them with
its own key (`/var/lib/dkms/mok.key`, created on the first DKMS build).
After the first build, check `mokutil --test-key /var/lib/dkms/mok.pub`.
If the certificate is missing from the enrolled keys, use
[MOK Watch](https://github.com/ClemensOSS/mok-watch) or enroll it manually.

```sh
sudo mokutil --import /var/lib/dkms/mok.pub   # asks for a one-time password
sudo reboot                                   # MOK manager: Enroll MOK, enter it
mokutil --test-key /var/lib/dkms/mok.pub      # "is already enrolled"
```

## Install

Pick one of the three ways; don't mix them.

### Debian package (recommended)

On Trixie, boot the backports kernel and install its headers as described
above. On Sid, install headers matching the running kernel. Add the
[ClemensOSS APT repository](https://clemensoss.github.io/apt/) for your suite.

```sh
sudo apt install tbs6985-dkms
dkms status
```

With Secure Boot enabled, follow the [enrollment steps](#secure-boot) after
the first DKMS build. Then load the driver and check for the adapters.

```sh
sudo modprobe saa716x_budget
ls /dev/dvb/
```

APT upgrades the driver with the rest of the system. Remove it with
`sudo apt remove tbs6985-dkms`.

To build the Debian package yourself, use the matching APT source.

```sh
sudo apt install build-essential debhelper dkms
apt source --build tbs6985-dkms
```

### DKMS without the Debian package

`install.sh` stages the sources in `/usr/src` and runs DKMS (it needs
`dpkg-parsechangelog` from `dpkg-dev`):

```sh
sudo ./install.sh            # install or upgrade
sudo ./install.sh remove     # remove every installed version
```

The same by hand, e.g. on other distributions (needs `dkms`, `make`, a C
compiler and the kernel headers):

```sh
VER=$(sed -n '1s/.*(\(.*\)).*/\1/p' debian/changelog)
sudo dkms/stage.sh /usr/src/tbs6985-$VER $VER
sudo dkms add -m tbs6985 -v $VER
sudo dkms build -m tbs6985 -v $VER
sudo dkms install -m tbs6985 -v $VER
```

Remove with `sudo dkms remove -m tbs6985 -v $VER --all` and
`sudo rm -rf /usr/src/tbs6985-$VER`.

### Without DKMS

Builds for the running kernel only; repeat after every kernel update.

```sh
VER=$(sed -n '1s/.*(\(.*\)).*/\1/p' debian/changelog)
B=$(mktemp -d)
dkms/stage.sh "$B" "$VER"
make -C /lib/modules/$(uname -r)/build M="$B" modules
```

With Secure Boot, sign the modules with an enrolled key first, e.g. the DKMS
one:

```sh
for m in "$B"/*.ko; do
    sudo /lib/modules/$(uname -r)/build/scripts/sign-file sha256 \
        /var/lib/dkms/mok.key /var/lib/dkms/mok.pub "$m"
done
```

Install to `/lib/modules/<kernel>/updates` and load:

```sh
sudo make -C /lib/modules/$(uname -r)/build M="$B" modules_install
sudo depmod -a
sudo modprobe saa716x_budget
```

On Debian, `modules_install` reports that it cannot sign with
`signing_key.pem` (Debian does not ship its kernel signing key); the modules
are installed anyway, with the signature added above. To remove, delete
`saa716x_core`, `saa716x_budget`, `tas2101` and `av201x` from
`/lib/modules/$(uname -r)/updates/` and run `sudo depmod -a`.

## Module options

- `saa716x_core adapter_nr`: fixed DVB adapter numbers. Without it the order
  depends on which driver probes first at boot; e.g. to keep the TBS tuners
  after the four adapters of another card:

  ```sh
  echo 'options saa716x_core adapter_nr=4,5,6,7' | sudo tee /etc/modprobe.d/tbs6985.conf
  ```

- `tas2101 lnb_powerup_ms` (default 50): wait after switching the LNB supply
  on, before the first DiSEqC command. Raise it if a DiSEqC switch stays on
  port A after the frontend was closed; `tools/diseqc-delay-test.sh` finds the
  shortest delay that works. Writable at runtime in
  `/sys/module/tas2101/parameters/`.

## Suspend and resume

The card loses power in S3 suspend. On resume the driver re-initializes the
bridge and the demods/tuners, restores LNB voltage and tone, retunes the
frontends that were open and restarts their streams; applications keep
running. Unused tuners stay asleep with their LNB supply off.

## Patches and upstream status

`src/` is upstream plus these patches; each one documents itself in a
[DEP-3](https://dep-team.pages.debian.net/deps/dep3/) header.

| Patch | Upstream | Status |
|---|---|---|
| 0001 tas2101: build against the kernel's dvb-core | tbsdtv/linux_media | not needed there (TBS ships its own dvb-core) |
| 0002 saa716x_budget: add the TBS 6985 | s-moch/linux-saa716x | blocked: s-moch only uses mainline frontends; tas2101/av201x are not mainline |
| 0003 tas2101: fix DiSEqC after LNB power-up and the tone burst | tbsdtv/linux_media | not sent yet |
| 0004 saa716x: restore the card after system suspend | s-moch/linux-saa716x | not sent yet |
| 0005 tas2101: add suspend and resume | tbsdtv/linux_media | not sent yet |
| 0006 av201x: open the I2C gate in suspend and resume | tbsdtv/linux_media | not sent yet |

## Development

### Layout

| Path | What |
|---|---|
| `fetch-upstream.sh`, `upstream-files` | fetch the upstream sources into `../linux-saa716x`, `../linux_media` (only needed to update `src/`) |
| `src/` | generated by `update-sources.sh`: upstream files + `patches/` (committed, so the package builds standalone; `src/SOURCES` pins the upstream commits) |
| `patches/` | local changes on top of upstream |
| `dkms/` | `Kbuild`, `dkms.conf.in`, `stage.sh` (stages the `/usr/src` tree) |
| `debian/` | Debian packaging (`tbs6985-dkms_<ver>_all.deb`) |
| `install.sh` | direct DKMS install without a .deb (don't mix with the .deb) |
| `ci/`, `.github/workflows/` | CI: build targets (`ci/targets.json`) and the build script, see CI and releases |

### Updating

`src/` is generated from two upstream repositories; `src/SOURCES` records
the branch and commit of each. `fetch-upstream.sh` fetches them as shallow,
sparse checkouts (a few MB) next to this directory, `../linux-saa716x` and
`../linux_media`:

```sh
./fetch-upstream.sh --pinned                 # the commits in src/SOURCES
./fetch-upstream.sh                          # the newest commits
```

To pick up upstream changes:

```sh
./fetch-upstream.sh
./update-sources.sh                          # fails loudly if a patch no longer applies
git diff --stat src/                         # review what upstream changed
dch -v <new version> "Update upstream sources"
git commit -am "Update upstream sources"
```

When Debian backports moves to a new kernel series, switch to the matching
s-moch branch:

```sh
SAA716X_BRANCH=saa716x-<series> ./fetch-upstream.sh && ./update-sources.sh
```

`update-sources.sh` rebuilds `src/` from scratch, so changes go into
`patches/`, never into `src/` alone. Each patch starts with a
[DEP-3](https://dep-team.pages.debian.net/deps/dep3/) header (description,
`Forwarded:` upstream status, `Last-Update:`); keep it current. Later patches build on earlier ones
(0003/0005 both touch `tas2101.c`, 0002/0004 `saa716x_budget.c`), so to
change one (`P=patches/0004-...patch`):

```sh
./update-sources.sh --pristine                    # pristine upstream
for p in patches/*.patch; do [ "$p" = "$P" ] && break
    patch -d src -p1 -s < "$p"; done              # the patches before $P
git add src                                       # stage that state
patch -d src -p1 < $P                             # apply this patch
$EDITOR src/...                                   # make the change
{ sed '/^diff --git/,$d' $P                       # keep the header,
  git diff --src-prefix=a/ --dst-prefix=b/ --relative=src; } > $P.new
mv $P.new $P                                      # update the diff
git reset -q src && ./update-sources.sh           # back to the full tree
```

### CI and releases

`.github/workflows/build.yml` runs `ci/build.sh` in a Debian container for
each target in `ci/targets.json`, on every push and pull request, and
weekly:

| Target | Container | Kernel headers | Upstream |
|---|---|---|---|
| Debian stable | `debian:trixie` | trixie-backports | pinned commits re-fetched, must reproduce `src/` |
| Debian testing (build only) | `debian:testing` | testing | committed `src/` |
| Debian unstable (build only) | `debian:sid` | unstable | committed `src/` |
| Debian stable, weekly and manual runs only | `debian:trixie` | trixie-backports | newest upstream commits |

Each build:

1. Fetches upstream as listed and regenerates `src/`.
2. Builds the source and binary package with `sbuild` in a clean chroot of
   the target release and runs lintian.
3. Installs the .deb and builds the modules with DKMS against the newest
   kernel headers of the target, and once more without DKMS.

The testing and unstable builds only show that the driver compiles against
those kernels; nobody runs them on hardware. The newest-upstream build shows
when upstream changed in a way that breaks a patch or the build. Each
target's package is kept as a workflow artifact.

To release, add a `debian/changelog` entry (`dch -v <version>`), commit,
then tag and push:

```sh
git tag -a v<version> -m "tbs6985-dkms <version>" && git push origin v<version>
```

CI then creates the GitHub release from the changelog entry, with the .deb
attached. The tag must match the changelog version.

Future tagged builds also attach `apt.tar` for the
[APT archive](https://github.com/ClemensOSS/apt#publish-another-package).
It preserves Debian filenames, source packages, binary packages and SHA-256
checksums. Debug symbols and build logs stay in CI.

To run the CI build locally, use a fresh clone (the container works on it as
root); sbuild needs a privileged container:

```sh
git clone https://github.com/ClemensOSS/tbs6985-dkms.git /tmp/tbs6985-ci
cd /tmp/tbs6985-ci
docker run --rm -t --privileged -v "$PWD":/src -w /src \
    -e DIST=trixie -e KERNEL_SUITE=trixie-backports -e UPSTREAM=pinned \
    debian:trixie sh ci/build.sh
```

## Contributing

Contributions are welcome: bug fixes, packaging for other distributions
(e.g. Arch, Fedora/akmods, Ubuntu), and support for other cards that can reuse
these drivers (SAA716x bridge boards, TAS2101/AV201x frontends). I only
actively maintain the Debian package for stable with the backports kernel
(testing and unstable are built in CI, but untested), so packaging for other
systems needs someone to keep it working.

## AI usage

All modifications and additions in this repository were made with an AI
coding assistant (Claude Opus 5.5, by Anthropic, in Claude Code): the
patches in `patches/`, the packaging, the scripts, CI and this
documentation. The maintainer directed the work and tested the results on a
TBS 6985. The
upstream sources in `src/` come from the projects named above; only the
changes in `patches/` are AI-written. Each commit names the model in its
`Co-Authored-By:` trailer.

## Known gaps

- No MAC address readout from the EEPROM (only needed for DVB-net).
- Suspend/resume is tested on the TBS 6985 only. The other boards in
  `saa716x_budget` (SkyStar 2 eXpress HD, TBS 6281/6285) get the same bridge
  resume, but their frontends' resume is untested.
- The TS-port → VP/FGPI mapping is derived from the TBS 6285 (supported by
  both upstreams). If a tuner locks but delivers no data, check
  `adap_config` in `saa716x_budget.c` first.
