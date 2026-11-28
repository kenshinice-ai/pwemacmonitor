# PWE Monitor — what ../ship-check.sh allows in this app (pwe-release, references/apps.md).
#   ../ship-check.sh "<PWE Monitor.app>" --profile Tools/ship-check.profile --source Sources
# Four Mach-O from 1.9: pwemon, and Sparkle's Sparkle, Autoupdate and Updater, which pwemon links
# through @rpath inside the bundle. None of them has entitlements.

# Loopback: a test update feed may be plain http on this Mac only (Sources/App/Updater.swift,
# UpdateFeed.override). The shipped feed is https and sits in the signed Info.plist.
allow ^127\.0\.0\.1$
# The same rule's self-check (Sources/App/UpdaterSelfTest.swift): the address it tries.
allow ^http://127\.0\.0\.1/feed\.xml$
