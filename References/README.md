# UI source references

These are read-only design references. Auto Walker ships as [one client script](../AutoWalker.lua). It loads nothing from this directory. The test commands target [the walker suite](../tests/AutoWalker.spec.lua) explicitly. Keep this directory outside Studio, build inputs and test discovery. Leave upstream workflows nested under each snapshot. Some examples fetch and run remote code or contact outside services. We inspected source as text and did not run any upstream scripts.

## Provenance

| Upstream and branch | Imported commit | Upstream tree | License and verification |
| --- | --- | --- | --- |
| [Footagesus/WindUI](https://github.com/Footagesus/WindUI), `main` | [d2c9bac5f96f997418d680d19cb759892542e492](https://github.com/Footagesus/WindUI/tree/d2c9bac5f96f997418d680d19cb759892542e492) | `1df5a3b76a5ff48a12e2266716e4a6ccc8e82514` | [MIT, © 2026 Footages](WindUI/LICENSE). All 101 tracked files match. One external submodule reference is recorded below. |
| [SiriusSoftwareLtd/Sirius](https://github.com/SiriusSoftwareLtd/Sirius), `request` | [95e58d451424674c6d013064a8b774cbcc8e1288](https://github.com/SiriusSoftwareLtd/Sirius/tree/95e58d451424674c6d013064a8b774cbcc8e1288) | `d5f1f237fd935bb9252d967db323fbab5afd7198` | [MIT, © 2024 Sirius](Sirius/LICENSE). All six tracked files match, including [source.lua](Sirius/source.lua). |

**WindUI assets.** [The upstream submodule entry](WindUI/.gitmodules) points to [Footagesus/Icons at 46d30c19ba7bc601d6ec794a48dc3a89568b1eec](https://github.com/Footagesus/Icons/tree/46d30c19ba7bc601d6ec794a48dc3a89568b1eec). Git records this as a pointer at `src/Icons` with mode `160000`. We retained the declaration and documented the pointer here without installing a nested repository. The icon project has an [MIT license for its code](https://github.com/Footagesus/Icons/blob/46d30c19ba7bc601d6ec794a48dc3a89568b1eec/LICENSE) and [credits six separate icon sets](https://github.com/Footagesus/Icons/blob/46d30c19ba7bc601d6ec794a48dc3a89568b1eec/README.md#available-icons-credits), including SF Symbols. The rights to those images must be checked separately. No external icon packs or Sirius CDN assets were imported. The tracked WindUI documentation artwork stays with the source snapshot and its [credits](WindUI/README.md#credits).

**Sirius revision choice.** The imported [source header](Sirius/source.lua#L1-L8) identifies the same 2024 holder as the MIT grant. Both notices, including “All Rights Reserved,” are intact. The [next source revision](https://github.com/SiriusSoftwareLtd/Sirius/blob/2105096a7c7647ff0fa606d0e7e191f7a449374d/source.lua#L1-L8) names a different holder. The reviewed [request tip 846931077a9b15df117a4f93b411ed5b023dae1d](https://github.com/SiriusSoftwareLtd/Sirius/blob/846931077a9b15df117a4f93b411ed5b023dae1d/source.lua#L1-L8) still names Corridon Capital © 2026 while the [license](https://github.com/SiriusSoftwareLtd/Sirius/blob/846931077a9b15df117a4f93b411ed5b023dae1d/LICENSE) names Sirius © 2024. [Upstream's audit](https://github.com/SiriusSoftwareLtd/Sirius/blob/846931077a9b15df117a4f93b411ed5b023dae1d/AUDIT.md#L236-L238) flags the inconsistency. Newer changes remain linked for review. Confirm the redistribution terms with upstream before advancing this pin.

## What informed the controls

| Source inspected | Decision in Auto Walker |
| --- | --- |
| [WindUI tab selection](WindUI/src/components/window/Tab.lua#L584-L642), [group sizing](WindUI/src/elements/Group.lua) and [toggle state](WindUI/src/components/ui/Toggle.lua#L186-L245) | Four equal-width tabs use a label, line icon and active underline. Related choices sit together. The switch knob and row color both show state. Page transitions are short and respect Reduced motion. |
| [WindUI icon lookup](WindUI/src/modules/Icons.lua), [Sirius icon loading](Sirius/source.lua#L1058) and [Rayfield Gen2 icons](https://github.com/SiriusSoftwareLtd/docs/blob/ecf92e1d7e9042d2ab8d1d94875e3e9d9f693252/rayfield-gen2/icons.mdx) | We drew simple symbols locally with UI primitives. Every tab has a text label, and the player list works if the avatar thumbnail is unavailable. |
| [Sirius smartBar](Sirius/source.lua#L2922-L2979), [timed notifications](Sirius/source.lua#L1239-L1293) and [cooldowns](Sirius/source.lua#L4618-L4645) | A compact action row adapts to walking, recording and retrying. Stop stays in the header when folded. Repeated failures update one status line and countdown. Retry now bypasses the delay. |
| [Windui Example.lua](https://github.com/zryr/Libraries/blob/137c8d723ce476d8720e85e6d2d0d87cc671c5c0/Windui%20Example.lua#L346-L446) and [Rayfield Gen2 tabs and groups](https://github.com/SiriusSoftwareLtd/docs/blob/ecf92e1d7e9042d2ab8d1d94875e3e9d9f693252/rayfield-gen2/tabs.mdx) | A top strip leaves room for settings on narrow screens. Motion shows style and strength together. Advanced movement explains drift, detours and arrival behavior. |

The [ScreenGui inset rules](https://create.roblox.com/docs/reference/engine/classes/ScreenGui#ScreenInsets) informed panel placement. [Activated](https://create.roblox.com/docs/reference/engine/classes/GuiButton#Activated) handles touch and mouse release. [Keyboard focus](https://create.roblox.com/docs/reference/engine/classes/UserInputService#GetFocusedTextBox) prevents typing from cancelling travel. [Hit testing](https://create.roblox.com/docs/reference/engine/classes/BasePlayerGui#GetGuiObjectsAtPosition) distinguishes scrolling inside the panel from movement under the full-screen route overlay. [CanvasPosition](https://create.roblox.com/docs/reference/engine/classes/ScrollingFrame#CanvasPosition) resets on navigation and stays put for edits on the same page.

## Refresh and verify

1. In a separate working directory, clone the two upstream branches without submodules or a checkout. Review candidate commits with `git show` and `git ls-tree -r`. Check licenses, credits, external assets, submodules and any new executable files before updating the table.
2. Export each reviewed revision into its own empty staging directory using `git -C <clone> archive <sha> | tar -x -C <empty-directory>`. Compare the result with its existing snapshot. Replace only the corresponding snapshot, including dotfiles and deletions. Keep license notices, executable bits and original line endings. Stage the reviewed files with `git add -f -A -- References/WindUI References/Sirius`.
3. From the Heavenly repository root, run this check against the staged files. Supply the two clean clone paths. It compares every relative path, mode and blob ID, allowing only the exact documented pointer. Any mismatch needs review. Commit the snapshots separately.

```sh
python3 - /path/to/WindUI /path/to/Sirius <<'PY'
import subprocess
import sys

def tree(repo, rev):
    records = subprocess.check_output(["git", "-C", repo, "ls-tree", "-rz", rev])
    return set(records.split(b"\0")) - {b""}

index = subprocess.check_output(["git", "write-tree"], text=True).strip()
for name, clone, rev in [
    ("WindUI", sys.argv[1], "d2c9bac5f96f997418d680d19cb759892542e492"),
    ("Sirius", sys.argv[2], "95e58d451424674c6d013064a8b774cbcc8e1288"),
]:
    expected = tree(clone, rev)
    if name == "WindUI":
        expected.remove(b"160000 commit 46d30c19ba7bc601d6ec794a48dc3a89568b1eec\tsrc/Icons")
    actual = tree(".", index + ":References/" + name)
    if expected != actual:
        raise SystemExit((name, expected ^ actual))
    print(name, len(actual), "files verified")
PY
```
