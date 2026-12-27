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
arrive while the app is open. Deploying functions needs the Firebase project to
be on the pay-as-you-go (Blaze) plan, which has a free allowance.

## Calls between different networks

Two phones on mobile data or a strict network need a TURN relay. Without one,
those calls end in "Couldn't connect".

1. Get a relay. Open Relay (metered.ca) has a free plan. Its dashboard gives
   you addresses, a username and a password.
2. In the Firebase console, open Firestore and add a document `calls` in a
   collection `config`, with these string fields:

   | Field | Value |
   | --- | --- |
   | `turnUrls` | The addresses, separated by commas. Include one ending in `:443?transport=tcp`, for networks that block everything else. |
   | `turnUsername` | The username |
   | `turnPassword` | The password |

3. To check it, add a boolean field `relayOnly` set to `true` and make a call.
   Every call now has to use the relay, so if it connects, the relay works.
   Then delete `relayOnly`.

No new build is needed. Anyone signed in to the app can read these settings, so
use a relay account that is only for this app.

## Where things are

| Folder | What's in it |
| --- | --- |
| `lib/calls` | `CallCoordinator` places and receives calls. `CallSession` is one call. |
| `lib/screens` | One file per screen |
| `lib/services` | Firestore, notifications, and Android features |
| `lib/theme.dart` | Colours, type, and the colour each person gets |
