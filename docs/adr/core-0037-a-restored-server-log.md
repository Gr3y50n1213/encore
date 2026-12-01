# ADR core-0037: The server's log has an identity, so a restore is noticed

Date: 30 November 2026
Status: accepted (finish run). Changes "Staying in step" in ADR core-0010.

## Context
A server restored from a backup has forgotten what was synced after the backup was made. Devices still hold their own part of it and send it again once they know. They knew only from the pull cursor: the server starts a cursor past its log from zero, and the device sees it go back. Sequence numbers are reused after a restore, so when other devices pushed the restored log past a device's cursor before that device looked, the cursor passed the check. What the server had forgotten was then lost without a word.

A backup can be made in several ways (`encore-server backup`, a copy of the data folder, a snapshot of the whole machine), so the server can't rely on marking its backups. What every restore has in common is that the server starts again on older data.

## Decision
- **Runs.** Each time the server starts, it adds a row to `log_runs` (schema 6): a random ID, and the highest sequence number the log held at that moment. A run ends where the next one begins. Commands that only open the database (`backup`, `devices`) add none, as they run beside a serving server.
- **Position.** A push reply carries the current run's ID (`log`) and the highest sequence number (`seq`). A pull reply carries `log`. A device keeps the run it last saw and the highest number it saw the server hold during it, and sends both with each pull (`log`, `seen`).
- **The check.** The log holds a device's position when it has that run and `seen` is not past the run's end. Otherwise the reply says `restored: true`, starts from the beginning and is sent at once, without long-polling.
  - A restart: the run is there and ended at or past everything seen.
  - A backup made during the run: the run ends short of `seen`.
  - A backup made before the run, or a new database: the run isn't there. Restoring the same backup twice gives two different runs.
- **The device** then marks everything it made as unsent (the server ignores what it holds), and only after that keeps the new position, so stopping half way finds the restore again. A push reply naming another run than the known one changes nothing; the next pull judges it.
- **Old and new together.** An older app sends no `log` and is answered as before. An older server ignores the two new values and sends none back, and the app still notices a cursor that goes back. An unchanged position is kept while talking to an older server, so going back to a newer one is judged against it. Disconnecting forgets the position.

## Consequences
- Only a device's own changes come back. What was made after the backup by a device that no longer syncs (signed out and wiped, or forgotten) is gone.
- A device whose refresh token changed after the backup is signed out by the restored server; connecting again sends everything again, as before.
- A backup that holds all a device saw causes no resend.
- The check relies on the server being stopped to restore it, as INSTALL.md says. Replacing the database under a running server is still caught only by a cursor past the log.
- One small row per server start, kept for good.
- Going back to an older server needs the database copy made before the upgrade (ADR server-0002), because of the new schema.
