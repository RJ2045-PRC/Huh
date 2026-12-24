# What stays on your Mac and what you share

[Home](../../README.md) · [All guides](../../README.md#guides) · [简体中文](../zh-CN/08-privacy.md)

**Saving** archives one original image of the entire captured display per group, with selected text, notes and positions. The folder is `~/Library/Application Support/Huh Global/`. Open it from privacy settings. Text recognition runs locally.

Viewer edits are saved in `edits.json` in the record folder. Original marks in `mark.json` and `others.json`, screenshots and previous exports may retain edited or deleted content. Older versions show the original marks. New points use the saved image only. Task names and membership stay in local preferences. Task names are excluded from copies. Move the record to Trash to remove the entire group.

Source recording is on locally by default. Turn it off under **Settings → Privacy** to stop collecting new sources. Optional Accessibility access lets Huh? read document and page addresses and some control details from a matching window. When source recording and Accessibility are enabled, pointing in a freeze can query control bounds in the matching window without reading control values. The viewer uses only the saved image. Without Accessibility, app names, window titles and screenshots may still be available. Web links omit the query and fragment. The remaining path can contain personal information.

[Source and OCR sharing](04-ai.md) control extra text in both copy modes. Turning them off does not redact screenshots or remove paths you typed into notes.

**Window images** may include an additional capture of a covered or partly offscreen window. That image can show content that was hidden at the time of the freeze. Huh? checks the window and pixels and falls back to the visible portion with foreground windows covered, or to marked regions if ownership is unclear. Review the actual image before sharing.

**Copying** uses the selected scope. Choose text only for no images, marked regions for masked selections, app window for separate numbered images per window, or the full display when you need it. Restricting what you copy still leaves the original display image in the archive.

**Sharing** happens when you paste into your chosen destination. A recipient with local file access can read exported paths. The optional [plugin](04-ai.md) stores one encrypted snapshot in `.codex-share`. Revoking it cannot recall content already read. Delete unwanted records from the library and revoke active codes separately.
