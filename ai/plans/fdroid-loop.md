# Loop instructions: F-Droid arm64 repo

Each loop tick (main session, coordinator only):

1. Read `ai/plans/fdroid-arm64-plan.md` and `ai/plans/STATE-fdroid.md`.
2. If STATE says `FINAL AUDIT PASS`: delete the cron job and report to the operator
   (repo URL, fingerprint, caveats). Stop.

   Operator asked (2026-12-18) to be notified on **Matrix**: as soon as the F-Droid
   repo URL is live and verified, and again at FINAL AUDIT PASS, send (Polish):
   `python3 /home/user/ai/matrix/matrix_bot.py send @d33tah-test:matrix.org "<msg>"`
   with the repo URL, fingerprint and the arm64-untested caveat. Record in STATE
   (Log) that the notification was sent so it is not repeated.
3. If a worker subagent is still running: do nothing this tick.
4. Otherwise spawn ONE foreground worker subagent (`model: "opus"`) whose prompt
   only says: "Work on the next unchecked task of ai/plans/fdroid-arm64-plan.md in
   /home/user/ai/scrcpy-mobile; state in ai/plans/STATE-fdroid.md; follow the
   constraints there and ~/.claude/CLAUDE.md. Update STATE, commit, push, and
   report what you verified."
5. When the worker claims all tasks done, spawn a foreground AUDIT subagent
   (Fable/default model). It re-verifies every item under "Verification" in the
   plan independently (curl the public URL, check APK ABIs/signature, emulator
   install). On FAIL it appends a new task list to STATE and the loop continues.
   On PASS it writes `FINAL AUDIT PASS` in STATE.
