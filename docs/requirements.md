# Requirements

[Back to the README](../readme.md)

## Zen Browser

**Zen 1.16b or newer** (Firefox 143 or newer) on Linux or macOS. **Every** look setting and behaviour
question works on **Zen 1.24.3b or newer**, except the top sites question
(`browser.urlbar.suggest.topsites`), which needs **Zen 1.25.1b or newer**, and the two Little Zen
look settings (hiding its close button and its container label), which need **Zen 1.25b or newer**,
the first version with Little Zen.

On older versions some of Zen's buttons and preferences do not exist yet, or Zen locks them, so the
settings for them do nothing; everything else works:

| Zen version | Look settings | Behaviour preferences with no effect (they do not exist yet, or Zen locks them) |
|---|---|---|
| 1.15.5b and older | **Not supported**: before Firefox 143 the URL bar's background element has another name | - |
| 1.16b | All except hiding the site data, split view and copy URL buttons (Zen does not have them yet) | `zen.urlbar.open-on-startup`, `zen.urlbar.show-pip-button`, `zen.urlbar.show-contextual-id`, `zen.urlbar.single-toolbar-show-copy-url`, `browser.urlbar.closeOnWindowBlur`, `browser.urlbar.trimWww`, `browser.urlbar.share-button.enabled`, `browser.urlbar.shortcuts.workspaces`, `zen.theme.acrylic-urlbar`, `zen.urlbar.show-pinned`, `zen.urlbar.show-sponsored`, `zen.urlbar.single-toolbar-show-zoom-button`, `browser.urlbar.unifiedSearchButton.historyInSearchMode`, `browser.urlbar.suggest.topsites` |
| 1.17b | All except hiding the split view button | The same as 1.16b, except `zen.urlbar.show-contextual-id`, which works |
| 1.18b, 1.19.9b, 1.21b | All | `browser.urlbar.suggest.topsites`, `zen.urlbar.single-toolbar-show-zoom-button`, `browser.urlbar.unifiedSearchButton.historyInSearchMode` (added in 1.21.15b); in 1.19.9b also `browser.urlbar.trimWww`, `browser.urlbar.share-button.enabled`, `browser.urlbar.shortcuts.workspaces`, `zen.theme.acrylic-urlbar`, `zen.urlbar.show-pinned`, `zen.urlbar.show-sponsored` |
| 1.22b, 1.23b | All | `browser.urlbar.suggest.topsites`, `zen.theme.acrylic-urlbar` (added in 1.23.1b), `zen.urlbar.show-pinned` and `zen.urlbar.show-sponsored` (added in 1.23.3b), `zen.urlbar.single-toolbar-show-zoom-button` (added in 1.24.3b) |
| 1.23.3b, 1.23.4b, 1.24b, 1.24.1b, 1.24.2b | All | `browser.urlbar.suggest.topsites`, `zen.urlbar.single-toolbar-show-zoom-button` |
| 1.24.3b, 1.25b | All | `browser.urlbar.suggest.topsites` (Zen locks it on until 1.25.1b) |
| 1.25.1b, 1.26b | All | None |

A version between two rows works at least as well as the row above it: Zen and Firefox only added
these buttons and preferences over time, never removed them. A locked preference keeps the value you
save: it takes effect once you update to a Zen that no longer locks it.

<details>
<summary>How this was checked</summary>

On the Linux builds of Zen 1.15.5b, 1.16b, 1.17b, 1.18b, 1.19.9b, 1.21b, 1.22b, 1.23b and 1.23.4b,
`install.sh` was run on a fresh profile, Zen was started (it applied the mod by itself), and every
look setting was set and read back from the real URL bar; the blur was also checked on screen.

Which preferences exist was read from the 1.16b, 1.17b, 1.19.9b, 1.22b, 1.23b and 1.23.4b builds. The
versions that added `zen.theme.acrylic-urlbar`, `zen.urlbar.show-pinned` and
`zen.urlbar.show-sponsored` come from Zen's source code.

On 1.24b, 1.24.1b and 1.24.2b, `install.sh` was run the same way, and every look setting was set and
checked automatically in the real URL bar: open in place, floating and at rest. Each behaviour
preference's existence, type and default were read from the running Zen, and Zen's code was checked to
still use it. `configure.sh`, `update.sh` and `uninstall.sh` were run against 1.24.1b, and
`configure.sh` against 1.24.2b, with the results read back from Zen.

Zen 1.24.3b stopped rebuilding its mod stylesheet at startup, so the scripts now build it themselves
(see [How it works](how-it-works.md)). With that change, `install.sh` was run on fresh profiles of
1.16b, 1.23.4b, 1.24.2b and 1.24.3b, and the mod was applied as soon as Zen started. On 1.23.4b,
1.24.2b and 1.24.3b every look setting was then checked again; on 1.24.3b every behaviour preference
too, and `update.sh` and `uninstall.sh` were run. The stylesheet the scripts write was compared with
the one Zen writes itself, with other mods installed (one of them turned off): they match except for
the time stamp.

On 1.25b, `install.sh` was run on a fresh profile, the mod was applied as soon as Zen started, and
the stylesheet the scripts write matched Zen's own except for the time stamp. Every look setting was
set and checked in the real URL bar (again on 1.24.3b too), and the blur on screen. Each behaviour
preference's type and default were read from the running Zen, and the code that uses each one was
compared with 1.24.3b; where it changed, the preference was tried in the running Zen or the new code
was compared line by line with the old. `update.sh`, `configure.sh` and `uninstall.sh` were run
against it, and Little Zen's URL-bar-only window was checked with and without the mod. Which version
added `browser.urlbar.unifiedSearchButton.historyInSearchMode` was read from the builds of 1.16b to
1.24b (it arrived with Firefox 154 in 1.21.15b), and the preference was tried in the running 1.22b,
1.24.3b and 1.25b.

On 1.25.1b, the built files were compared with 1.25b: Zen's mod system did not change, and none of
its URL bar changes affect the selectors the mod uses. `install.sh` was run on a fresh profile and the
mod was applied as soon as Zen started. Every look setting was set and checked in the real URL bar,
and the blur on screen. Each behaviour preference's type and default were read from the running Zen
(all unchanged). Little Zen's URL-bar-only window was checked again, and so was the window that now
replaces it when you open a page from it. `update.sh`, `configure.sh` and `uninstall.sh` were run
against it, and a profile the mod was installed on with 1.25b kept the mod when opened in 1.25.1b.

Zen locked `browser.urlbar.suggest.topsites` on (checked in the 1.16b and 1.25b builds and in Zen's
source of the versions between) until 1.25.1b, which removed the lock. On the running 1.25.1b it was
turned off and on with the mod installed: the empty URL bar's top sites disappeared and came back at
once. On the running 1.25b a value set while locked was saved but ignored, and the same profile
opened with 1.25.1b then used it.

On 1.26b (Firefox 162), the built files were compared with 1.25.1b: Zen's mod system and its mod
settings page did not change, and every element the mod styles is still there. Three Zen changes
needed the mod to adapt, each reproduced and then checked fixed on the running Zen: the URL bar opened
from a split-view pane's toolbar is placed by Zen over that toolbar, and the floating width and
distance-from-top settings moved it away; Zen's blur now puts an opaque box under the open URL bar,
which showed through the see-through panel on see-through windows; and that box kept 15px corners
whatever the panel's corner radius. `install.sh` was run on a fresh profile and the mod was applied as
soon as Zen started; the stylesheet the scripts write matched Zen's own except for the time stamp.
Every look setting was set and checked in the real URL bar, and the blur on screen. Each behaviour
preference's type and default were read from the running Zen (all unchanged). A profile the mod was
installed on with 1.25b kept the mod when opened in 1.26b, and `update.sh`, `configure.sh` and
`uninstall.sh` were run against it. Every look setting was also set and checked in Little Zen's
page window, and every one that can apply in its URL-bar-only window there too (that bar never rests,
and Zen hides the container label while it is open), including the two Little Zen settings.

</details>

> [!CAUTION]
> Zen versions newer than 1.26b were not available to test. Zen changes its URL bar now and then,
> so a future version may need an update of this mod.

## Tools used by the scripts

Nothing to install on macOS or on a normal Linux desktop: everything below comes with the system.
No jq, Python, Node or root access is needed, and nothing is installed system-wide. The mod itself
needs nothing: Zen loads it with its own mod system.

| Tool | Linux package | Used for |
|---|---|---|
| `bash` 3.2 or newer (macOS's built-in bash works) | `bash` | Running the scripts |
| `curl` | `curl` | Downloading the project (only when run with `curl ... \| bash`) |
| `tar` and `gzip` | `tar`, `gzip` | Unpacking that download |
| `awk` (any: gawk, mawk, busybox or BSD awk) | `gawk` or `mawk` | Reading `profiles.ini`, `zen-themes.json` and `prefs.js` |
| `sed`, `grep` | `sed`, `grep` | Small text edits and checks |
| `cat`, `cp`, `mv`, `rm`, `mkdir`, `mktemp`, `chmod`, `ls`, `tr`, `dirname`, `readlink`, `uname` | `coreutils` | File handling |
| `pgrep` (or `ps`) | `procps` / `procps-ng` | Telling whether Zen is running |
| `lsof` (macOS only, built in) | - | Telling whether Zen is running on macOS |

On Windows, [install by hand](install.md#install-by-hand-windows).
