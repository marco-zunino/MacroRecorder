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

## Limitations and privacy

- MacroRecorder records keyboard events, not mouse movements, mouse clicks or delays between keystrokes. Playback posts the events in sequence without reproducing their original timing.
- The recorded events contain key codes and modifier flags rather than literal text. Changing the keyboard layout or active application can therefore change the result of playback.
- Keys assigned to recorder shortcuts are excluded from recording, regardless of their modifier combination.
- Playback acts on the current system and application state. Review the intended destination before replaying a macro.
- Recording is system-wide. Avoid recording passwords, confidential text or other sensitive keyboard input. Saved macros are ordinary, unencrypted JSON files; do not share or commit personal macro recordings. Only load and play macros from trusted sources.

## License

MacroRecorder is distributed under the [MIT License](LICENSE).

## Author

Marco Zunino
