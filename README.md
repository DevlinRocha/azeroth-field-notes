# Azeroth Field Notes

A small Markdown notebook for **World of Warcraft: Forever 1.60.1** (interface 16001). The game supplies the window frame, scroll bars, search box, and buttons. WoW SavedVariables store notes and folders on the current installation.

## Install

1. Exit World of Warcraft: Forever.
2. Extract the ZIP into the game's `_forever_\Interface\AddOns\` folder. Check that the resulting path ends in `AddOns\AzerothFieldNotes\AzerothFieldNotes.toc`.
3. Start Forever and type **/fn** in chat. **/fieldnotes** and **/afn** also open the notebook.

**Ctrl+N** is assigned the first time Azeroth Field Notes sees a keybinding set where the key is free and the notebook has no binding. Change or clear the shortcut in the notebook’s **Settings**, **Options → AddOns → Azeroth Field Notes**, or **Options → Keybindings → Azeroth Field Notes**. All three use WoW’s active keybinding set.

## Use

- New installations start with **Elwynn Field Journal**, an editable note that shows what Markdown can do.
- **Account** is shared across your characters. **Character** is for the character you're playing. Each section has a default **Notes** folder for notes outside your custom folders.
- Once a section has a custom folder, **All Account Notes** or **All Character Notes** shows all notes in that section.
- Click **+** beside either heading to create a folder there. Click the heading to collapse or expand its contents. Search matches notes across the selected section's folders.
- Use a folder’s **…** menu or right-click it to create a subfolder, rename it, move it, or delete it. To change who can see it, choose **Move Folder To**, then **Account Folders** or **Character Folders**. You can also drag a folder onto either heading. When you move a folder between sections, its subfolders and notes follow it.
- Click the arrow at the upper left to hide or show the folder sidebar. The notebook remembers your preference and keeps the selected folder open. Drag the window narrower to temporarily hide an open sidebar, and widen it to bring the sidebar back. Clicking the arrow to show folders widens the window if needed.
- **New Note** opens a blank editor in the selected folder. From **All Account Notes** or **All Character Notes**, it saves to that section's **Notes** folder. The first content line supplies the note's title. To file a note, drag it onto a folder or use **Move…**. Drag folders onto other folders to nest them.
- **Edit** shows the Markdown with item links displayed as compact blue names. **View** displays the formatted note. Edits autosave through the game's regular save cycle on logout or UI reload.
- To link an item, place the cursor in the note editor and **Shift-click** the item in your bags, on your character, or in chat. You can also type an exact item name like `[Runecloth]`. **View** links the name when WoW has that item in its local cache. Hover for the tooltip or click to keep the details open.
- Press **Enter** at the end of a list item to add another at the same level, or **Shift+Enter** to add a nested item. On an empty item, either key clears the marker and leaves the cursor on that line. In ordinary text, both keys insert a line break that stays visible in **View**.
- Press **Tab** anywhere in a list item to nest it under the preceding item. Press **Shift+Tab** to move a nested item up one level. Continuation lines and nested items move with it.
- **Pin** moves a note into the **Pinned** section at the top of its list. Click the section heading to collapse or expand it.
- **Recently Deleted** stays at the bottom of the sidebar. It shows deleted account notes and deleted notes for your current character together, with **Account** or **Character** on each note. Search covers both. Hover over **Restore** to see where the selected note will go.
- Deleting a folder also sends its notes and subfolders' notes to **Recently Deleted**. Notes restored from a deleted folder go to **Recovered Notes** in the same section.
- Drag the title bar to move the window. Drag the lower-right corner to resize it.
- Click the gear beside the close button to change the reader text size, note sort order, or completed item visibility in Objectives. **Back to Notes** returns to the same note. The same preferences are available under **Escape → Options → AddOns → Azeroth Field Notes**. Changes in either menu apply immediately to both.

## Markdown

The reader supports CommonMark headings, paragraphs, nested and ordered lists, blockquotes, emphasis, strong emphasis, code spans and blocks, dividers, escapes, entities, links, images, soft and hard breaks, and reference definitions. It also supports pipe tables, checklists, strikethrough, and autolinked web addresses.

To make a table, write a header row and a row of dashes, then add your data. Use `:---`, `:---:`, or `---:` in the delimiter row to align a column left, center, or right.

```markdown
| Supply | Packed |
| :--- | ---: |
| **Bread** | 2 |
| Torches | 1 |
```

Use `\|` for a literal pipe inside a cell. Leave a blank line after the table before starting another paragraph.

In **View**, drag across note text to highlight it and press **Ctrl+C** to copy it as plain text. For a whole code block or `>` blockquote, hover over it and click the copy icon, then press **Ctrl+C**.

For a blockquote, click the chat-link icon below Copy and choose a channel. The quote opens in that channel's chat box with clickable item links. Press **Enter** to send it. Other link destinations appear as text.

Write a checklist in **Edit** mode with `- [ ] Collect herbs` and `- [x] Visit the inn`. Use **View** to click the boxes. Each click updates the Markdown and autosaves with the note. Checkboxes in **Recently Deleted** are read-only.

Click **Track** above a checklist in **View** to pin it under **Field Notes** in the native Objectives tracker. Click the checkbox beside a task to check or uncheck it. Hover over the checkbox to see what clicking will do. The change saves to the note's Markdown and updates its progress. Completed items are hidden in Objectives by default. When you check an item in the tracker, it stays visible while you hover over it and briefly fades after you move away. Click its checkbox again before it disappears to undo. Turn off **Hide completed items in Objectives** to keep completed items visible. Click the tracked title to open the full checklist, or click **Untrack** in the note to remove it from Objectives. Tracked checklists are saved with the note and are hidden while it is in **Recently Deleted**.

WoW renders images from installed game files, such as `![Compass](Interface/Icons/INV_Misc_QuestionMark)` or `![Compass](fileid:134400)`. Web images display their alternate text with a copyable URL. Click a web link to select its destination for copying. You can also write an item link with its item ID, such as `[Hearthstone](item:6948)`. The reader displays raw HTML literally.

## Source

| File | Responsibility |
| --- | --- |
| `Addon.lua` and `Bindings.xml` | Addon lifecycle, slash commands, and the default and configurable keybindings |
| `Shortcut.lua` | Reads and updates the notebook shortcut in WoW’s keybinding set |
| `Store.lua` | SavedVariables, folder hierarchy, note lifecycle, search, sorting, and title excerpts |
| `Markdown/Blocks.lua` and `Markdown/Inline.lua` | Markdown block and inline parsing into a document tree |
| `Markdown/HTML.lua`, `Unicode.lua`, `UnicodeData.lua`, and `Entities.lua` | HTML boundaries, Unicode classification and case folding, and named entity lookup |
| `UI/Notebook.lua` | Window, editor, search, selection, and note commands |
| `UI/Settings.lua` | Shared preferences, native AddOns settings, and the notebook’s text size sample |
| `UI/Folders.lua` | Folder sidebar, folder commands, and move menus |
| `UI/Preview.lua` and `UI/Widgets.lua` | Reader layout, recycled render widgets, and shared WoW controls |
| `UI/ItemLinks.lua` | Compact editor links and item name lookup |
| `UI/QuoteShare.lua` | Blockquote sharing through the native chat channel menu |
| `Markdown/Checklists.lua`, `Tracking.lua`, and `UI/ObjectiveTracker.*` | Checklist groups, persistent tracking, and the native Objectives module |

The addon uses no addon libraries and allocates its window only when opened. The editor writes directly to storage and the reader lays out Markdown when shown or resized. The list and reader reuse widgets as the viewport scrolls.

The parser matched all 652 examples from the [CommonMark 0.31.2 specification](https://spec.commonmark.org/0.31.2/) in Lua 5.1 with extensions disabled. Targeted tests exercised the added Markdown features and note workflow with mocked WoW widgets. The window still needs a live-client visual check.

The names in `Markdown/Entities.lua` are from the [WHATWG named character references](https://html.spec.whatwg.org/entities.json). Case folding uses the [Unicode Character Database](https://www.unicode.org/Public/17.0.0/ucd/CaseFolding.txt). The included Cardo Italic subset is used for Latin text in italic spans. Its license and the Unicode data license ship with the addon.
