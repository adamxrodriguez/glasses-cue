```text
           _________________               _________________
   _______/                 \_____________/                 \_______
  /      |  //               |  _______  |  //               |      \
 /       | //                | /       \ | //                |       \
/        |                   |/         \|                   |        \
          \                 /             \                 /          )
           \               /               \               /          ) )  "Ask who owns
            '.           .'                 '.           .'          ) ) )   the budget."
              '-._____.-'                     '-._____.-'
```

# Glasses Cue

[![CI](https://github.com/adamxrodriguez/glasses-cue/actions/workflows/ci.yml/badge.svg)](https://github.com/adamxrodriguez/glasses-cue/actions/workflows/ci.yml)
[![License: MIT](https://img.shields.io/badge/license-MIT-blue.svg)](LICENSE)

**A quiet voice in your ear that knows what you walked in to ask.**

Glasses Cue is an iPhone app for smart glasses with a mic and speakers. The goal: it follows the conversation, and speaks one short cue only when that would change what you say next. The rest of the time it stays silent.

There's nothing to install on the glasses. The phone treats them as a Bluetooth headset and does the work.

> **Status: early, built in public.** What's here today is an audio test app. It listens, transcribes on the phone, and speaks a fixed test cue. The AI part isn't built yet.

## How it will work

```text
  glasses or phone mic
           |
           v
  speech to text, on the phone      <- working on this now
           |
           v
  your agenda + notes + the last few minutes
           |
           v
        Claude  ----->  nothing worth saying?  silence
           |
           v
  one short cue, in your ear
```

## Roadmap

- [x] Phase 0 app: capture, on-device transcription, test cue, gap report
- [ ] Phase 0 results: can the glasses' mic hear people across a table?
- [ ] Cue engine: agenda, notes, timing, and knowing when to shut up
- [ ] Transcript and summary carried into the next session

Phase 0 comes first for a reason. Headset mics are built for the person wearing them. If this one can't hear the room, the phone's mic listens and the glasses only speak.

## Please don't secretly record people

Many places, Florida included, generally require **everyone's** consent to record a private conversation. Using only the mic may give the people around you no visible sign that it's on. Tell people, and get a yes first.

The test app keeps audio and transcripts on your phone. Once cues are built, transcript text and your notes will go to Claude; audio will not.

## Try it

1. Pair the glasses with this iPhone and make a normal phone call through them.
2. On the iPhone (iOS 26 or later), turn on Settings > Privacy & Security > Developer Mode.
3. On the Mac, install the current Xcode, then add your Apple Account under Xcode > Settings > Accounts. A free account is fine.
4. In Terminal:

   ```sh
   git clone https://github.com/adamxrodriguez/glasses-cue
   cd glasses-cue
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

## Contributing

Tried it on your own glasses? Open an issue with the model and how the podcast test went at 1 m and 3 m. **Don't post recordings or transcripts of real conversations.**

## License

[MIT](LICENSE). An independent project, not affiliated with or endorsed by any glasses maker, Apple or Anthropic.
