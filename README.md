<p align="center">
  <img src="assets/branding/hinata_banner.svg" alt="hinata" width="560">
</p>

<p align="center">
  <a href="https://github.com/hinata-platform/hinata-app/actions/workflows/ci.yml"><img alt="CI" src="https://github.com/hinata-platform/hinata-app/actions/workflows/ci.yml/badge.svg"></a>
  <a href="LICENSE"><img alt="License: GPL-3.0" src="https://img.shields.io/badge/license-GPL--3.0-blue"></a>
</p>

# hinata app

hinata is open-source project management that you host yourself. This repository
is the client app, written in Flutter. One codebase runs on Android, iOS, macOS,
Windows, Linux and the web. The app talks to your own
[hinata server](https://github.com/hinata-platform/hinata-server) and has no
server address built in.

![The hinata board on Linux](docs/screenshots/linux/board.png)

User guide and self-hosting docs: **[hinata.ahmadre.com](https://hinata.ahmadre.com)**

## What's inside

- Projects, teams and issues with epics, stories and subtasks
- Boards, backlogs and sprints, plus a timeline view
- Comments with replies, reactions and voice notes, updated live
- Knowledge base
- Time tracking, timesheets and absences
- Shift planning
- Reports, search and notifications
- Git integration for GitHub, GitLab and Bitbucket
- Several servers side by side, each with its own sign-in
- Nine languages: English, German, Spanish, French, Russian, Arabic, Hindi,
  Japanese and Chinese

## Get the app

| Platform | Where |
| --- | --- |
| Android | [Google Play](https://play.google.com/store/apps/details?id=com.ahmadre.hinata) |
| iOS and iPadOS | [App Store](https://apps.apple.com/us/app/hinata/id6781889251) |
| macOS | [Mac App Store](https://apps.apple.com/us/app/hinata/id6781889251) |
| Windows | [Microsoft Store](https://apps.microsoft.com/detail/9N5NVNPKBBLR) |
| Linux | [Snap Store](https://snapcraft.io/hinata) |
| Web | Docker image `ghcr.io/hinata-platform/hinata-app` (see [below](#web-image)) |

On first launch the app asks for your server URL. If you don't have a server
yet, start with the [self-hosting guide](https://hinata.ahmadre.com/en/self-hosting.html).

## Develop

### Prerequisites

- Flutter **3.50.1** (pinned in [`.fvmrc`](.fvmrc)). With [FVM](https://fvm.app),
  run `fvm install` and prefix commands with `fvm`.
- Dart SDK `^3.11.3` (comes with Flutter)
- The platform toolchains you want to build for (Xcode, Android SDK, Visual
  Studio, GTK 3)
- A running hinata server. Its README explains
  [local development](https://github.com/hinata-platform/hinata-server#readme).
  By default it listens on port 8080.

### Run

```bash
flutter pub get
flutter run
```

On the connect screen, enter your server URL:

| Where the app runs | URL for a local server |
| --- | --- |
| Desktop, iOS simulator | `http://localhost:8080` |
| Android emulator | `http://10.0.2.2:8080` |

For the web build, give it a fixed port and allow that origin on the server:

```bash
flutter run -d chrome --web-port 8081
# on the server: HINATA_CORS_ALLOWED_ORIGINS=http://localhost:8081
```

You can save more servers later and switch between them in the app.

### Linux

Linux needs a few extra system packages. [docs/LINUX.md](docs/LINUX.md) lists
them, explains what works differently on Linux, and covers the Snap, Flatpak and
AppImage recipes in [packaging/linux](packaging/linux).

## Project structure

```text
lib/
  core/        API client, models, repositories, blocs, router,
               theme, i18n, storage, shared widgets
  features/    one folder per area: issues, board, sprint, gantt,
               knowledge, shifts, time, admin, ...
assets/
  i18n/        translations, one common.json per language
packages/      local plugins (Linux audio, Android device lock)
test/          unit, widget and golden tests
integration_test/
tool/          release and store tooling
```

The app uses bloc for state, go_router for navigation, dio for HTTP and
i18next for translations. Screens talk to a bloc or cubit, the bloc calls
`HinataRepository`, and the repository uses `ApiClient`.

## Test

```bash
flutter analyze
flutter test
```

CI runs the same two commands on every pull request.

- Golden tests live in [test/design](test/design). They are recorded on macOS
  and skipped on other systems, because Linux renders edges and blurs slightly
  differently. To update them on a Mac:
  `flutter test --update-goldens test/design`
- The translation tests fail if a key is missing in any language. Add every new
  string to all files in `assets/i18n/`.
- Tests in [integration_test](integration_test) need a device or simulator.
  Each file says how to run it.

## Build and release

- **Store builds** are made by
  [release.yml](.github/workflows/release.yml) when a `v*` tag is pushed.
  [tool/release.sh](tool/release.sh) bumps the version and pushes the tag.
  See [docs/RELEASING.md](docs/RELEASING.md) and [docs/FASTLANE.md](docs/FASTLANE.md).
- **Release notes** for the stores live in [release/notes](release/notes), one
  JSON file per version. CI checks them with `python3 tool/gen_changelog.py --check`.
- **Pull request checks** are in [ci.yml](.github/workflows/ci.yml). They build
  web, iOS, macOS, Windows and Linux.

### Web image

Every push to `main` publishes the web app as a container image. The backend is
set when the container starts, not at build time:

```bash
docker run -p 8080:80 \
  -e HINATA_DEFAULT_SERVER=https://api.example.org \
  ghcr.io/hinata-platform/hinata-app:latest
```

Leave `HINATA_DEFAULT_SERVER` empty and the app shows the connect screen.

## Contributing

Bug reports, translations and pull requests are welcome. Open issues in this
repository for anything in the app, and in
[hinata-server](https://github.com/hinata-platform/hinata-server) for the API.
The [contributing guide](https://hinata.ahmadre.com/en/contributing.html) has the
conventions. In short:

- Keep pull requests small, one change each.
- Run `flutter analyze` and `flutter test` before you push.
- No hard-coded user-facing text. Every string goes through i18n.
- Icons come from Lucide (`lucide_icons_flutter`).

Related repositories:
[hinata-server](https://github.com/hinata-platform/hinata-server) (API),
[helm-charts](https://github.com/hinata-platform/helm-charts) (Kubernetes),
[hinata-platform.github.io](https://github.com/hinata-platform/hinata-platform.github.io) (docs site).

## License

GPL-3.0. See [LICENSE](LICENSE).
