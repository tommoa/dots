// Review Board 6 returns a complete pending queue over one or more pages.
// A partial result would cause Zen to close the missing reviews' tabs.
const reviewBoardHost = "reviewboard.infra.corp.arista.io";
const reviewBoardOrigin = "https://" + reviewBoardHost;
// `formerly` is the folder name earlier versions gave new folders.
const reviewQueues = new Map([
  ["incoming", {
    label: "Review Board — Assigned to me", name: "To review · Review Board",
    formerly: "Review Board — Assigned to me", filter: "to-users-directly",
  }],
  ["outgoing", {
    label: "Review Board — My reviews", name: "In review · Review Board",
    formerly: "Review Board — My reviews", filter: "from-user",
  }],
]);

// Only these fixed messages may be persisted in the folder's diagnostic state.
class ReviewBoardError extends Error {}

async function reviewBoardPage(url, request) {
  const { status, finalUrl, text } = await request(url);
  if (status !== 200) throw new ReviewBoardError("HTTP " + status);
  if (finalUrl !== url) throw new ReviewBoardError("Unexpected redirect");
  const page = JSON.parse(text);
  if (page.stat !== "ok") throw new ReviewBoardError("Invalid Review Board response");
  return page;
}

async function getReviews(queue, username, request) {
  const { filter } = reviewQueues.get(queue);
  const list = reviewBoardOrigin + "/api/review-requests/?status=pending&" +
    filter + "=" + encodeURIComponent(username) +
    "&max-results=200&only-fields=id,summary,issue_open_count,ship_it_count,status,public,last_updated" +
    "&only-links=submitter,next";
  const reviews = new Map();
  let total;
  do {
    // Only request our fixed host, even if the server supplies a next link.
    const url = list + "&start=" + reviews.size;
    const page = await reviewBoardPage(url, request);
    total ??= page.total_results;
    if (!Number.isSafeInteger(total) || total < 0 ||
        page.total_results !== total || !Array.isArray(page.review_requests)) {
      throw new ReviewBoardError("Invalid Review Board page");
    }
    for (const review of page.review_requests) {
      const { id, issue_open_count: issues, ship_it_count: approvals } = review;
      if (!Number.isSafeInteger(id) || id <= 0 || reviews.has(id) || review.status !== "pending") {
        throw new ReviewBoardError("Invalid or duplicate pending request");
      }

      // Signed-in authors also see unpublished requests. Their summary can
      // still be on the draft resource. Missing display data must not hide
      // the other requests in the queue.
      const draft = review.public === false;
      const title = draft ? "Draft review #" + id :
        review.summary?.trim() || "Review #" + id;
      const author = review.links?.submitter?.title?.trim() ||
        (queue === "outgoing" ? username : "Unknown submitter");
      const counts = [];
      if (Number.isSafeInteger(approvals) && approvals >= 0) {
        counts.push(approvals + " Ship It" + (approvals === 1 ? "" : "s"));
      }
      if (Number.isSafeInteger(issues) && issues >= 0) {
        counts.push(issues + " open issue" + (issues === 1 ? "" : "s"));
      }
      const url = reviewBoardOrigin + "/r/" + id + "/";
      const updated = Date.parse(review.last_updated);
      reviews.set(id, {
        id: String(id), title, subtitle: "#" + id + " · " + author, url,
        lastUpdated: review.last_updated,
        version: Number.isFinite(updated) ? updated : null,
        caughtUp: queue === "outgoing" && review.public === true &&
          Number.isSafeInteger(approvals) && approvals > 0 && issues === 0,
        // Counts belong on the wrapping title line. Zen keeps the author on one line.
        // Selecting the existing tab preserves a diff or comment in progress.
        details: { number: id, title: counts.length ? title + " — " + counts.join(" · ") : title, author, state: "OPEN" },
      });
    }
    if (reviews.size > total || Boolean(page.links?.next) !== (reviews.size < total) ||
        (reviews.size < total && !page.review_requests.length)) {
      throw new ReviewBoardError("Incomplete Review Board queue");
    }
  } while (reviews.size < total);
  return Array.from(reviews.values());
}

// A review can still be the latest *review* after a newer diff or reply.
// Match the last public activity to the version in the queue before hiding it.
async function checkAssignments(items, username, request, cache) {
  const next = new Map();
  const pending = items.values();
  async function worker() {
    for (const item of pending) {
      const { id, lastUpdated } = item;
      if (typeof lastUpdated !== "string" || !lastUpdated) continue;
      let update = cache?.get(id);
      if (update?.timestamp !== lastUpdated) {
        const url = reviewBoardOrigin + "/api/review-requests/" + id +
          "/last-update/?only-fields=type,timestamp,user,username&only-links=";
        try {
          const { last_update } = await reviewBoardPage(url, request);
          if (last_update?.timestamp !== lastUpdated || !last_update.user?.username) continue;
          update = { timestamp: lastUpdated, type: last_update.type, username: last_update.user.username };
        } catch {
          // Missing activity must never close a tab. Retry on the next refresh.
          continue;
        }
      }
      next.set(id, update);
      item.caughtUp = update.username === username && ["review", "reply"].includes(update.type);
    }
  }
  await Promise.all(Array.from({ length: Math.min(4, items.length) }, worker));
  return next;
}

const reviewBoard = {
  type: "reviewboard",
  Error: ReviewBoardError,
  queues: reviewQueues,
  async username() {
    const name = Services.prefs.getStringPref("zen.reviewboard.username", "toma").trim();
    if (!name) throw new ReviewBoardError("Missing username");
    return name;
  },
  getItems: getReviews,
  checkActivity: checkAssignments,
  // Folders from before per-request versions compare against their last
  // successful fetch time, so only a strictly later timestamp is new.
  newer: (version, seen) => version > seen,
  matches: uri => uri.host === reviewBoardHost && /^\/r\/\d+\//.test(uri.filePath),
  scope: uri => uri.filePath.split("/")[2],
};
