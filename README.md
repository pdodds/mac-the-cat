# Mac the Cat

A cat instead of the mouse pointer, on the whole Mac. It hides the normal pointer and walks, swats, rolls, stretches, meows and sleeps in
its place, over every app.

## The cat is by @bitan_builds

**The cat, its friends and all of their animation were made by [@bitan_builds](https://x.com/bitan_builds).
The original is a web page: https://cat-cursor-xi.vercel.app/. See it move there first.**

This repository is only the Mac app around it. The page states no licence for its code or artwork, so none of it is kept here: `build.sh`
downloads the page from its author's address and takes the cat out of it on your own Mac. Please ask @bitan_builds before you pass on a
built app. The [recordings](CREDITS.md) are public domain.

## Build it

You need macOS 14 or later and Apple's Command Line Tools. Xcode is not needed.

```sh
xcode-select --install        # only if you do not have the tools yet
git clone https://github.com/pdodds/mac-the-cat.git
cd mac-the-cat
./build.sh
open "build/Mac the Cat.app"
```

The first build needs the internet, to fetch the page. Later builds reuse what was taken from it, in `Resources/page`.

- **To get the page again**, delete `Resources/page` and build.
- **If the page has changed**, the build says so and carries on with the new version. If the page no longer has the parts it needs, the build stops.
- **If the page is gone**, build from a copy you saved: `./build.sh page.html`, with the page's `app.js` in the same folder.

To keep the app, move `build/Mac the Cat.app` to Applications, open it there, and turn on Open at Login in its menu.
From a terminal, this does the same:

```sh
mv "build/Mac the Cat.app" /Applications/
"/Applications/Mac the Cat.app/Contents/MacOS/MacTheCat" --open-at-login
open "/Applications/Mac the Cat.app"
```

It has been built and run on macOS 27.3 on Apple silicon with one display. Other set-ups should work but have not been tried.

## Use it

**Control-Option-Command-C** switches between the cat and the normal pointer, from anywhere.

| You | The cat |
| --- | --- |
| move | walks or runs after the pointer |
| click, right click, middle click | swats with the left paw, the right paw, both |
| drag | stretches, front paws on what you drag |
| scroll | rolls |
| shake gently, shake hard | purrs, falls over dizzy |
| change the volume | meows |
| leave the mouse alone | sits, then sleeps |
| type, or leave the mouse alone in full screen | hides until you move the mouse |

A small dot marks the exact point of a click. It turns amber over a link, and becomes the text bar or the resize arrows when an app asks for them.

The menu is under the cat in the menu bar. If you cannot see it there, open the app again and the menu appears at the pointer. It has the
animal (two cats, three dogs, a hamster, a rabbit), the size, a few tricks to try, and sounds, which are off at first.

The app asks for no permissions and goes online for nothing. It sees when a key was last pressed, never which one.

**To remove it:** turn off Open at Login, choose Quit, and delete the app. `defaults delete local.mac-the-cat` clears its settings.

## How it works

- `Tools/extract.py` takes the page's animation code, recordings and icon out of the downloaded page, unchanged, into `Resources/page`.
- `CatEngine.swift` runs that code in JavaScriptCore. `Resources/host.js` stands in for the web canvas and writes down each drawing call; `Canvas.swift` replays them with Core Graphics.
- `Overlay.swift` shows the picture in a see-through window per screen that lets clicks through.
- `SystemCursor.swift` hides the normal pointer. macOS only allows that for the app in front, unless a private setting is on (`SetsCursorInBackground`). A future macOS could drop it, and the app could not go in the App Store. The pointer comes back when the app quits, crashes or hangs.
- `Sounds.swift` and `Volume.swift` play the recordings by the page's rules and watch the Mac's volume.
- `Pet.swift` ties these together, once per frame.

To see what it costs, run `"build/Mac the Cat.app/Contents/MacOS/MacTheCat" --rehearse`. The cat follows a made-up mouse for 16 seconds, then
the frame rate and processor time of each movement are printed. On an M4 Max it took 25 to 45% of one core while moving and 8 to 15% asleep.

## Licence

The files in this repository are under the [MIT licence](LICENSE). It does not cover the cat: the code, artwork and icon that `build.sh`
takes from the page belong to [@bitan_builds](https://x.com/bitan_builds), and so do the parts of a built app that come from them.
