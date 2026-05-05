# Automatowl Local Capture Extension

This is the V1 browser/DOM capture bridge for Automatowl.

It sends page URL/title, click targets, form submits, and field-change metadata to the local app at `http://127.0.0.1:17777` while Automatowl is running. Automatowl only records these events during an active recording.

For dogfooding:

1. Open Chrome or Edge extension settings.
2. Enable Developer Mode.
3. Load this `BrowserExtension` folder as an unpacked extension.
4. Start a recording in Automatowl and perform a browser workflow.

No browser evidence is sent to a cloud service by this extension.
