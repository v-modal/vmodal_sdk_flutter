# House Styles

House Styles is a Flutter app for browsing house styles by describing them.
Upload a video of houses, then search it in plain words, such as
`house with triangular rooftop`. The app shows the matching frames with their
timestamps, grouped by video, and a tap plays the video from that moment.

It is built on the VModal SDK example
[`05_framebase_userlogin`](https://github.com/v-modal/vmodal_sdk_flutter/tree/main/example/05_framebase_userlogin)
and keeps its app-user sessions, owner-scoped local storage, upload, indexing and
playback. Android and iOS.

## Screenshots

| Sign-in | Library | Search |
| --- | --- | --- |
| ![Developer sign-in under the cover photo](readme_assets/1_sign_in.png) | ![Library with the tour as a full-width cover, the upload button and the library list](readme_assets/2_library.png) | ![Search page with the example queries](readme_assets/3_search.png) |

| "house with triangular rooftop" | "white house with a front porch" | "house covered in snow" | Playback at a match |
| --- | --- | --- | --- |
| ![A-frame at 00:00 and gasshō-zukuri at 00:36](readme_assets/4_results_rooftop.png) | ![White Victorian with a porch at 00:16, Victorian with a wraparound porch at 00:44](readme_assets/5_results_porch.png) | ![Tudor Revival at 00:40 and Craftsman bungalow at 00:28, both in snow](readme_assets/6_results_snow.png) | ![The tour playing from 00:40, the Tudor Revival](readme_assets/7_playback.png) |

### Design

Ivory and near-black with a bronze accent, Cormorant Garamond for titles and
Instrument Sans for text. The library opens on the tour as a full-width cover,
search results are large cards with the style name under each frame, and the
icon is a bronze house on charcoal. The palette, type and component styles are
in [`lib/ui/style.dart`](lib/ui/style.dart).

![Before and after: library, results and playback](readme_assets/before_after.png)

## What the app does

- **Upload video**: pick an MP4 (up to 100 MB). The app offers to upload it and
  rebuild the visual index right away.
- **Search box** with ready examples. It starts with
  `house with triangular rooftop`; the others are `white house with a front
  porch`, `red brick house`, `modern house with a flat roof`, `log cabin in the
  woods` and `cottage with a thatched roof`. Any description works.
- **Results** are frames from the visual index, grouped by video, two per video
  with "Show more". Each frame shows its timestamp; frames from the bundled tour
  also show the style on screen at that second.
- **Playback** opens the video at the matching second, with the other matching
  moments underneath. While the bundled tour plays, the sheet shows which style
  is on screen.
- **Bundled sample**: `house_styles_tour.mp4`, 48 seconds, twelve house styles
  (A-frame, red brick, modern flat roof, thatched cottage, white Victorian with a
  porch, log cabin, Spanish tile roof, Craftsman bungalow, mid-century modern,
  gasshō-zukuri farmhouse, Tudor Revival, Victorian with a wraparound porch).
  All photos are CC0; sources and edits are in [MEDIA_SOURCES.md](MEDIA_SOURCES.md).

## Run it

You need Flutter 3.44 or newer (tested with 3.44.6), an Android or iOS device or
emulator, and a VModal API key ([beta access](https://v-modal.com/page/contact.ts)).

```bash
cd app_house
flutter pub get
flutter run --device-id DEVICE_ID
```

The SDK comes from GitHub, pinned to the 1.3.0 release commit, because pub.dev
had 1.2.3 when this was written (see `pubspec.yaml`).

1. Paste the API key on the sign-in screen and tap **Continue**.
2. If the library shows **Prepare videos for search**, tap it. The tour is
   uploaded and indexed; in testing this took about 30 seconds. With the beta key
   used for this delivery, `house_styles_demo` already holds the tour and its
   index, so search works right away.
3. Open **Search house styles** and tap an example, or type your own.

### iOS with Xcode 27

The iOS deployment target is 15.0, the lowest Xcode 27 accepts. With Flutter
3.44.6 and Xcode 27.1, `flutter build ios --simulator` failed in Flutter's own
framework check even though the framework had both architectures. Building the
simulator app for Apple silicon only worked:

```bash
FLUTTER_XCODE_ARCHS=arm64 FLUTTER_XCODE_ONLY_ACTIVE_ARCH=YES \
  flutter build ios --simulator --debug --no-codesign
```

## Developer sign-in and production sign-in

The template signs people in with Firebase and asks a trusted backend (the
issuer) for a short-lived envelope: the VModal key, the person's library and
their permissions. Neither exists in a fresh checkout, so this app adds
[`DeveloperAccess`](lib/user/developer_access.dart), a development-only stand-in
for both:

- The key typed on the sign-in screen is kept in memory only. It is never
  stored, logged or compiled into the app, and **Sign out** clears it.
- `auth.me()` confirms the key, then the app builds the same version-1
  envelope an issuer would: collection `house_styles_demo`, stream
  `house_tour`, read and write access, valid for one hour. The template's
  session controller renews it before it expires.
- A rejected key returns to the sign-in screen with the reason. Server and
  network errors keep the key and offer **Retry**.

For production, keep the rest of the app and inject a real
`FirebaseAuthAdapter` and a `VmodalCredentialSource` backed by your issuer, as
the template's README describes. Do not ship the developer sign-in: whoever has
the key can reach everything the key can.

## How search behaved in testing

Tested on 2026-10-21 on an Android emulator (API 36) against the live VModal
beta service, after uploading the tour and building the image index. Searches
used the default focused cutoff (distance ≤ 0.85). The table lists the first
two results the app shows for each query, in the order the service ranked them.

| Query | First two results (time · style on screen) |
| --- | --- |
| house with triangular rooftop | 00:00 A-frame · 00:36 gasshō-zukuri (expanded: then 00:44 Victorian, 00:12 thatched cottage, 00:19 white Victorian, 00:27 Spanish tile roof) |
| white house with a front porch | 00:16 white Victorian with a porch · 00:44 Victorian with a wraparound porch |
| red brick house | 00:04 red brick · 00:40 Tudor Revival |
| modern house with a flat roof | 00:08 modern, flat roof · 00:32 mid-century modern |
| log cabin in the woods | 00:20 log cabin · 00:32 mid-century modern |
| cottage with a thatched roof | 00:12 thatched cottage · 00:36 gasshō-zukuri (also thatched) |
| house covered in snow | 00:40 Tudor Revival · 00:28 Craftsman bungalow (both photographed in snow) |
| house with a red tile roof | 00:27 Spanish tile roof · 00:04 red brick |
| a dog on a beach | no results |

In every query the first result was the house the query describes. The other
results were related styles: a second thatched roof, other gables, the other
house in snow.

The upload button was tested with a separate 10-second clip of two other houses.
After upload and re-indexing (about 40 seconds), `blue victorian house` returned
that clip first and then the tour's Victorian houses, grouped by video.

On iOS, an automated run on the iOS 27 simulator (iPhone 17) signed in with the
same key, searched `house with triangular rooftop` (00:00 A-frame, 00:36
gasshō-zukuri) and opened playback at the A-frame. The other searches above were
run on Android.

## Things to watch out for

- **A wrong key may not get a 401.** During testing the beta gateway answered an
  unknown key with HTTP 503 `issuer_unavailable`. The app shows the status code
  and offers **Retry** and **Sign out**, so check the key before retrying.
- **The beta key is shared.** It can see many collections. Everyone who runs
  this app with the same key shares the `house_styles_demo` collection,
  including **Storage & deletion → Delete cloud library**. For your own tests,
  change `developerLibraryScope` in `lib/user/developer_access.dart`.
- **Search always finds the nearest frames.** Distance means "closer is
  better", not confidence. The focused cutoff hides weak matches;
  **Include looser matches** in the search menu shows them.
- **Preparing starts a new image index job** for the collection, with
  `reProcess: true` as in the template. It took about 30 seconds for the tour
  and about 40 seconds after adding a 10-second clip.
- **Captions come from the tour's slide order** (`lib/data/house_tour.dart`),
  not from the search service. Your own videos show timestamps only.
- **Imported videos have no cover image** in the library; only the bundled tour
  has one.

## Tests

```bash
flutter analyze
flutter test
```

67 offline tests, all passing: the template's tests for session isolation,
owner storage, renewal and failures (adapted to the house library), plus tests
for the developer sign-in (envelope, rejected key, server errors, sign-out) and
the house-styles screens (example queries, captions, upload access, sign-in
form). No test needs a key or network access.

## What changed from the template

| File | Change |
| --- | --- |
| [`lib/user/developer_access.dart`](lib/user/developer_access.dart) | New: development-only sign-in with a runtime API key |
| [`lib/data/house_tour.dart`](lib/data/house_tour.dart) | New: tour slide order, captions and example queries |
| [`lib/ui/style.dart`](lib/ui/style.dart) | New: palette, type and theme |
| [`lib/main.dart`](lib/main.dart) | House Styles screens: cover with the tour, upload button, example queries, large captioned result cards, "Now showing" in playback |
| [`lib/user/login_page.dart`](lib/user/login_page.dart) | Cover photo and API key form when the developer sign-in is used |
| [`lib/data/archive_controller.dart`](lib/data/archive_controller.dart) | Bundled tour instead of the street clips |
| `assets/`, `android/`, `ios/` | Tour video and cover, Cormorant Garamond font, app name, `app.housestyles.search` id, house icon, iOS 15.0 |

## Media and license

The source code is under the [MIT License](LICENSE), as in the template. The
tour is made from CC0 photos on Wikimedia Commons; see
[MEDIA_SOURCES.md](MEDIA_SOURCES.md). Cormorant Garamond and Instrument Sans
are under the SIL Open Font License (`assets/fonts/OFL-CormorantGaramond.txt`,
`assets/fonts/OFL.txt`).
