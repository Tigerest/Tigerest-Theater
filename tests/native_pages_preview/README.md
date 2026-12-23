# native_pages_preview

Shows the native pages (`src/ui/native`) without the client, a server or an account: what the web page
would say comes from a folder of samples. It is built with the tests and never shipped.

    native_pages_preview --samples tests/fixtures/native-pages/home            a window, on the last screen
    native_pages_preview --samples … --shot home.png --after 1500              a picture, no window
    native_pages_preview --samples … --script steps.json --shots shots/        steps, no window
    native_pages_preview --samples … --script steps.json --window --bench      steps with times, in a window
    native_pages_preview --page kit                                            every part in every state

The `.qml` files are read from the sources, so a change needs no build, only another
start (`--packed`: the ones built in). On Windows the program needs Qt's `bin` in the `PATH`.

| Option | |
|---|---|
| `--page stage｜kit｜file.qml` | the stage (default), the kit page, or a file read as if it lay beside `NativeStage.qml` |
| `--qml-dir folder` | another copy of `src/ui/native` |
| `--size WxH` `--scale n` `--zoom n` | the window; device pixels to a pixel; the page's own zoom. 4K: `--size 1920x1080 --scale 2`, on a Retina Mac too |
| `--motion full｜calm｜off` | |
| `--set name=value` | a property of the page (`--page kit --set part=wall`) |
| `--latency ms` | until a call is answered |
| `--works` | any warning is a failure (exit code 1) |
| `--bench` `--slow ms` | times of the parts marked in the script; names what kept the interface's thread longer |
| `--api d3d11｜gl｜vulkan｜metal｜software｜null` | `null` draws nothing: for tests on machines without graphics |
| `--window` `--screen n` `--hz n` | |

Times without `--window` say little about the graphics; measure in a window at 4K. The work of the
samples and of the pictures made up here is not counted.

## Samples

`start.json` is what the page says at the start: `[["home.top", {…}], ["home.rows", {…}, 300]]` (the third: ms
after the one before) or `[{"topic": …, "data": …, "delay": …}]`. Session, bar, prefs and a view have
defaults. `answers.js` is optional:

    function start() {}                       // after start.json
    function answer(method, args) {           // what is returned is the result; {error: {code: …}} fails
        send("wall.view", view, 40);          // topic, data, ms
        return {messages: [{topic: "home.top", data: top, after: 200, key: "top"}]};     // the same; key: replaces one that waits
    }
    load("other.js"); load("data.json", true); setTimeout(…);

or `answers.json`: `{"method": result, "method value": result}` (the value of id, key, value, open or to).

Pictures: `sample:poster/<any name>/x` (also `backdrop` `still` `logo`, and `Primary` `Backdrop` `Thumb` `Logo`)
is a made-up picture, the same for the same name; a poster carries the name as its title. `file:` and
`data:` work too. Private pictures stay out of the repository.

## Steps

One object each; `ms` is how long it takes. A place is `[x, y]`, the `objectName` of an item (its middle) or
`[objectName, x, y]`, so far from there.

| Step | |
|---|---|
| `{"wait": 300}` | |
| `{"click": place, "button": "right｜back"}` `{"move": place, "ms": 400}` `{"press": place}` `{"release": 1}` | |
| `{"doubled": 2500}` | so many ms may lie between the two halves of a double click (400): for steps in which a page is made between them |
| `{"fingers": [place, place], "ms": 200}` `{"fingers": []}` | where the fingers on a touch screen are now: one more goes down, one that is missing goes up. A pinch zooms (`Pinch.qml`, as in the client) |
| `{"wheel": 5, "at": place, "ms": 70}` | notches, down is positive; `"part": 40`: of the 120 of a notch, for each, as fine wheels tell and on Windows a touchpad; `"sideways": true`, `"shift": true`; a touchpad: `"phase": "begin｜update｜end｜momentum", "points": 30, "slant": 2` (points, and points the other way); `"fine": true` with `points`: a wheel a program makes smooth, on a Mac |
| `{"key": "Ctrl+F", "times": 2}` `{"type": "text"}` | Qt's names: `Return` `PgDown` `Escape` `Menu`. An unknown one is a failure, and so is a step with a word that is not in this table |
| `{"send": ["topic", data]}` | the web page says something |
| `{"until": "expression", "is": value, "in": "objectName"}` | waits for it, 5 s at most (`ms`); without `in` in the root item |
| `{"eval": "expression", "is": value}` | at once; without `is` it is printed |
| `{"shot": "name"}` | a picture in `--shots` |
| `{"film": "name", "count": 12, "ms": 600}` | pictures of what the next steps do, saved at the end |
| `{"size": [w, h]}` | after it a `wait`: items in rows get their places with the next frame |
| `{"cursor": "hand"}` | what the pointer looks like: `arrow` `hand` `text` |
| `{"still": 0, "ms": 1000}` | at most so many frames are drawn in that time |
| `{"mark": "scroll"}` … `{"mark": ""}` | a part for `--bench` |

`kit.json` and `stage.json` are run by CTest (`test_native_pages_kit`, `test_native_pages_stage`).
A page's own steps can be added to `CMakeLists.txt` in the same way.
`work.json` (pointer), `work-keys.json` (keyboard, host actions, a film) and the other `work-*.json` (hurry, slow and failing answers, menus, resizing) drive the work page and the episode page.
An episode or a film says when it would end, which is one frame a minute: the last step of `work-keys.json` ends on a film and allows it.

## The parts, in short

`Theme` (colours, sizes, curves, `Theme.time(ms, kind)` for every duration), `Ui` (`call` `openItem` `say`
`menu`), `Topic { name; value; onSaid }`; the rest is described at the head of each file in `src/ui/native/kit`, and
what a page is at the head of `NativeStage.qml`. C++ types (`import Tigerest.Native`): `Picture`,
`FlowRepeater`, `PosterField`, `WallData`, `Icon`, `Kit`. A changed shader has to be baked again:
`tools/bake_shaders.py` (needs `qsb`), which `test_native_kit` checks.
