# Glasses Cue

A personal iPhone app that listens through smart glasses and speaks short cues. The glasses act as a Bluetooth headset; nothing is installed on them.

**Now: Phase 0, the audio test.** It answers one question before anything else gets built: can we hear a conversation well enough? No Claude calls yet. Audio and transcripts stay on the phone.

Practice audio only for now: your own voice, podcasts, mock meetings. In Florida, recording a private conversation generally needs everyone's consent, and there is no LED to warn people.

## Set up once

1. Pair the glasses with this iPhone and make a normal phone call through them.
2. On the iPhone (iOS 26 or later), turn on Settings > Privacy & Security > Developer Mode.
3. On the Mac, install the current Xcode, then add your Apple Account under Xcode > Settings > Accounts. A free account is fine.
4. In this folder:

   ```sh
   brew install xcodegen
   echo 'PRODUCT_BUNDLE_IDENTIFIER = com.YOURNAME.glassescue' > Local.xcconfig
   xcodegen generate
   open GlassesCue.xcodeproj
   ```

5. In Xcode, select the GlassesCue target > Signing & Capabilities, and choose your Personal Team.
6. Plug in the iPhone, pick it as the destination, and press Run. If iOS blocks the app, trust it under Settings > General > VPN & Device Management.

A free account's install stops opening after 7 days. Press Run again to renew it. To keep your team selected after regenerating the project, add `DEVELOPMENT_TEAM = YOURTEAMID` to `Local.xcconfig`.

## The tests

Each run saves a folder with `report.txt` and the audio. Find it in the Files app under On My iPhone > Glasses Cue.

| # | Do this | Pass |
|---|---|---|
| 1 | Install and run | It opens and Start works |
| 2 | Glasses mic. Play the same 2-minute podcast clip from a speaker at 1 m, then 3 m | You can follow the conversation from the transcript alone |
| 3 | Phone mic, phone on the table. Repeat test 2 | Same |
| 4 | Speak test cue, with "Ignore mic while a cue plays" on, then off | You hear it. With it on, the cue is not in the transcript |
| 5 | Turn on the 5-minute cue, start a long podcast, lock the phone for 60 minutes | 0 audio gaps, and you heard the cues |
| 6 | While listening: fold the glasses, take a call, walk out of range, tap the glasses | It pauses and says why. Note what happens afterwards |
| 7 | Note the glasses' battery before and after test 5 | Just record it. The report has the phone's |

**Deciding:** if test 2 fails and test 3 passes, the phone's mic listens and the glasses only speak. If both fail, stop and rethink.

## Layout

- `App/`: the iOS app
- `Packages/CueCore/`: plain Swift logic, tested with `swift test --package-path Packages/CueCore`
- `project.yml`: generates the Xcode project; edit this, not the `.xcodeproj`
