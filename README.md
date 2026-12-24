# otdots-deploy

Install, update or remove the OTdots platform on one Linux machine with one command, and
optionally lay apps beside it, ready to import.

```
curl -fsSL --proto '=https' https://raw.githubusercontent.com/otdots/otdots-deploy/main/install.sh | bash
```

The installer checks the machine first and says what is missing. It then puts
[`otdots-deploy.yml`](otdots-deploy.yml) in `~/otdots-deploy`, writes a `.env` beside it, pulls
the OTdots images from Docker Hub (`otdots/*`), starts them and prints the console address and
the **set-up code**. Open the console (the certificate is self-signed until you add your own),
enter the code, then name your organisation and its first Super admin.

Before it changes anything, the installer shows where the
[End User Licence Agreement](EULA.md) of the OTdots platform is and asks whether you accept it on
behalf of your organisation; any answer but `y` or `yes` stops it. For an unattended install, read
the agreement first and add `--accept-eula`, which accepts it without asking; without a terminal
the installer stops unless you give it. `--update` and `--uninstall` do not ask. Your
acceptance is noted in `~/otdots-deploy/eula-accepted.txt` on this machine and sent nowhere.

## Requirements

- Linux on amd64 (x86_64).
- Docker Engine with the Docker Compose plugin (`docker compose`):
  [Docker Engine](https://docs.docker.com/engine/install/),
  [Compose plugin](https://docs.docker.com/compose/install/linux/).
- A user that may run `docker` without sudo: in the `docker` group
  (`sudo usermod -aG docker $USER`, then log in again). The installer itself needs no sudo.
- At least 8 GB of memory and 20 GB of free disk under `~/otdots`.
- Ports 80 and 443 (the console), 4222 (NATS, for edges and the console) and 18883 (MQTT over
  TLS) free on a first install. Every other port the platform uses is bound to 127.0.0.1 only.
- `curl`. `git` is optional: it is used to read an offered app's repository; without it only
  apps on github.com can be offered, and no connector can be built.
- bash 4.2 or newer (every current Linux distribution has it).

## Options

Options go after `bash -s --` when the script is piped:

```
curl -fsSL --proto '=https' https://raw.githubusercontent.com/otdots/otdots-deploy/main/install.sh \
  | bash -s -- --host otdots.example.com --tag <version>
```

| Option | What it does |
|---|---|
| `--host <name>` | The name people open the console at, `https://<name>`. A host name or IPv4 address, optionally with `:port`. Default: this machine's name. Used on the first install only; afterwards the address stays the one in `.env`. |
| `--dir <folder>` | Where `otdots-deploy.yml` and `.env` live. Default: `~/otdots-deploy`. |
| `--tag <version>` | The OTdots version to run (the tag of the `otdots/*` images). Default: the version this installer names. |
| `--file <path>` | Use this `otdots-deploy.yml` instead of downloading the one from this repository. |
| `--accept-eula` | Accept the [End User Licence Agreement](EULA.md) on behalf of your organisation without being asked. For unattended installs. |
| `--offer-app <address\|file>` | Lay an app beside the platform, so the console shows it under **Ready to import** (see below). An `https://` address of the app's Git repository, or a `.tar.gz` file. May be given several times. |
| `--offer-description <text>` | One sentence for the card of the `--offer-app` just before it. Only for an address: a `.tar.gz` carries its own description. No quotes, backslashes or line breaks. |
| `--offer-connector <address\|file>` | A signed connector package an offered app needs, named `<id>-<version>-linux-<arch>.otconn`. May be given several times. |
| `--build-connector <address>#<tag>` | Build a connector on this machine from its public Git repository at a tag, not signed, and offer it (see below). May be given several times. |
| `--update` | Update this install and keep all its data (see [Update](#update)). |
| `--uninstall` | Remove OTdots and its data, after you type `yes` (see [Remove](#remove)). |
| `--keep-data` | With `--uninstall`: keep the data and the images. |
| `--yes` | With `--uninstall`: do not ask. For scripts. |
| `--help` | List the options. |

Without `--tag` the installer runs the newest released OTdots version (`latest-amd64`, which
moves with each release). Give `--tag` to run a fixed published version that supports offered
apps, for example `--tag 0.87.0-amd64`.

## Running it again: upgrade

Run the same command again to upgrade (it asks about the End User Licence Agreement again). It takes the newer `otdots-deploy.yml` from this
repository and the newest released images (or those of `--tag`), and restarts what changed.
The compose file always comes from this repository's `main` branch, whatever `--tag` names;
to keep an earlier one, give it with `--file`.
It keeps the data, the licence, the keys, the sign-ins and `.env`: the console address and the
database passwords are made once, on the first install, and never replaced. To stay on a
version, give the same `--tag` on every run.

## Update

```
curl -fsSL https://raw.githubusercontent.com/otdots/otdots-deploy/main/install.sh | bash -s -- --update
```

It downloads the newest images of the version this install runs (`OTDOTS_IMAGE_TAG` in `.env`)
and the newer `otdots-deploy.yml`, and restarts what changed. A version with a date or a full
number in its name does not change once published; to move to another version, name it:

```
curl -fsSL https://raw.githubusercontent.com/otdots/otdots-deploy/main/install.sh | bash -s -- --update --tag <version>
```

- **Keeps** all data, the licence, the keys, the sign-ins, and the console address and
  passwords in `.env`. Only the version in `.env` changes, and only with `--tag`.
- **Replaces** `otdots-deploy.yml`, so your own changes to that file are lost.
- If the images cannot be downloaded, nothing is changed. If OTdots is not installed, it says so
  and stops.
- **Docker Hub's download limit.** Docker Hub limits how much a machine may download without
  signing in. When the limit is reached, the installer says so and changes nothing. Try again in
  a few hours, or sign in first with `docker login`. The same goes for a first install and for
  running the installer again.

The difference from running the installer again without options: that moves to the version the
installer names, `--update` stays on the one you have.

## Remove

```
curl -fsSL https://raw.githubusercontent.com/otdots/otdots-deploy/main/install.sh | bash -s -- --uninstall
```

It lists what it will delete and asks you to type `yes`; any other answer deletes nothing. **The
data cannot be brought back.** Make a backup first if you may need it, and store it
with its recovery key on another machine: the keys here are deleted too.

- **Deletes** the containers of this install (also those the platform started itself: the edge,
  apps and editors), their networks and volumes, the data in `~/otdots` with the licence and the
  keys, the images the installer downloaded, the `otdots/*` images of the installed version,
  and the install folder `~/otdots-deploy`.
- **Leaves** everything else: other containers, volumes and images, database images that were
  on the machine before, images another container uses, and files in `~/otdots` or `~/otdots-deploy`
  that this installer did not make. An install made by an earlier installer has no list of what it
  downloaded, so the database images and older OTdots versions stay; the command to delete them
  is printed. What Docker downloaded for `--build-connector` stays too.

Add `--keep-data` to keep the data in `~/otdots`, the volumes, `~/otdots-deploy/.env`, whose
passwords open the data, and the images. To go on with that data, run the installer again: it takes
the version you had, or a newer one you give with `--tag`. The same version downloads nothing,
because its images are still there; run `--update` afterwards for newer images of it. `--uninstall`
without `--keep-data` deletes the data and the images as well, also later.

Without a terminal, for example in a script, it refuses unless you add `--yes`, which deletes
without asking. An install in another folder needs the same `--dir` as when it was installed.

## Where things live

| Path | Holds |
|---|---|
| `~/otdots-deploy/otdots-deploy.yml` | the compose file (replaced on every run) |
| `~/otdots-deploy/.env` | the console address, this install's own database passwords and the OTdots version. Keep it private; never share it. |
| `~/otdots-deploy/.otdots-installed` | the images this installer downloaded and what `--keep-data` left, for `--uninstall` |
| `~/otdots-deploy/otdots-pull.log` | only after a download that failed: what Docker said |
| `~/otdots-deploy/eula-accepted.txt` | when, how and by which user of this machine the End User Licence Agreement was accepted |
| `~/otdots/` | all data, the licence and the keys |
| `~/otdots/offered/` | apps and connectors laid beside the install (read-only to the platform) |

Check it works: `cd ~/otdots-deploy && docker compose ps` lists every service as running (the
`-init` and `-image` ones run once and exit). If the set-up code was not printed, run
`docker compose exec datumcore ./datumcore setup-code` there.

Without a licence file OTdots runs on the built-in **Community** licence.

## Offering an app

An app's publisher can hand out one command that installs OTdots with the app ready to import:

```
curl -fsSL --proto '=https' https://raw.githubusercontent.com/otdots/otdots-deploy/main/install.sh | bash -s -- \
  --offer-app https://github.com/<owner>/<app> \
  --offer-description "What the app does, in one sentence." \
  --offer-connector "https://github.com/<owner>/<connector>/releases/download/v{version}/{id}-{version}-linux-amd64.otconn"
```

- **The app.** The installer reads `datum/app.json` (and `datum/connectors.json`, when there is
  one) from the repository's `main` branch; add `#<branch>` to the address for another branch,
  e.g. `https://github.com/<owner>/<app>#release`. A repository whose branch is not `main`
  needs `#<branch>`. It lays them in `~/otdots/offered/apps/<repository name>/` with an
  `offer.json` naming the repository, the branch and the description. Instead of an address,
  a `.tar.gz` holding `offer.json`, `app.json` and (optionally) `connectors.json` may be given.
- **The connector.** A package file or an `https://` address. In an address, `{id}` and
  `{version}` are filled in from the offered apps' `datum/connectors.json`, so the address can
  stay the same across releases. Packages are laid in `~/otdots/offered/connectors/`.
- **In the console.** Sign in and open **Apps**: the offered apps and connectors stand under
  **Ready to import**. Nothing is imported by itself; a person imports it from there.
- **When an offer fails** (an address that cannot be read, a wrong file name, no `app.json`),
  the installer warns and goes on: the platform runs all the same. Run it again, or import the
  app on the Apps page by its address. An offer is replaced only once its new version is laid
  in full; two apps with the same repository name cannot be offered at once.

## Building a connector on the machine

Instead of a package, an app's publisher can have the installer build the connector from its
source:

```
  --build-connector "https://github.com/<owner>/<connector>#v{version}"
```

The installer downloads `otconn` (the connector packaging tool, from this repository's
releases, checked against their `SHA256SUMS`), clones the repository at the tag, builds the
connector for this machine's architecture and lays it in `~/otdots/offered/connectors/`. In the
address, `{id}` and `{version}` are filled in from the offered apps' `datum/connectors.json`
entries that name the same repository. The build runs in Docker and takes about 10 minutes the
first time; later builds reuse what was downloaded. It works in
`~/otdots/connector-builds/`, which keeps `otconn`, the last build's output of each connector and a
note of what was built, and nothing of the source.

A connector built this way is **not signed**. The app's `offer.json` names the repository and
the commit it was built from, and the console shows them beside **Not signed**; importing it
asks for **I trust this source**. Running the installer again does not build the same id,
version and commit twice. A build that fails is a warning: the app is still offered.

## Licence

This installer is licensed under Apache-2.0. The OTdots platform it installs runs under the
[End User Licence Agreement](EULA.md), unless you have a signed agreement with OTdots.
