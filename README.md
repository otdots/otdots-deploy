# otdots-deploy

Install or upgrade the OTdots platform on one Linux machine with one command, and optionally lay
apps beside it, ready to import.

```
curl -fsSL --proto '=https' https://raw.githubusercontent.com/otdots/otdots-deploy/main/install.sh | bash
```

The installer checks the machine first and says what is missing. It then puts
[`otdots-deploy.yml`](otdots-deploy.yml) in `~/otdots-deploy`, writes a `.env` beside it, pulls
the OTdots images from Docker Hub (`otdots/*`), starts them and prints the console address and
the **set-up code**. Open the console (the certificate is self-signed until you add your own),
enter the code, then name your organisation and its first Super admin.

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
| `--offer-app <address\|file>` | Lay an app beside the platform, so the console shows it under **Ready to import** (see below). An `https://` address of the app's Git repository, or a `.tar.gz` file. May be given several times. |
| `--offer-description <text>` | One sentence for the card of the `--offer-app` just before it. Only for an address: a `.tar.gz` carries its own description. No quotes, backslashes or line breaks. |
| `--offer-connector <address\|file>` | A signed connector package an offered app needs, named `<id>-<version>-linux-<arch>.otconn`. May be given several times. |
| `--build-connector <address>#<tag>` | Build a connector on this machine from its public Git repository at a tag, not signed, and offer it (see below). May be given several times. |
| `--help` | List the options. |

Without `--tag` the installer runs the newest released OTdots version (`latest-amd64`, which
moves with each release). Give `--tag` to run a fixed published version that supports offered
apps, for example `--tag 0.87.0-amd64`.

## Running it again: upgrade

Run the same command again to upgrade. It takes the newer `otdots-deploy.yml` from this
repository and the newest released images (or those of `--tag`), and restarts what changed.
The compose file always comes from this repository's `main` branch, whatever `--tag` names;
to keep an earlier one, give it with `--file`.
It keeps the data, the licence, the keys, the sign-ins and `.env`: the console address and the
database passwords are made once, on the first install, and never replaced. To stay on a
version, give the same `--tag` on every run.

## Where things live

| Path | Holds |
|---|---|
| `~/otdots-deploy/otdots-deploy.yml` | the compose file (replaced on every run) |
| `~/otdots-deploy/.env` | the console address, this install's own database passwords and the OTdots version. Keep it private; never share it. |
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
OTdots licence; see your licence agreement.
