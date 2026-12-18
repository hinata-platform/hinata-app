# Releasing hinata

There are two release tracks. They do not depend on each other.

| Track | What it ships | Trigger |
|-------|---------------|---------|
| Native apps | Google Play, App Store, Mac App Store, Microsoft Store, Snap Store, AppImage | a `vX.Y.Z` git tag |
| Web app | container image `ghcr.io/hinata-platform/hinata-app` | every push to `main` |

## Native apps

### Start a release

The simplest way is the **Release (button)** workflow in the Actions tab
([release-button.yml](../.github/workflows/release-button.yml)). Pick a bump
(`patch`, `minor`, `major`) or type an exact version, then run it. It bumps
`pubspec.yaml` on `main`, tags `vX.Y.Z` and starts the store builds.

From a terminal, [tool/release.sh](../tool/release.sh) does the same:

```bash
tool/release.sh patch     # 1.0.2 -> 1.0.3
tool/release.sh minor     # 1.0.2 -> 1.1.0
tool/release.sh major     # 1.0.2 -> 2.0.0
tool/release.sh 1.4.0     # exact version
```

The version in `pubspec.yaml` is `X.Y.Z+B`. `B` is the build number. Google
Play uses it as the version code, so it has to be higher than the last upload.

### What the tag builds

[release.yml](../.github/workflows/release.yml) runs one job per store:

- Android to Google Play
- iOS and macOS to TestFlight, or to App Store review with `submit`
- Windows to the Microsoft Store
- Linux as an AppImage (run artifact) and as a snap for both architectures

Store release notes come from [release/notes](../release/notes), one JSON file
per version. Fastlane details are in [FASTLANE.md](FASTLANE.md).

### Steps the stores keep manual

- Google Play: roll out the release in the Play Console.
- App Store and Mac App Store: submit the TestFlight build for review, unless the
  run already did.
- Anything the stores ask for in their consoles (questionnaires, review notes)
  stays manual.

## Web app

Every push to `main` builds the web app and publishes it as a container image
(`:latest`, plus a version tag for `v*` tags). The image has no server address
built in. Set `HINATA_DEFAULT_SERVER` when the container starts:

```bash
docker run -p 8080:80 \
  -e HINATA_DEFAULT_SERVER=https://api.example.org \
  ghcr.io/hinata-platform/hinata-app:latest
```

To update a running deployment, pull the new image and recreate the app
container. With the [Helm chart](https://github.com/hinata-platform/helm-charts),
bump the image in your values.
