# Roomly

A real estate app built on the VModal Flutter SDK. Buyers type what they want ("a pool with a sea view",
"a kitchen with a marble island") and the house tour opens at that exact moment.

Three homes are bundled (Casa Alba, Oak Loft, Dune House), each with a video tour in `assets/videos`.

## Demo

<img width="1225" height="812" alt="image" src="https://github.com/user-attachments/assets/df08e50a-1ea7-4675-be7c-87e4587f346a" />



<img width="1318" height="751" alt="image" src="https://github.com/user-attachments/assets/2668b031-5998-465a-a86a-1973bbd45383" />


https://roomly-vmodal-demo.vercel.app




## Run

The SDK is pulled from GitHub (pinned to the 1.3.0 release commit, same as `app_house`). Then:

```bash
flutter pub get
flutter run --dart-define=VMODAL_API_KEY=YOUR_KEY
```

The key is read at build time only and is never stored in the code. Without it, open Search settings in the
app and paste a key. Optional: `--dart-define=DEMO_TOUR=true` plays a hands-free demo of the search flow.

On first launch choose **Prepare videos for search**: the tours are uploaded to the collection `roomly_homes`
(stream `house_tours`) and indexed, then search is enabled.

## Tests

```bash
flutter test
```
