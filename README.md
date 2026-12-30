# Proxy

A Mac overlay that helps you run a mock interview in a field you don't know. It listens to the call and, after
each answer, shows:

- what to say next
- what the candidate meant, in plain English
- what was incorrect, weak or missing, and a stronger answer
- which of your planned questions you have asked

At the end you can save a feedback report for the candidate.

Everyone on the call should know Proxy is being used and agree to it. The overlay is a normal window, so it
appears in screen shares.

## Requirements

- macOS 26 or later
- One of:
  - Claude Code, logged in with your own Claude plan. Replies count toward your plan's limits.
  - Codex, logged in with your own ChatGPT plan. Codex's tools are switched off, so it only writes text.
  - A [Claude API key](https://platform.claude.com), billed per use.

## Build and run

```sh
scripts/build-app.sh
open build/Proxy.app
```

You need Apple's Command Line Tools (`xcode-select --install`). macOS asks for microphone and system audio access
the first time you start an interview.

## Use

1. Enter the role, drop in the job listing as a PDF (Cmd+P > Save as PDF), and add your questions.
2. Put on headphones, so your microphone does not pick up the candidate.
3. Click **Start interview**. Advice appears about three seconds after the candidate stops talking. Click
   **Answer now** or press Control+Option+Space to get it sooner. The arrows step back through earlier answers.

## Privacy

Speech is transcribed on your Mac, and audio is never saved or uploaded. The transcript, role, job listing and
questions are sent to the AI you choose. API keys are stored in the Keychain.

AI feedback can be wrong, and words can be misheard. Check anything important.

## Develop

```sh
scripts/test.sh                                         # all tests
PROXY_LIVE=1 scripts/test.sh --filter live              # also uses your Claude and ChatGPT logins
scripts/build-app.sh debug && open build/Proxy.app --args --demo   # scripted call
```
