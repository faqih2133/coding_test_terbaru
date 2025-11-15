# Insta Travel Scenes (Flutter + Firebase)

A minimal demo to upload one portrait and generate multiple social-media-ready travel/lifestyle scenes using a Firebase Cloud Function proxying an AI image generation API (NanoBanana or Google Gemini).

## Features
- Anonymous auth (Firebase)
- Upload original image (Firebase Storage)
- Save metadata (Firestore)
- Trigger generation via Cloud Function
- Display generated variations in a modern UI

## Prerequisites
- Flutter SDK installed
- Firebase project created
- Android: add `google-services.json` to `android/app/`
- iOS: add `GoogleService-Info.plist` to `ios/Runner/`
- Firebase CLI (optional for deployment)

## Setup
1) Install packages:
```
cd insta_travel_scenes
flutter pub get
```

2) Configure Firebase in Flutter:
- Recommended: run FlutterFire CLI
```
dart run flutterfire_cli configure
```
- This generates `lib/firebase_options.dart`, then uncomment the line in `main.dart` to initialize with `DefaultFirebaseOptions.currentPlatform`.
- Or rely on platform files (`google-services.json` / `GoogleService-Info.plist`) and the `Firebase.initializeApp()` used in `lib/main.dart`.

3) Cloud Functions
```
cd functions
npm i
```
Set environment variables for the provider you choose:
```
# choose one:
# Stub mode (no API key needed, uses Unsplash placeholders)
export IMAGE_PROVIDER=stub

# NanoBanana
export IMAGE_PROVIDER=nanobanana
firebase functions:secrets:set NANOBANANA_API_KEY

# Gemini
export IMAGE_PROVIDER=gemini
firebase functions:secrets:set GEMINI_API_KEY
```
Alternatively on hosting platform, set:
```
IMAGE_PROVIDER=nanobanana
NANOBANANA_API_KEY=...
GEMINI_API_KEY=...
```

Deploy functions:
```
firebase deploy --only functions
```

4) Run the app:
```
cd ..
flutter run
```

## Notes
- The Cloud Function returns generated URLs and also writes them into `users/{uid}/photos/{photoId}/generated`.
- In `functions/src/index.ts`, replace the pseudo API calls with the real NanoBanana/Gemini endpoints and payloads you have access to.
- Images are copied into Firebase Storage under `users/{uid}/generated/{photoId}/...`. We restrict access via Storage Rules so only the owner can read/write.
- Firestore Rules restrict all reads/writes to a user's own documents.
- Secrets are never shipped to the client; keys are stored as Firebase Functions secrets.

## Security & Privacy
- No API keys in the Flutter client.
- All AI calls happen in a callable Cloud Function using secrets (`NANOBANANA_API_KEY`, `GEMINI_API_KEY`).
- Auth required; the function validates `request.auth.uid` matches `userId`.
- Images are stored in Firebase Storage with owner-only access.
- Firestore/Storage rules in project root (`firestore.rules`, `storage.rules`) enforce data isolation.
- Client and function include basic error states to avoid leaking sensitive detail.

# insta_travel_scenes

A new Flutter project.

## Getting Started

This project is a starting point for a Flutter application.

A few resources to get you started if this is your first Flutter project:

- [Lab: Write your first Flutter app](https://docs.flutter.dev/get-started/codelab)
- [Cookbook: Useful Flutter samples](https://docs.flutter.dev/cookbook)

For help getting started with Flutter development, view the
[online documentation](https://docs.flutter.dev/), which offers tutorials,
samples, guidance on mobile development, and a full API reference.
