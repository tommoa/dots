// Bitbucket Data Center 8 lists the signed-in user's open pull requests.
// A partial result would cause Zen to close the missing pull requests' tabs.
const bitbucketHost = "bitbucket.metamako.com";
const bitbucketOrigin = "https://" + bitbucketHost;
// `formerly` is the folder name earlier versions gave new folders.
const pullRequestQueues = new Map([
  ["incoming", {
    label: "Bitbucket — Assigned to me", name: "To review · Bitbucket",
    formerly: "Bitbucket — Reviewing", role: "REVIEWER",
  }],
  ["outgoing", {
    label: "Bitbucket — My pull requests", name: "In review · Bitbucket",
    formerly: "Bitbucket — My pull requests", role: "AUTHOR",
  }],
]);
const pullRequestPath = /^\/(projects|users)\/([^/]+)\/repos\/([^/]+)\/pull-requests\/(\d+)(?:\/|$)/;

// Only these fixed messages may be persisted in the folder's diagnostic state.
class BitbucketError extends Error {}

async function bitbucketPage(url, request) {
  const { status, finalUrl, text } = await request(url);
  if (status === 401) throw new BitbucketError("Not signed in");
  if (status !== 200) throw new BitbucketError("HTTP " + status);
  if (finalUrl !== url) throw new BitbucketError("Unexpected redirect");
  return JSON.parse(text);
}

// Item IDs and preview scopes must agree. Personal projects use ~USER keys
// in the API and /users/user/ in page URLs.
function pullRequestKey(project, repo, id) {
  return [project, repo, id].join("/").toLowerCase();
}

async function bitbucketUser(request) {
  // Anonymous sessions get an empty body here, and a 401 from the REST API.
  const url = bitbucketOrigin + "/plugins/servlet/applinks/whoami";
  const { status, finalUrl, text } = await request(url);
  if (status !== 200 || finalUrl !== url) throw new BitbucketError("Not signed in");
  const name = text.trim();
  if (!/^[^\s<>]{1,255}$/.test(name)) throw new BitbucketError("Not signed in");
  return name;
}

async function getPullRequests(queue, username, request) {
  const { role } = pullRequestQueues.get(queue);
  // Oldest first, so pull requests opened during paging cannot shift earlier pages.
  const list = bitbucketOrigin + "/rest/api/1.0/dashboard/pull-requests?state=OPEN&role=" + role +
    "&order=OLDEST&limit=100";
  const pulls = new Map();
  let start = 0;
  for (;;) {
    const page = await bitbucketPage(list + "&start=" + start, request);
    if (page.start !== start || !Array.isArray(page.values) || typeof page.isLastPage !== "boolean") {
      throw new BitbucketError("Invalid Bitbucket page");
    }
    for (const pull of page.values) {
      const { id, fromRef, properties } = pull;
      const repo = pull.toRef?.repository;
      const project = repo?.project?.key;
      if (!Number.isSafeInteger(id) || id <= 0 || pull.state !== "OPEN" ||
          typeof repo?.slug !== "string" || !repo.slug || typeof project !== "string" || !project) {
        throw new BitbucketError("Invalid or duplicate open pull request");
      }
      const key = pullRequestKey(project, repo.slug, id);
      if (pulls.has(key)) throw new BitbucketError("Invalid or duplicate open pull request");

      const reviewers = Array.isArray(pull.reviewers) ? pull.reviewers : [];
      const approvals = reviewers.filter(reviewer => reviewer?.status === "APPROVED").length;
      const needsWork = reviewers.filter(reviewer => reviewer?.status === "NEEDS_WORK").length;
      const tasks = properties?.openTaskCount;
      const title = pull.title?.trim() || "Pull request #" + id;
      const author = pull.author?.user?.displayName?.trim() || pull.author?.user?.name ||
        (queue === "outgoing" ? username : "Unknown author");
      const counts = [approvals + " approval" + (approvals === 1 ? "" : "s")];
      if (needsWork) counts.push(needsWork + " needs work");
      if (Number.isSafeInteger(tasks) && tasks >= 0) {
        counts.push(tasks + " open task" + (tasks === 1 ? "" : "s"));
      }
      const path = "/projects/" + encodeURIComponent(project) + "/repos/" +
        encodeURIComponent(repo.slug) + "/pull-requests/" + id;
      pulls.set(key, {
        id: key, title, subtitle: repo.slug + " #" + id + " · " + author,
        url: bitbucketOrigin + path + "/overview",
        activityUrl: bitbucketOrigin + "/rest/api/1.0" + path + "/activities?limit=2",
        // updatedDate alone may not move for comments, so any change to the
        // revision, commits, discussion or reviews counts as new activity.
        version: JSON.stringify([
          pull.version, pull.updatedDate, fromRef?.latestCommit, properties?.commentCount, tasks,
          reviewers.map(reviewer => [reviewer?.user?.name, reviewer?.status]),
        ]),
        caughtUp: queue === "outgoing" && approvals > 0 && needsWork === 0 && tasks === 0,
        details: { number: id, title: title + " — " + counts.join(" · "), author, state: "OPEN" },
      });
    }
    if (page.isLastPage) break;
    if (!Number.isSafeInteger(page.nextPageStart) || page.nextPageStart <= start || !page.values.length) {
      throw new BitbucketError("Incomplete Bitbucket queue");
    }
    start = page.nextPageStart;
  }
  return Array.from(pulls.values());
}

// Hide a pull request while its latest activity is your own comment or
// approval. Needs Work and finished batch reviews create no activity of
// their own, only the comments they publish.
async function checkReviews(items, username, request, cache) {
  const next = new Map();
  const pending = items.values();
  const me = username.toLowerCase();
  async function worker() {
    for (const item of pending) {
      const { id, version, activityUrl } = item;
      let update = cache?.get(id);
      if (update?.version !== version) {
        try {
          const page = await bitbucketPage(activityUrl, request);
          const [latest, previous] = Array.isArray(page.values) ? page.values : [];
          // The API does not document its order, so confirm it is newest first.
          if (typeof latest?.action !== "string" || typeof latest.user?.name !== "string" ||
              !Number.isFinite(latest.createdDate) ||
              (previous && !(previous.createdDate <= latest.createdDate))) continue;
          update = { version, action: latest.action, username: latest.user.name };
        } catch {
          // Missing activity must never close a tab. Retry on the next refresh.
          continue;
        }
      }
      next.set(id, update);
      item.caughtUp = update.username.toLowerCase() === me &&
        ["COMMENTED", "APPROVED"].includes(update.action);
    }
  }
  await Promise.all(Array.from({ length: Math.min(4, items.length) }, worker));
  return next;
}

const bitbucket = {
  type: "bitbucket",
  Error: BitbucketError,
  queues: pullRequestQueues,
  username: bitbucketUser,
  getItems: getPullRequests,
  checkActivity: checkReviews,
  newer: (version, seen) => version !== seen,
  matches: uri => uri.host === bitbucketHost && pullRequestPath.test(uri.filePath),
  scope(uri) {
    const [, kind, owner, repo, id] = pullRequestPath.exec(uri.filePath);
    return pullRequestKey((kind === "users" ? "~" : "") + decodeURIComponent(owner),
      decodeURIComponent(repo), id);
  },
};
