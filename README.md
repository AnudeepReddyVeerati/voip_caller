# VoIP Caller

Voice and video calls between people who have the app. Flutter, with Firebase
for accounts and signalling and WebRTC for the call itself.

## Run it

1. Put your Firebase `google-services.json` in `android/app/`.
2. `flutter pub get`
3. `flutter run`

`flutter test` runs the tests.

## Deploy the Firebase side

```
firebase deploy --only firestore:rules
cd functions && npm install && cd ..
firebase deploy --only functions
```

The functions ring a phone when the app is closed. Without them, calls only
arrive while the app is open.

## Calls between different networks

Two phones on strict or mobile networks need a TURN relay. The app falls back
to a shared public one that may be down. To use your own:

```
flutter build apk --dart-define=TURN_URL=turn:host:3478 \
  --dart-define=TURN_USER=user --dart-define=TURN_PASS=pass
```

## Where things are

| Folder | What's in it |
| --- | --- |
| `lib/calls` | `CallCoordinator` places and receives calls. `CallSession` is one call. |
| `lib/screens` | One file per screen |
| `lib/services` | Firestore, notifications, and Android features |
| `lib/theme.dart` | Colours, type, and the colour each person gets |
