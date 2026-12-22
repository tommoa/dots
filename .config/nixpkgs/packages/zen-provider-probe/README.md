# Review Board Live Folders for Zen on Apple Silicon

On Apollo, launch **Zen Browser (Beta)** from the Dock or Home Manager
Apps, or run `zen-beta` for a background launch. Each uses the same
Review Board configuration and default Zen profile. The `zen-reviewboard`
command runs in the foreground. To try the package before activation, run
`nix run .#zen-reviewboard` from the flake root.

The launcher uses the upstream name and icon with a separate bundle ID.
Home Manager redirects an existing Nix Zen Dock pin in place on activation.
It leaves an unpinned Dock alone. If Zen already handles web links, Home
Manager registers the launcher for HTTP and HTTPS and removes stale launcher
registrations from previous Nix generations. Approve the macOS browser
change if prompted. Links from other apps then use the same launcher, even
when Zen is closed. Other default browsers are left alone.

Quit and reopen Zen after a provider update. A running instance keeps the
startup code it loaded originally. Opening the signed upstream app directly
still starts stock Zen.

## Add a queue

In the Work space, right-click empty space in the tab sidebar, open **Live
Folder**, then choose either or both entries.

- **Review Board — Assigned to me** shows pending requests assigned directly
  to the configured user. Group-only assignments are excluded.
- **Review Board — My reviews** shows pending requests that user submitted.
  Unpublished requests appear as **Draft review #123**. The provider does
  not fetch draft text. Missing preview fields do not block the queue.

Picking the same queue in a space again expands and refreshes the existing
folder. The default interval is five minutes. Hover over a review for its
summary, submitter, number, Ship Its and open issue count. Click to select
the tab. A review leaving the queue can close its managed tab. Move a tab
out of the folder before using it for work you want to keep open.

The provider makes read-only requests to
`https://reviewboard.infra.corp.arista.io/api/review-requests/` with the
space's container cookies. The filter defaults to `toma` and can be changed
via the string preference `zen.reviewboard.username`. No API token is needed
for the queues visible on the corporate network. Zen stores managed tabs
and preview metadata in its regular profile. Consider the profile's Sync
settings before adding work data.

## Tests

Run the following from the flake root. The first uses fixtures. The second
queries the real service from a clean temporary profile without your cookies.

```sh
nix run .#zen-provider-probe
nix run .#zen-provider-probe -- --live
```

Both launch headless Zen twice, exercise the native creation menu, check
managed tabs and preview cards for nonempty queues, and verify that the
same folder IDs return after restart. The fixture includes a second page
with an unpublished request, and tests recovery from a login page and an
incomplete response without closing managed tabs. A failed fetch records
a short reason in the folder's `state.lastFailure` until the next success.
Only the probe includes the test driver that creates folders and quits.

## Packaging

The launcher verifies the upstream signature, bundle ID and Apple team ID.
Gecko's `-app` argument selects a separate Nix output with the pinned
`application.ini` and a repackaged browser `omni.ja`. The original signature
covers only the unchanged app. The external startup module runs trusted
code with browser privileges before Zen restores Live Folders.

The external app sets `security.sandbox.content.mac.testing_read_path1`
as a default for its own immutable store directory so content processes
can read the archive. It leaves normal Zen's defaults unchanged. Rerun
the tests on updates because the preference, startup hook and provider
registries are internal interfaces.
