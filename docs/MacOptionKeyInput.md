# macOS: Option-composed characters in the query editor

## Problem

On macOS the query editor drops characters that the keyboard layout composes with the Option key. On the
Turkish Q layout these are `{ [ ]` (Option+7/8/9), `#` and `$` (Option+3/4) and others. The Windows build
is not affected.

## Cause

1. `MainShortcuts.qml` registers "jump to tab N" as `Ctrl+N` **and** `Alt+N` on macOS. Qt maps the macOS
   Option key to `Qt::AltModifier`, so Option+7 matches `Alt+7`. Qt's shortcut map matches on the
   unmodified key, so the shortcut fires and switches the tab instead of the character being typed.
2. `ScintillaQuickItem` never answers `QEvent::ShortcutOverride`. Qt sends that event to the focus item
   before it runs a shortcut. An editor accepts it for keys that produce text (`QLineEdit` and
   `QTextEdit` do), and without that every application shortcut wins over typing.
3. On Windows, Turkish/German layouts compose characters with AltGr, which Qt reports as Ctrl+Alt. That
   never matches `Alt+N`, so the bug does not appear there.

## Change

1. `QtUtils::isMacTypedCharacter(text, modifiers)`: true when the key press produces printable text and
   neither Command (`Qt::ControlModifier`) nor Control (`Qt::MetaModifier`) is held. Option and Shift do
   not count, because on macOS they choose the character.
2. `ScintillaQuickItem::event()`: on macOS, for an editable editor, accept `ShortcutOverride` when that
   helper says the key is typing. The key then arrives as a normal `KeyPress` and `keyPressEvent`
   inserts it. The editor's own Option+Shift+F format binding is skipped on macOS when the key produces
   text; Cmd+Shift+I still formats.
3. `MainShortcuts.qml`: drop the `Alt+N` variant on macOS (Cmd+1…9 stays, and the shortcuts dialog
   already shows Cmd). This also fixes text fields outside the editor (find bar, filters), whose
   `TextInput` does not claim Option combinations.

Windows, Linux, Android, iOS and WebAssembly behaviour is unchanged (the new code is `Q_OS_MACOS` only;
the helper itself is platform-neutral and unit-tested).

## Threats and edge cases

- **Command shortcuts must keep working**: Cmd+S, Cmd+1…9 and so on carry `Qt::ControlModifier`, which
  the helper rejects, so they are never claimed by the editor.
- **Control key on a Mac** (`Qt::MetaModifier`, e.g. Ctrl+Space for autocomplete): rejected by the
  helper, so it is unchanged.
- **Read-only editor** (result views): not claimed, so shortcuts behave as before.
- **Non-printable keys** (arrows, Esc, Tab, Return, F-keys): `text` is empty or a control character, so
  they are not claimed. Esc/Tab/Return still reach the autocomplete overlay.
- **Dead keys / IME composition**: these arrive as `QInputMethodEvent`, not `ShortcutOverride`; unchanged.
- **Option+Shift+1/2/3/O** (view-mode and orientation shortcuts): while the editor has focus on macOS
  they now type their character; F2/F3/F4/F10 still switch the view.
- No security surface: no network, file, credential or permission path is touched.

## Verification

- Unit test `QtUtilsMacTypedCharacter` in `rago_unit_tests`.
- Manual (macOS, Turkish Q layout): in the query editor type Option+7/8/9/0 and Option+3/4 → `{ [ ] } # $`;
  Cmd+1…9 still switches tabs; Cmd+Shift+I still formats; Ctrl+Space still opens autocomplete.
