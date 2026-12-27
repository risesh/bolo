# Bolo

Dictation for Mac that runs entirely on your computer. Hold **fn**, speak English, Hindi or Hinglish, let go, and the text appears where you're typing. Hindi is written in Roman script.

No account, subscription or API key. Audio stays in memory and is never saved or sent anywhere.

## Install

Needs Apple Silicon (M1 or newer), 8 GB of memory and macOS 13.3 or newer. The first install downloads 1.2 GB, or 1.8 GB on Macs with more than 12 GB of memory.

Check your Mac first (changes nothing):

```bash
curl -fsSL https://raw.githubusercontent.com/risesh/bolo/main/install.sh | bash -s -- --check
```

Install or update:

```bash
curl -fsSL https://raw.githubusercontent.com/risesh/bolo/main/install.sh | bash
```

Then follow the setup window:

| Setting | Why |
|---|---|
| Microphone | Hears you while you hold the key |
| Accessibility | Notices the key, pastes text, and learns from your edits |
| Keyboard > "Press 🌐 key to" > Do Nothing | Stops macOS also reacting to fn |

On a work Mac, ask IT first. The app is self-signed, not notarized by Apple.

The first dictation after installing can take about 20 seconds while macOS prepares the speech engine.

## Features

| Feature | How it works |
|---|---|
| Languages | Picks an English or Hinglish model for each recording. You can force one from the menu |
| Cleanup | Removes "um" and "uh" and tidies spacing |
| Dictionary | Correct the same word three times and Bolo learns it. Everyday words are never swapped automatically |
| Fix Last Dictation | Teaches Bolo in apps that hide their text from Accessibility |
| Wispr Flow switch | If Wispr Flow is installed, pressing fn shows a switch between the two. Bolo returns to Wispr Flow after its weekly reset |
| AI rewrite | Optional. Needs [Ollama](https://ollama.com) running locally with the model named in the settings file |

Settings and dictionary are in `~/.config/bolo`. While Wispr Flow is selected, its own privacy terms apply.

## Uninstall

```bash
curl -fsSL https://raw.githubusercontent.com/risesh/bolo/main/install.sh | bash -s -- --uninstall
```

## Build

```bash
scripts/swift.sh test
scripts/build-app.sh
BOLO_ZIP=dist/Bolo.zip ./install.sh
```

## Credits

- [whisper.cpp](https://github.com/ggml-org/whisper.cpp) (MIT) and OpenAI's [Whisper](https://github.com/openai/whisper) (MIT)
- [Whisper-Hindi2Hinglish-Apex](https://huggingface.co/Oriserve/Whisper-Hindi2Hinglish-Apex) by Oriserve (Apache 2.0), [converted by Marquestra](https://huggingface.co/Marquestra/Whisper-Hindi2Hinglish-Apex-GGML)

Not affiliated with Wispr Flow. MIT licensed.
