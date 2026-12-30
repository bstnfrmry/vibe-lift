# Manual

## Set up

You need a Mac with Xcode, signed in to your Apple account, and [xcodegen](https://github.com/yonaskolb/XcodeGen). You also need Tailscale on the Mac and the iPhone, signed in as the same person, and iOS 26. To build it yourself, change the team and bundle IDs in `project.yml`, and the bundle ID in `tools/install.sh`.

1. `tools/service.sh on` keeps the receiver running on the Mac, from login. `off` removes it, and `status` shows what it's doing. To run it by hand instead, use `mac/receiver.py`.
2. `tools/install.sh` installs the app and gives it the Mac's address and key. The iPhone has to be unlocked, and plugged in or on the same Wi-Fi.
3. Let your AI plan. For Claude Code, from this folder:

```sh
claude mcp add --scope user vibe-lift -- /usr/bin/python3 "$PWD/mac/mcp_server.py"
```

## At the gym

- **Confirm** saves the set with the reps shown. Change them first with − and +.
- Tap a set to correct it. Hold it to clear it.
- Tap the weight to change it, and an exercise to jump to it.
- The three dots on an exercise have history, an extra set, and skip. Those on a session add an exercise, change the order, or move it to another day of the week.
- Swipe the week to change week, and below it to change day. Tap the week's name for its note.
- **Start** puts the session on the lock screen. Confirming a first set does too. On a session planned for another day this week, it says **Do it today** and dates it today. The buttons there need the iPhone unlocked.

The reps on offer: the top of the range, or your last set if it fell short. For sets to failure, what you did on the same set last time.

## Runs, rides and weight

They're read from Apple Health when you open the app. A workout goes to the session of the same kind on the same day. Anything under 5 minutes is ignored, and when several devices recorded the same one, it keeps the one that knows the most. A workout without a planned session shows as "not in the plan", also when it's a planned run done on another day.

## For your AI

| tool | |
|---|---|
| `week` | a plan with its results and your weight |
| `history` | one exercise over time |
| `save_week` | writes a week's plan |
| `import_results` | adds results from before the app |
| `query` | any SQL that only reads |

It can't change what the iPhone logged, and can't drop a session or exercise that has results.

## Where things are

The database is `~/Library/Application Support/VibeLift/lift.db`, with the key next to it. Both are readable only by you, and never in this project. `sets` has one row per set:

```sh
sqlite3 ~/Library/Application\ Support/VibeLift/lift.db "SELECT date, load, group_concat(reps, ' ') FROM sets WHERE exercise = 'Squat' GROUP BY session"
```

The receiver listens on the Mac's Tailscale address only, port 8790. It needs the key, and locks onto the first iPhone or iPad of yours that arrives with it. To switch phones, delete `~/Library/Application Support/VibeLift/phone`.

## Limits

- It syncs when you open the app, a few seconds after a change, and when you leave it. If the Mac is asleep, it catches up next time.
- iOS ends a Live Activity after 8 hours.

## Change it

- `tools/test.sh` tests the logic, the Mac side, and a real sync from the simulator into a throwaway database.
- `tools/pictures.sh` runs through a session with made-up data, and leaves the pictures in `build/pictures`.
