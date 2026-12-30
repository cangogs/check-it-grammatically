<p align="center">
  <img src="CheckItGrammatically/Assets.xcassets/AppIcon.appiconset/icon-256.png" width="108" height="108" alt="Check it Grammatically app icon">
</p>
<h1 align="center">Check it Grammatically</h1>
<p align="center"><strong>An open source grammar checker for Mac, right in your menu bar.</strong></p>
<p align="center">For anyone writing short emails, Slack messages, social posts or quick replies.</p>
<p align="center">
  <a href="#download">Download</a> &nbsp;
  <a href="#how-it-works">How it works</a> &nbsp;
  <a href="#privacy">Privacy</a> &nbsp;
  <a href="#building-from-source">Build</a>
</p>
<p align="center">
  <img src="docs/check-an-email.gif" width="540" alt="Pasting a short email, reviewing two grammar corrections in Changes and pressing Return to copy">
</p>

## Download

**[Download Check it Grammatically for Mac](https://github.com/cangogs/check-it-grammatically/releases/latest/download/CheckItGrammatically.zip)**

Open the ZIP, drag **Check it Grammatically** to **Applications**, then launch it from there. The app is signed and notarized by Apple.

Requires macOS 14 or later on Apple silicon or Intel. See [all releases](https://github.com/cangogs/check-it-grammatically/releases).

Or install with Homebrew.

```sh
brew install --cask cangogs/tap/check-it-grammatically
```

## How it works

1. Click the menu bar checkmark and paste a draft. If you type instead, press **⌘Return** to check it.
2. Read the result. Choose **Changes** to compare it with your original.
3. Press **Return** to copy the correction as plain text.

<details>
<summary>See Result and Changes side by side</summary>
<p>
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="docs/menu-bar-grammar-checker-dark.png">
    <img src="docs/menu-bar-grammar-checker-light.png" width="48%" alt="Corrected email in Result">
  </picture>
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="docs/grammar-changes-dark.png">
    <img src="docs/grammar-changes-light.png" width="48%" alt="Changes highlights asked and were in the same email">
  </picture>
</p>
</details>

| What you’re writing | Draft | Correction |
| --- | --- | --- |
| Email | I’ve attached the file you ask for. | I’ve attached the file you **asked** for. |
| Slack message | Are we still meeting on 3? | Are we still meeting **at** 3? |
| Social media post | Tickets goes on sale today. | Tickets **go** on sale today. |
| Quick reply | That work for me. | That **works** for me. |

## API key and cost

The app is free, with no subscription. Choose **Add API key**, select OpenAI, Claude, Gemini or OpenRouter, then click **Get API key**. Paste your key and choose **Save**.

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/api-key-settings-dark.png">
  <img src="docs/api-key-settings-light.png" width="504" alt="Settings with the Get API key link above the empty key field">
</picture>

Checking 1,000 short emails can cost under $1 with [GPT-6 Luna](https://openrouter.ai/openai/gpt-6-luna), the app’s default on OpenRouter.

At 29 December 2026 prices, **1,000 checks cost about $0.39** for a 100-word email with 512 reasoning tokens per check. This includes a share of the [card fee](https://openrouter.ai/docs/faq). Longer replies or more reasoning cost more.

## Keyboard shortcut

Select text in a supported app and press **⌘⇧P**. Only this shortcut needs permission in **System Settings → Privacy & Security → Accessibility**.

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/check-selected-text-dark.png">
  <img src="docs/check-selected-text-light.png" width="460" alt="Reviewing selected text before replacing it">
</picture>

Press **Return** to replace the selection, **⌘⇧C** to copy or **Esc** to cancel.

## Privacy

Your key is stored in macOS Keychain. Each check sends your text to your chosen provider. OpenRouter forwards it to the model provider. The app has no analytics or server of its own.

## FAQ

**Can I check other languages?** Yes. The app asks the model to keep the original language. Accuracy varies.

**How much text can I check?** Up to 6,000 UTF-8 bytes, roughly 1,000 English words.

**Is this a Grammarly alternative?** Yes, for on-demand checks. Check it Grammatically is not affiliated with Grammarly.

## Building from source

You’ll need macOS 14 or later, Xcode 16.3 or newer and [Homebrew](https://brew.sh/) for the commands below.

[Download the source](https://github.com/cangogs/check-it-grammatically/archive/refs/heads/main.zip), unzip it and run these commands in the project folder.

```sh
brew install xcodegen
export DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer
./scripts/package.sh local
open "build/Build/Products/Release"
```

Move **Check it Grammatically.app** to Applications and open it.

[Contributing](CONTRIBUTING.md) &nbsp; [MIT license](LICENSE)
