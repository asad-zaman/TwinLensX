# Building and releasing

## Build a package

```sh
dart tool/build.dart PLATFORM    # macos, windows, linux, android, or all
```

The result goes to `dist/`, named after the version in `pubspec.yaml`. Flutter builds a desktop
app only on its own system, so `all` makes whatever the computer it runs on can.

| Platform | Result | Runs on | Needs besides Flutter |
|---|---|---|---|
| `macos` | `-apple-silicon.dmg` and `-intel.dmg` | macOS | Xcode |
| `windows` | `-setup.exe`, or `.zip` without Inno Setup | Windows | Visual Studio 2022 with C++, [Inno Setup 6](https://jrsoftware.org/isinfo.php) |
| `linux` | `.tar.gz`, and `.deb` where `dpkg-deb` exists | Linux | clang, cmake, ninja-build, pkg-config, libgtk-3-dev |
| `android` | `.apk` | any of them | Android SDK |

The build uses the Flutter that the `dart` command belongs to. With several versions installed,
start it with the full path, such as `~/flutter/bin/dart tool/build.dart macos`.

On a Mac, `./build_mac.sh` builds the app and installs it in `~/Applications`. To choose a Flutter there: `FLUTTER=~/flutter/bin/flutter ./build_mac.sh`.

## Release on GitHub

`.github/workflows/release.yml` runs the tests and builds all four platforms.

1. Raise both parts of the version in `pubspec.yaml`: `1.0.0+1` becomes `1.0.1+2`. Commit and push.
2. Push a tag with the same version:

   ```sh
   git tag v1.0.1
   git push origin v1.0.1
   ```

3. A draft release appears under Releases, with every file and its checksum. Look it over and publish it.

To only try the build, use Actions → Release → Run workflow. That makes no release.

### Android signing key

Android installs an update only if it is signed with the same key as the app it replaces.
Without a key of your own, every release gets a different one. Make a key once:

```sh
keytool -genkeypair -keystore ~/twinlensx.jks -storetype PKCS12 -alias twinlensx -keyalg RSA -keysize 4096 -validity 10000
```

Keep the file and its password safe and out of the repository: a lost key cannot be replaced.
Then add two secrets under Settings → Secrets and variables → Actions:

| Secret | Value |
|---|---|
| `ANDROID_KEYSTORE_BASE64` | What `base64 -i ~/twinlensx.jks \| pbcopy` copies on a Mac |
| `ANDROID_KEYSTORE_PASSWORD` | The password |

To sign on your own computer, set `ANDROID_KEYSTORE` to the path of the key and
`ANDROID_KEYSTORE_PASSWORD` to its password before running the build.

## Pictures

| After changing | Run |
|---|---|
| `tool/logo.webp` or `tool/name.webp` | `flutter test tool/make_icons_test.dart` |
| How the app looks | `flutter test tool/make_screenshots_test.dart` (on a Mac) |
