# Proxy

[![Proxy giving live feedback on an interview answer](docs/demo.webp)](https://github.com/HeEric2007/Proxy/raw/main/docs/demo.mp4)

**[Download the 43-second demo with sound](https://github.com/HeEric2007/Proxy/raw/main/docs/demo.mp4)**. The app and the AI's replies are real, sped up. The call is
scripted.

A Mac overlay that helps you run a mock interview in a field you don't know. It listens to the call and, after
each answer, shows:

- what to say next, with how to pronounce any jargon and what it means
- an answer you can give when the candidate asks you something
- what the candidate meant, in plain English
- what was incorrect, weak or missing
- a tip you can read out to help them improve the answer, and a stronger version of it
- how another try compares with the last one
- which of your planned questions you have asked
- how long the answer took, and how long the interview has been going

At the end it sums up their strengths, repeated mistakes and what to practice, in a report you can give them.

Everyone on the call should know Proxy is being used and agree to it. The overlay is a normal window, so it
appears in screen shares.

## Download

1. Get **Proxy.zip** from the [latest release](https://github.com/HeEric2007/Proxy/releases/latest). Double-click it,
   then move Proxy to your Applications folder. You need macOS 26 or later and a Mac with Apple silicon.
2. Open Proxy. macOS will block it, because the app is not registered with Apple. Go to System Settings > Privacy &
   Security, scroll down and click **Open Anyway**. You only do this once per version.
3. Set up one of these AIs:
   - **Claude plan:** install [Claude Code](https://claude.com/claude-code), then log in with your own plan. Replies count toward
     its limits.
   - **ChatGPT plan:** install [Codex](https://developers.openai.com/codex), then log in with ChatGPT. Replies count
     toward its limits. Codex's tools are switched off, so it only writes text.
   - **Gemini:** paste in a free key from [Google AI Studio](https://aistudio.google.com/apikey).
   - **Claude API key:** paste in a key from the [Claude Console](https://platform.claude.com). Billed per use.
4. A green check under **AI** shows which account Proxy found. Click **Test** to make sure it really answers.

## Use

1. Enter the role, and drop in the job listing as a PDF (Cmd+P > Save as PDF). The candidate's resume is optional.
2. Add your questions, or click **Suggest questions**. Suggestions come with notes on what a good answer covers.
3. Put on headphones, so your microphone does not pick up the candidate. Run the **sound check** to make sure both
   sides can be heard. macOS asks for microphone and system audio access the first time.
4. Click **Start interview**. The overlay suggests how to open. Advice appears three to five
   seconds after the candidate stops talking. Click
   **Answer now** or press Control+Option+Space to get it sooner. The arrows step back through earlier answers, and
   the pause button stops listening during small talk.
5. **Move on**, **Easier** and **Harder** change what to say next. Click one of your questions to ask it next, or its
   circle to check it off yourself. The **AA** button shows only what to say, in larger text.
6. If Proxy mishears something, type the right words in the box at the bottom and it redoes the feedback. You can ask
   it questions there too, like "what does that mean?"

## Privacy

- Speech is transcribed on your Mac. Audio is never saved or uploaded.
- The transcript, role, job listing, resume and questions are sent to the AI you choose. They go to the backup AI only
  if the first one stops working. You can set the backup to None.
- On Gemini's free tier, Google may use what you send to improve its products. Tell the candidate, or leave out the
  resume.
- Each transcript and its feedback are saved on your Mac, in `~/Library/Application Support/Proxy/Interviews`.
- API keys are stored in the Keychain.

AI feedback can be wrong, and words can be misheard. Check anything important.

## Develop

You need Apple's Command Line Tools (`xcode-select --install`).

```sh
scripts/build-app.sh && open build/Proxy.app            # build and run
scripts/package.sh                                      # build the zip for a release
scripts/test.sh                                         # all tests
PROXY_LIVE=1 scripts/test.sh --filter live              # also uses your Claude and ChatGPT logins
scripts/build-app.sh debug && open build/Proxy.app --args --demo   # scripted call
```
