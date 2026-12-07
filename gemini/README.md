# How to build Caliber Chauffeur with Gemini + Xcode (read this first)

Phase 1 (the pricing math in the `CaliberCore` Swift package) is done and tested. Phases 2–7 are
built by you on your Mac: Gemini writes the code and tells you exactly what to do, and you copy and
paste it into Xcode.

## What's in this folder

| File | What it is | When you use it |
|---|---|---|
| `README.md` | This guide (for you, not Gemini) | Now |
| `00-MASTER-PROMPT.md` | The rules and project context Gemini must follow | Paste at the start of **every** Gemini chat |
| `phase-2.md` … `phase-7.md` | The exact build plan for each phase | Paste right after the master prompt, one phase per chat |

## One-time setup on your Mac

1. **Install Xcode 16 or newer** from the Mac App Store. Open it once and let it install components.
2. **Sign in to Xcode with your Apple ID**: Xcode → Settings → Accounts → `+` → Apple ID. Your paid
   Apple Developer account is needed for Tap to Pay, background location on a real phone, and the App Store.
3. **Get the code onto your Mac.** The easiest way is GitHub Desktop (desktop.github.com):
   - File → Clone Repository → pick `kalekidana/caliber-chauffeur` → choose a folder such as `~/Developer`.
   - The Phase 1 work is on the branch `claude/busy-dijkstra-r6iylh`. Either merge it into `main` on
     GitHub (open a pull request and merge it), or in GitHub Desktop pick that branch from the
     "Current Branch" menu.
   - Terminal alternative:
     ```
     mkdir -p ~/Developer && cd ~/Developer
     git clone https://github.com/kalekidana/caliber-chauffeur.git
     cd caliber-chauffeur
     git checkout claude/busy-dijkstra-r6iylh
     ```
4. **Check that Phase 1 works on your Mac**: in Terminal, `cd ~/Developer/caliber-chauffeur` then
   `swift test`. You should see `Executed 93 tests, with 0 failures`.

## For each phase (2, then 3, … then 7)

1. Open a **new** Gemini chat. Use the most capable Gemini model you have (a "Pro"/thinking model),
   because the files are long.
2. **Attach these files from your repo folder** (drag them into the chat, or use the `+`/upload button):
   - `SPEC.md`
   - `PROGRESS.md`
   - `Sources/CaliberCore/Models.swift`
   - `Sources/CaliberCore/PricingEngine.swift`
   - From Phase 3 on, also attach any app files the phase prompt lists under "Files to attach".
3. Paste the whole of `00-MASTER-PROMPT.md` as your first message, then paste the whole phase file
   (e.g. `phase-2.md`) underneath it, in the same message. Send.
4. Gemini gives you **one step at a time**. Do the step, then reply with:
   - `done` if it worked, or
   - the exact error text from Xcode (copy it from the Issue navigator, ⌘5), or a screenshot.
5. At the end of the phase Gemini gives you:
   - the new section to add to `PROGRESS.md` (paste it at the bottom of the file),
   - the git commands (or GitHub Desktop steps) to save your work.
6. Don't start the next phase until the app builds (⌘B), the tests pass (⌘U) and you've committed.

## Tips

- **Always paste whole files** when Gemini gives a whole file: select everything in the Xcode file (⌘A) and
  paste over it (⌘V). Never paste only part of one unless Gemini says "find this / replace with".
- If a Gemini chat gets very long or starts forgetting things, start a new chat. Paste the master prompt and
  the same phase file, attach your files again (including the app files you've made so far), and say
  "Continue from step N".
- If Gemini's code changes a rule from SPEC.md (prices, fees, wait time), stop and tell it:
  "That breaks SPEC.md. Use PricingEngine instead."
- Gemini can make mistakes about the newest Stripe and Apple APIs. The phase files tell it to check the
  current docs. If a build error mentions a Stripe or StoreKit name that "cannot be found", paste the
  error back and say "check the current API".
