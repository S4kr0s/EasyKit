# Security

Please report security problems privately through GitHub's "Report a vulnerability" (Security tab of this
repository) instead of a public issue. You'll get an answer within a week.

Relevant areas: the Sparkle update path in `EasyUpdater` (feed and key handling, `Scripts/embed-sparkle.sh`)
and the privacy filtering in `Diagnostics`. Updates are verified with Sparkle's EdDSA signatures and the
app's code signature; feeds must use `https`.
