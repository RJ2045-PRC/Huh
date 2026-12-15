# Make an icon and sound pack

[English home](../../README.md) · [简体中文](../zh-CN/07-packs.md)

Open the asset library and import an unpacked folder or its `pack.json`. If files live elsewhere, choose their directory when prompted. Check each direction and listen to the cues before adding the pack. Select the wheel and default sound separately. Huh? keeps references to local files, so keep them in a stable location.

You can also open the AI creation panel, enter a theme and copy the brief below. To try the workflow first, export a four-way example from the panel. It includes icons, a guide and the [schema](../examples/pack.schema.json).

## Agent task

Create a four-way “Reading notes” pack for Huh? Starting at the top and moving clockwise, use Ask, Alert, Confirm and Flag. Inspect the supplied files first. Make original icons or short tones where needed. Keep files local and preserve the originals. Record the actual creator, source and permitted use.

Create a fresh folder containing `pack.json`, `textures/` and `sounds/`. Use 256 × 256 transparent RGBA PNGs and short 44.1 kHz mono PCM16 WAVs. Keep optical weight consistent at 32 px on light and dark backgrounds. For icons alone, omit sound paths. For audio alone, omit icon paths.

Follow the attached template and pack schema. Verify every reference with exact case. Decode each file and check its size, alpha channel or duration, as appropriate. Report results per direction. Deliver the folder or a ZIP with a single top-level directory. If you cannot create files, give me a runnable script and identify outstanding checks.

### Format v1

| Entry | Requirements |
| --- | --- |
| Manifest | UTF-8 JSON object, up to 64 KiB. Use unique keys, without comments or trailing commas. |
| `version`, `id` | Version 1. Start IDs with a lowercase ASCII letter. Use lowercase letters, digits and hyphens, up to 48 characters. The pack ID `native` is reserved. |
| `name`, `source` | Give the pack a name of up to 40 characters and include credits and terms of use. |
| `wheel` | Four or eight unique signal IDs in clockwise order from the top. The centre cancels. |
| `signals` | Up to 64 definitions, including every wheel ID. Each needs a label of 1–8 characters and at least one icon or sound. Extra definitions are available in the editor. |
| `icon` | `textures/name.png`, static square 8-bit RGBA, 128, 256 or 512 px, up to 1 MiB. |
| `sound`, optional top-level `tick` | `sounds/name.wav`, RIFF/WAVE PCM16, 44.1 or 48 kHz, one or two channels, over 0 and at most 3 seconds, up to 1 MiB. |
| Optional `effect`, `preset` | Use ripple, rise or pulse for effects. Choose a preset from the attached schema. Intent text is edited in Huh?. |

Use ordinary files with case-sensitive relative paths. Base names contain ASCII letters, digits, hyphens or underscores. Avoid links and parent directories. In addition to schema validation, check file decoding, ID references and label lengths in the app.

**Mixing** lets you assign an icon and a sound from different packs to one signal. Keep IDs stable across updates. If files move, reconnect the pack and review affected wheels. See the [manifest](../examples/pack.en.json) and [wheel guide](05-wheels.md).
