# EasyKit

Shared SwiftUI package for macOS 15 and later with two products: `EasyKit` (design system, About, AppVersion, Diagnostics, German strings) and `EasyUpdater` (Sparkle 2). The rules and component references live in `design/Mac Utility Line`. Keep native controls for standard macOS interactions. App integration: `docs/INTEGRATION.md`.

User-visible strings go through `L10n` (English and German, no resource bundle: hand-built apps have none). EasyKit never sends data; diagnostics stay on the clipboard and must keep personal details out (see `Diagnostics.redact`). Never commit a Sparkle private key.

After changing the updater, `Scripts/embed-sparkle.sh` or `Examples/MenuBarDemo`, run `Scripts/check-integration.sh` and, with a Developer ID identity, `Scripts/check-update.sh`.

Run `python3 Scripts/generate_tokens.py` after changing tokens.json; it rewrites `Sources/EasyKit/Tokens.swift` and `design/Mac Utility Line/tokens.css`. Commit both with their input. After changing ring tokens or `RingGauge/preview.html`, run `python3 Scripts/reference_rings.py` (needs Chrome and Pillow) to refresh the reference PNGs. Build with `swift build` and run `swift test` on macOS with Xcode 26 or later.

To release, regenerate tokens, verify a clean diff, run the build and tests, then push main. Tag the verified commit with an annotated semantic version (for example `git tag -a v0.1.0 -m 'EasyKit 0.1.0'`) and push the tag to origin. Consumers use the GitHub URL with an exact version. Add the release to CHANGELOG.md.

## Tickets (tix)
Work is tracked in tix. Your ticket id is in your prompt.
- Start: `tix claim <id>`. Never work on a ticket you have not claimed.
- Plan gate: if `tix claim` says so, post your plan (Markdown checklist) with `tix plan <id> -f plan.md` before editing code and wait for approval (`tix plan <id> --wait` keeps waiting).
- Stuck on a question for Philipp: `tix status <id> "needs input" -m "<question>"`, then stop.
- Questions or information for Philipp go through `tix ask <id> "<question>"` (it waits for his answer; `--fyi` when none is needed), never only in the chat. For a decision between options add `--choice key:Label` per option and `--default key --timeout 3m`, so you never stall. When it says Philipp is in quiet hours, use a default or `--fyi` and keep going. Use "needs input" only when you cannot go on at all.
- Scope: finish the job properly. Fix the bugs and gaps you find in the code your ticket touches, and make nearby improvements that clearly help the product, as long as together they add less than about 30 minutes or 20% to the diff; list them in the PR under "Also fixed".
- Bug in another area, or bigger than that: `tix bug <id> "<short title>" -b "<what, where>"`.
- Idea you did not do: `tix suggest "<short title>" -b "<details>"`. Do not create tickets otherwise.
- Bugs and suggestions: keep the title short (one line, at most 80 characters) and put the details in the body (`-b`, or after a newline in the text).
- Acceptance criteria: before `tix done`, tick each one you met with `tix check <id> <n> -m "<evidence>"` (`tix check <id>` lists them).
- Finished: push, open a PR, `tix done <id> --pr <url>`. If it prints review findings, fix them, push, answer each blocking finding by its number (`tix respond <id> <n> fixed -m "<commit, evidence>"`, or `disputed -m "<reason, evidence>"`, or `asked <inbox-id>` after a `tix ask` about it), and run `tix done` again.
- Handoff: add `--handoff "## Done … ## Left … ## Gotchas … ## Commands that worked …"` to `tix done` or `tix release` (or run `tix handoff <id> -f <file>`), so the next run starts where you stopped.
- Philipp may message you from the dashboard: it arrives on your next `tix` call (on stderr, `Philipp (message): …`). Run `tix answers` at milestones (after planning, before a big refactor, before `tix done`) to pick up his answers and messages, and follow them.
- Other live runs in this project: `tix peers` (tickets, branches, areas they touch). Avoid duplicate work and edits to the same files.
- Durable project knowledge future agents need (general, not about this ticket): propose it with `tix note --project <K> "<note>"`.
- Cloud runs only: at each milestone `tix progress <id> "<one line, e.g. 3/5 tests pass>"`; before finishing, `tix usage <id> --in <n> --out <n>`.
