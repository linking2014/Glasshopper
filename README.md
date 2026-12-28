<div align="center">
  <img src="app/icon/large.png" width="144" height="144" alt="">
  <h1>Glasshopper</h1>
  <p><b>The ⌘Tab your Mac deserves</b></p>
  <p>A window switcher made of glass. It shows windows, not apps.</p>
  <p><sub>macOS 26+ &nbsp;·&nbsp; Free &nbsp;·&nbsp; Open source &nbsp;·&nbsp; 100% natural bugs</sub></p>
</div>

![Seven windows in two rows, each on its own piece of clear glass, with the northern lights behind them. The second one has a green outline and three buttons, two others have a small icon.](images/grid.webp)

## Why

macOS has plenty of ways to switch windows, and I can't stand any of them.

⌘Tab switches *apps*: five Safari windows, one icon. ⌘\` walks through an app's windows in a circle, blind. Ten windows? Good luck. Mission Control slowly spreads all your windows across the screen, with no hint which one you used last, and you go hunting for the one you need. App Exposé is tidier, but just as slow.

I press ⌘Tab thousands of times a day. I just want it to show my windows. All of them, the latest first. And ⌥Tab, when I only need the app I'm in.

For a long time I lived on other people's switchers. They worked, but there was always something: ugly, buggy, or both.

So I gave up and made my own. I built it just for myself, exactly the way I like it, with no plans to publish it. Only later I thought, why not? Maybe someone else will like it too, or even find it useful.

Does it have bugs? Of course it does. But now they are my bugs, and they sit behind very nice glass.

## List view in this fork

This fork of [Glasshopper](https://github.com/des-works-dev/Glasshopper) adds a window list on the left and a full preview of the selected window on the right. Grid remains the default.

Hold **⌘Tab**, press **S**, then choose **List** or **Grid**. Click **Save** to keep the layout or press **Esc** to undo the change. The same layout applies to **⌥Tab**.

In List, press **↑** or **↓** to move through windows, wrapping at either end. **Tab** and **⇧Tab** also work. Scroll to move the selection or click a row or the preview to switch. The preview header keeps the window controls.

## How it works

**Tap ⌘Tab** to flip between your last two windows. The grid stays out of it, so nothing flashes on every switch.

**Hold ⌘Tab** and the grid opens: every window you have, with a preview, most recent first. Minimized windows and windows on other desktops are there too, each with its own small icon.

The grid opens after 0.1 seconds. You can set that anywhere from 0 to 0.3.

https://github.com/user-attachments/assets/fbaae524-8822-4075-bb29-5515b1386161

## Don't like how it looks? Change it

<p>
<picture>
  <source media="(prefers-reduced-motion: reduce)" srcset="images/settings.webp">
  <img src="images/film.gif" alt="The settings under the open grid. The pointer drags one slider after another, and the windows above change at once: square, round, black, clear, small, large.">
</picture>
</p>

The part I'm proud of. Press **S** while the grid is open and the settings slide in right under it. No separate preferences window: your own windows are the preview.

Drag a slider and see it right away: corners, spacing, window size, text, blur, tint. You can also hide minimized windows or other desktops, and remap both shortcuts. Got carried away? **Esc** puts everything back.

![The same two windows in three looks: clear glass with a green outline, tight black cards with a blue one, and wide frosted glass with a pink one.](images/looks.webp)

## Five Safari windows? ⌥Tab

![Three Safari windows side by side in the grid, the northern lights behind them.](images/app-windows.webp)

The same grid, but only for the app you're in.

## Clean up while you're here

![Three cards, each with the pointer on another button: Quit, Close, Minimize.](images/buttons.webp)

Found a window you forgot about last Tuesday? Close it from the grid. If it has unsaved work, the app asks first, and the window stays.

| Key | What it does |
|:--|:--|
| <kbd>⇧ Tab</kbd> or the key above Tab | step back |
| <kbd>←</kbd> <kbd>→</kbd> <kbd>↑</kbd> <kbd>↓</kbd> | move around the grid |
| <kbd>W</kbd> | close the window |
| <kbd>D</kbd> | minimize it |
| <kbd>Q</kbd> | quit the whole app (Finder only closes its window) |
| <kbd>S</kbd> | settings |
| <kbd>Esc</kbd> | close without switching |

## It lives in the menu bar

![The menu under its sign in the menu bar, three times: with the grasshopper, with the leaf, and with the hint switched off.](images/menu.webp)

Same glass, five icons to choose from. The grasshopper is the correct choice, but I won't insist.

## Install

No download yet, so it's built from source, in Terminal. You need macOS 26+, two commands and about a minute.

**1. Get Apple's command line tools**, if you don't have them:

```
xcode-select --install
```

**2. Once that's done, build and install:**

```
cd ~/Downloads &&
git clone -q https://github.com/linking2014/Glasshopper.git &&
cd Glasshopper &&
./build.sh install
```

Glasshopper lands in Applications and opens by itself. The folder in Downloads can go.

**3. Grant two permissions** in the window that appears, then click **Restart**:

- **Accessibility**, to catch the shortcuts and bring windows forward.
- **Screen Recording**, for the previews.

Screen Recording sounds worse than it is. Previews stay in memory, nothing is written to disk, and there is no network code at all. Don't take my word for it, the source is right here.

**Updating?** Delete the old Glasshopper folder in Downloads if it's still there, then repeat step 2. macOS will ask for both permissions again.

<details>
<summary>macOS asks for the permissions again after every rebuild?</summary>
<br>

The build isn't signed with a certificate. If you have one, pass it in: `SIGN="Apple Development" ./build.sh install`.
</details>

## About those bugs

Tested on exactly one Mac, with one display and no Stage Manager. Your setup is different, so you'll probably find something new. [Open an issue](../../issues) and mention your macOS version.

Good to know:

- **Password fields.** While one is focused, macOS shares the keyboard with nobody, so you get the stock ⌘Tab.
- **Another switcher.** If AltTab is running, Glasshopper leaves ⌘Tab to it and uses ⌃⌥Tab instead. If both want ⌥Tab, change it in one of them.
- **W and D on another desktop.** macOS doesn't expose a window's buttons until you've visited its desktop, so the card comes right back. Q works.
- **Always dark.** The outline follows your accent color.
- **Quit it** and ⌘Tab goes back to macOS. Nothing to clean up.

<details>
<summary>For those who read code</summary>
<br>

macOS has no public way to bring one exact window forward across desktops, or to take a picture of a covered one. Glasshopper uses undocumented calls for that, all in `app/System.swift`. A few drawing details in `app/Look.swift`, `app/Menu.swift`, `app/Panel.swift` and `app/main.swift` are undocumented too. A future macOS may break them.

To check a build without opening anything on the screen, run `build/Glasshopper.app/Contents/MacOS/Glasshopper --offscreen look`. It prints PASS or FAIL; the other modes are listed at the top of `app/Check.swift`.
</details>

## License

[MIT](LICENSE)

<p align="center"><br><sub>Made with ❤️ in Claude</sub></p>
