# Give your Agent a set of intents to edit

[Home](../../README.md) · [All guides](../../README.md#guides) · [简体中文](../zh-CN/06-intents.md)

An intent tells your AI what to do with one mark. For example, **Check units** might ask for a calculation with the original units and denominator. Bind the template to a signal once, then reuse it across captures.

1. Open **Intents**. Export a single template from its menu, or export the whole library. Review the instructions before sharing them.
2. Choose **Customize with Agent…**, copy the brief and give it to your Agent with the JSON. Ask it to return a complete UTF-8 JSON file. You can also start with a [sample pack](../../examples/intents/en).
3. Drag the returned file into the import panel. Review the entries. Identical entries are skipped and name conflicts can be renamed. Confirm to add the new templates.
4. Select a wheel signal, bind the new template, and use Practice to inspect the copied text. Editing a shared template updates its bound signals. Old records retain their captured intent.

![Reviewing templates before import](../media/en/07-intent-import.png)

### A brief you can adapt

> Adapt this file for a materials research group. Give me one intent for checking units and one for questioning evidence. Keep each name short. Return only the JSON, using the same version, keys and enum values.

### File contract

Use [huh.intents v1](../examples/intents.schema.json), up to 1 MiB. Each item has a `name` (1–24 characters), `instruction` (up to 500), `role`, `image` (automatic, text or image) and two switches. `link` suggests a connection to a sole target. `surrounding` adds the containing text block for full-screen copies. The app counts user-perceived characters. File keys stay in English in both languages.

The file carries template settings only. Wheel layouts use [preset exchange](05-wheels.md).
