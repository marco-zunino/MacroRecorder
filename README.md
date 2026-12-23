# MacroRecorder

**MacroRecorder** is a package for [Hammerspoon](https://www.hammerspoon.org/) written in Lua. It provides a system-wide keyboard macro recorder for macOS, with keyboard-controlled recording and playback, ten numbered registers, and persistent storage.

Unlike application-specific macro recorders, MacroRecorder operates at the keyboard-event level, allowing you to automate repetitive sequences of keystrokes in different macOS applications without having to write individual Lua scripts for each task.

## Features

- Record and replay keyboard press and release events, with their modifier flags.
- Store and recall macros in ten numbered registers (0–9).
- Play a register directly without replacing the current macro.
- Compose macros by replaying the previous macro or a register while recording.
- Save and restore the current macro, previous macro and all ten registers as JSON files.
- Display recording, playback and other status information in the macOS menu bar.
- Customize keyboard shortcuts, storage location and recording size limits.
- Optionally integrate custom virtual modifiers backed by Lua actions.
- Validate stored macros and quarantine malformed macro files.

## Installation

1. Install and configure [Hammerspoon](https://www.hammerspoon.org/) on macOS, with the permissions needed to capture and simulate keyboard events.
2. Download MacroRecorder from the [latest release](https://github.com/marco-zunino/MacroRecorder/releases/latest).
3. Copy `MacroRecorder.lua` to `~/.hammerspoon/`.
4. Add the following to your Hammerspoon configuration (`~/.hammerspoon/init.lua`):

   ```lua
   local macroRecorder = require("MacroRecorder")
   macroRecorder:setup()
   ```

5. Reload your Hammerspoon configuration.

No additional Lua packages are required.

## Default keyboard shortcuts

All default shortcuts use F20 with different combinations of modifier keys.

| Shortcut | Action |
| --- | --- |
| ⌘ F20 | Start or stop recording |
| F20 | Play the current macro |
| ⌥ ⇧ F20 | Copy the current macro to a register |
| ⌘ ⇧ F20 | Recall a register as the current macro |
| ⇧ F20 | Play a register directly |
| ⌃ F20 | Stop recording and clear all macros and registers from memory |
| ⌥ F20 | Save all macros and registers to disk |
| ⌘ ⌥ F20 | Load saved macros and registers |

For actions involving a register, press the shortcut followed by a digit from 0 to 9, either on the main keyboard or the numeric keypad. Register selection expires after five seconds.

## Usage

### Recording and playing a macro

1. Press **⌘ F20** to begin recording. A recording indicator appears in the menu bar.
2. Perform the keyboard actions you want to record.
3. Press **⌘ F20** again to stop recording.
4. Press **F20** to replay the macro in the currently active application.

Starting a new recording preserves the formerly current macro as the previous macro.

### Using registers

Registers allow you to keep several macros available at the same time.

- To store the current macro in register 3, press **⌥ ⇧ F20**, then **3**.
- To recall register 3 as the current macro, press **⌘ ⇧ F20**, then **3**.
- To play register 3 without replacing the current macro, press **⇧ F20**, then **3**.

Copying a macro to or recalling a macro from a register stops any active recording. Direct playback of a register does not.

### Composing macros

While recording, pressing **F20** replays the previous macro and appends its events to the new recording.

Similarly, playing a register with **⇧ F20** followed by its number inserts the register's events into the current recording. This makes it possible to build more elaborate macros from previously recorded sequences.

### Saving and restoring macros

Press **⌥ F20** to save the complete macro state. By default, MacroRecorder uses the directory

```text
~/.hammerspoon/Macros/
```

The following files are stored there:

- `events.json`: the current macro.
- `previous.json`: the previous macro.
- `register0.json` through `register9.json`: the ten registers.

Press **⌘ ⌥ F20** to restore the saved state. Recording is stopped when loading from an existing macro directory.

Macros are not automatically saved or loaded. The Clear shortcut clears only the in-memory state; it does not delete the saved JSON files. Saving after clearing replaces the saved state with empty macros.

Each file is validated before use. Invalid or oversized files are moved aside with a timestamped `.corrupt-…` suffix when possible, rather than replayed. Each save uses a temporary file before replacing the corresponding JSON file.

## Configuration

Customize the settings in `init.lua` **before** calling `setup()`.

For example, to use F19 instead of F20 for all recorder shortcuts and to store macros in a different directory:

```lua
local macroRecorder = require("MacroRecorder")

for _, binding in pairs(macroRecorder.keyBindings) do
    binding.key = "f19"
end

macroRecorder.dir = os.getenv("HOME") .. "/.hammerspoon/MyMacros"

macroRecorder:setup()
```

Individual shortcuts can also be modified:

```lua
macroRecorder.keyBindings.Record = {
    modifiers = {"cmd", "alt"},
    key = "f19"
}
```

The available action names are `Record`, `Play`, `SelectToRegister`, `SelectToMacro`, `SelectAndPlay`, `Clear`, `Save` and `Load`.

The default size limits are:

| Setting | Default |
| --- | --- |
| `maxEvents` | 100,000 keyboard events per macro |
| `maxFileSize` | 32 MiB per JSON file |

Use an absolute path for a custom storage directory and ensure that its parent directory exists. Calling `setup()` again resets the in-memory macro state and replaces the previously registered hotkeys.

To load saved macros automatically on Hammerspoon startup, explicitly call:

```lua
macroRecorder:setup()
macroRecorder:LoadState()
```

### Custom virtual modifiers (since version 1.1.0)

Hammerspoon configurations sometimes implement additional modifiers by using a normal key (such as F18 or F19) to enter a modal hotkey state. Simply posting those key events during playback may not reproduce the original modal actions.

MacroRecorder can optionally handle such modifiers directly. Configure `customModifiers` before using the recorder. Each entry maps a trigger key name or numeric key code to a resolver function:

```lua
macroRecorder.customModifiers = {
    f18 = function(flags, keyCode)
        return myMode:findBinding(flags, keyCode)
    end
}
```

This example assumes that your own modal module exposes a `findBinding` method. Neither that module nor its binding API is part of MacroRecorder.

The resolver receives the recorded modifier flags (a table such as `{shift = true}`) and the numeric key code of a subsequent key. It should return the function associated with that exact key combination, or `nil` if no action is bound.

For instance, an inline resolver could distinguish F18+E from F18+Shift+E:

```lua
local function plainAction()
    hs.alert.show("F18 + E")
end

local function shiftedAction()
    hs.alert.show("F18 + Shift + E")
end

macroRecorder.customModifiers = {
    f18 = function(flags, keyCode)
        if keyCode ~= hs.keycodes.map.e
            or flags.cmd or flags.ctrl or flags.alt then
            return nil
        end

        return flags.shift and shiftedAction or plainAction
    end
}
```

In this example, the corresponding live modal hotkeys must already be configured to call the same actions. MacroRecorder does not install those hotkeys itself.

During playback, configured trigger keys update an internal virtual modifier state rather than being posted to macOS. A resolved action is called once on the associated key press; the corresponding key release and key-down auto-repeats while the key is held are not posted. Unbound keys are replayed normally. When multiple virtual modifiers are held, the most recently pressed modifier with a matching binding takes precedence. The internal state is reset for each playback.

The default `customModifiers` table is empty, so no additional configuration is needed for ordinary keyboard macros. Custom modifier keys must not overlap with the recorder's own shortcut keys.

If your modal actions generate further keystrokes, you can optionally enable:

```lua
macroRecorder.ignoreOwnEvents = true
```

This setting excludes keyboard events whose reported source process is Hammerspoon itself, helping avoid recording both the original shortcut and its generated keystrokes. It is disabled by default; enabling it can also exclude output from other Hammerspoon automations.

The JSON storage format remains unchanged: virtual modifier presses and releases are stored as ordinary key events. A macro using virtual modifiers depends on the corresponding bindings being available at playback time.

## Limitations and privacy

- MacroRecorder records keyboard events, not mouse movements, mouse clicks or delays between keystrokes. Playback posts ordinary events and executes configured virtual-modifier actions in sequence without reproducing their original timing. Actions that launch applications or otherwise change the system state asynchronously may require additional coordination.
- The recorded events contain key codes and modifier flags rather than literal text. Changing the keyboard layout or active application can therefore change the result of playback.
- Keys assigned to recorder shortcuts are excluded from recording, regardless of their modifier combination.
- Playback acts on the current system and application state. Review the intended destination before replaying a macro.
- Recording is system-wide. Avoid recording passwords, confidential text or other sensitive keyboard input. Saved macros are ordinary, unencrypted JSON files; do not share or commit personal macro recordings. Only load and play macros from trusted sources.

## License

MacroRecorder is distributed under the [MIT License](LICENSE).

## Author

Marco Zunino
