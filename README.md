# ScrollFlip

A tiny macOS menu bar app that reverses the scroll direction of a mouse wheel and leaves the trackpad alone.

macOS has a single "Natural scrolling" switch that applies to every pointing device. Most people want natural scrolling on the trackpad and the classic direction on a wheel mouse. ScrollFlip keeps the system setting for the trackpad and flips only the wheel.

- One Swift file, no dependencies, no network access, no data collected
- Vertical and horizontal axes can be reversed separately, for the wheel and for the trackpad
- Works on Apple silicon and Intel Macs, macOS 13 or later

## Install

### Download

1. Download `ScrollFlip-<version>.zip` from the [latest release](https://github.com/pm920/scrollflip/releases/latest) and unzip it.
2. Move `ScrollFlip.app` into `/Applications` and open it.
3. The app is not notarized by Apple, so macOS blocks the first launch. Open **System Settings › Privacy & Security**, scroll down and click **Open Anyway** next to the ScrollFlip message.

### Build from source

Needs the Xcode Command Line Tools (`xcode-select --install`).

```sh
git clone https://github.com/pm920/scrollflip.git
cd scrollflip
./build.sh
```

`build.sh` builds a universal app into `build/`, copies it into `/Applications` and starts it. Use `./build.sh --no-install` to only build.

## Allow Accessibility access

ScrollFlip needs to see and change scroll events, which macOS only allows with Accessibility access. On first launch macOS asks for it. Turn ScrollFlip on in **System Settings › Privacy & Security › Accessibility**. The app notices the change by itself, no relaunch needed.

## Use

Click the arrows icon in the menu bar:

| Menu item | Default | What it does |
|---|---|---|
| Active | on | Turns all reversing on or off |
| Mouse wheel › Reverse vertical | on | Wheel scrolls the classic direction while the trackpad stays natural |
| Mouse wheel › Reverse horizontal | off | Same for tilt wheels and horizontal scrolling |
| Trackpad › Reverse vertical | off | Flips the trackpad against the system setting |
| Trackpad › Reverse horizontal | off | Same, horizontally |
| Start at Login | off | Adds a login item in `~/Library/LaunchAgents` |

A filled icon means ScrollFlip is active and has access. An outlined, dimmed icon means it is paused or still waiting for Accessibility access.

## How it tells a wheel from a trackpad

Trackpads and the Magic Mouse send smooth, pixel-based scroll events with a gesture phase. A classic wheel sends line steps without a phase. ScrollFlip reads these fields on every scroll event, so the Magic Mouse counts as a trackpad, and a mouse whose driver sends smooth pixel-based scrolling is treated like one too.

## Troubleshooting

- **Nothing changes after an update or rebuild.** macOS can tie the Accessibility grant to the old build. Remove ScrollFlip from the Accessibility list with the minus button, then add it again.
- **The wheel scrolls the wrong way round.** Check the "Natural scrolling" setting in System Settings › Mouse or Trackpad. ScrollFlip reverses whatever direction macOS delivers.

## Uninstall

1. Untick **Start at Login** and choose **Quit ScrollFlip**.
2. Delete `/Applications/ScrollFlip.app`.
3. Remove ScrollFlip from System Settings › Privacy & Security › Accessibility.

## License

[MIT](LICENSE)
