# Video Screensaver for rooted LG webOS TVs

Plays your own videos from a USB drive as the TV's screen saver.

- Starts when the TV's own screen saver would, and any remote key dismisses it.
- Shuffles the videos on the drive. With no drive, a built-in clip plays.
- On supported firmware, matches the brightness to the room using the TV's
  light sensor.

Needs [Homebrew Channel](https://www.webosbrew.org/) with root.

**Tested on one TV only:** LG OLED65G1PTA, webOS 6.5.3, firmware 03.53.45. It
should work on other webOS 6 TVs, where LG's screen saver is a QML app. It
refuses to turn on where it is not. Use at your own risk: it runs as root.

## Install

In Homebrew Channel, open Settings, choose **Add repository** and enter:

```
https://raw.githubusercontent.com/kwanLeeFrmVi/lgtv-video-screensaver/main/apps.json
```

Install **Video Screensaver** from the list, open it and press **Turn on**.

Press **Turn off** in the app before uninstalling it.

## Videos

Put `.mp4`, `.mov` or `.m4v` files in a folder named `Screensaver` (or
`LGTV_4K`) at the top of a USB drive. New files are picked up within about 15
seconds.

All videos play by default. In the app, **Videos** previews each one and lets
you untick those you do not want; videos added later start ticked.

**Every clip needs an audio track, even a silent one.** Without it the TV
freezes on the first frames. This converts a clip to a format that works and
adds a silent track:

```sh
ffmpeg -i in.mp4 -f lavfi -i anullsrc=r=48000:cl=stereo -map 0:v:0 -map 1:a \
  -c:v libx264 -pix_fmt yuv420p -level 5.1 -c:a aac -shortest \
  -movflags +faststart out.mp4
```

## Brightness

LG has no API for the light sensor, so [`lux.py`](app/assets/lux.py) reads its
value from the memory of the TV's picture process, and only on the exact
firmware build it was measured on. On any other build the screen saver plays
at a fixed brightness and no picture setting is touched.

Where it is supported, two picture settings change while the screen saver
runs: Energy Saving goes to Auto, which turns the sensor on, and in a bright
room OLED Light goes up. Your own values are saved to disk first and put back
when the screen saver ends, or at the next start after a power cut.

**Auto brightness** in the app turns this off. The screen saver then plays at a
fixed brightness and no picture setting is touched.

## How it works

LG's screen saver app is not modified. A folder holding this one is
bind-mounted over it, and a Homebrew Channel boot hook repeats that after a
restart. The log is `/tmp/photo-screensaver.log`.

## Build

`./build.sh` writes the `.ipk` and its manifest to `dist/`, and updates
`apps.json`. The version comes from `app/appinfo.json`.

## Credits and licence

MIT, see [LICENSE](LICENSE). Based on
[Iktwo/lgtv_photo_screensaver](https://github.com/Iktwo/lgtv_photo_screensaver).
Running the script through Homebrew Channel follows
[webosbrew/custom-screensaver](https://github.com/webosbrew/custom-screensaver).

The built-in clip is [Pexels video 9665448](https://www.pexels.com/video/9665448/),
under the [Pexels licence](https://www.pexels.com/license/), not MIT.
