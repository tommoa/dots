# Review Board and Bitbucket Live Folders for Zen on Apple Silicon

On Apollo, launch **Zen Browser (Beta)** from the Dock or Home Manager
Apps, or run `zen-beta` for a background launch. Each uses the same
review queue configuration and default Zen profile. The `zen-reviewboard`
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
Folder**, then choose any of the Review Board or Bitbucket entries.

- **Review Board — Assigned to me** shows pending requests assigned directly
  to the configured user. Group-only assignments are excluded. The tab closes
  when your published review or reply is the latest activity. A new diff,
  an update to the request, or someone else's review or reply brings it back.
- **Review Board — My reviews** shows pending requests that user submitted.
  A published request with at least one Ship It and zero open issues closes
  its tab. The tab returns if it loses its last Ship It or an issue opens.
  Unpublished requests appear as **Draft review #123**. The provider does
  not fetch draft text. Missing preview fields do not block the queue.

New folders are named **To review** or **In review**, followed by the
service, so a narrow sidebar truncates only the service name. On startup,
folders still carrying a name from an earlier version, such as
**Review Board — Assigned to me**, take the new name. A name you chose
yourself is left alone.

These rules only affect Live Folder tabs. They never change anything on
Review Board. In either folder, closing a tab by hand hides that version of
the request. When Review Board reports a newer `last_updated` timestamp,
the folder applies the rules above again. For example, another reviewer's
reply brings an assignment back, while your own reply keeps it closed.

Each folder saves the last activity timestamp per request across restarts.
For older dismissals, the first refresh uses the folder's last successful
fetch as the baseline when available. Unchanged dismissals stay hidden.
If activity details are unavailable, a visible assignment stays open.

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

## Bitbucket

The Bitbucket entries follow the same closing, dismissal and preview rules,
with pull request reviews in place of Review Board's.

- **Bitbucket — Assigned to me** shows open pull requests where you are a
  reviewer. The tab closes when your comment, reply or approval is the
  latest activity. New commits, an update to the pull request, or someone
  else's comment brings it back. Setting Needs Work without a comment
  creates no Bitbucket activity, so it leaves the tab open.
- **Bitbucket — My pull requests** shows open pull requests you authored.
  One with at least one approval, no Needs Work and zero open tasks closes
  its tab. The tab returns if that changes.

Sign in to `https://bitbucket.metamako.com` in the Work space first. Unlike
Review Board, Bitbucket's API needs a session. The provider reads your
username from that session and makes read-only requests to
`/rest/api/1.0/dashboard/pull-requests` and each pull request's
`activities`. While signed out, each folder keeps its tabs and records
`Not signed in` in `state.lastFailure`.

Bitbucket does not document whether `updatedDate` changes for comments.
Instead, a change to the pull request's revision, latest commit, comment
or task counts, or any reviewer's status counts as new activity for
manual dismissals. Editing an existing comment does not.

## Tests

Run the following from the flake root. The first uses fixtures. The second
queries the real services from a clean temporary profile without your
cookies, so it expects both Bitbucket folders to report `Not signed in`.

```sh
nix run .#zen-provider-probe
nix run .#zen-provider-probe -- --live
```

Both launch headless Zen twice, exercise the native creation menu, check
managed tabs and preview cards for nonempty queues, and verify that the
same folder IDs return after restart. The fixtures include second pages,
with an unpublished Review Board request and a pull request in a personal
Bitbucket project. They check automatic closing and reopening, manual
dismissals, and recovery from a login page, a signed-out session or an
incomplete response without losing managed tabs. A failed fetch records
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
