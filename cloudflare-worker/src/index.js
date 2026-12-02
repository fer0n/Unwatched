import { isDashboardAuthorized, dashboardCookieHeader } from "./dashboard/auth.js";
import { handleDashboardData, handleRecentData } from "./dashboard/data.js";
import { DASHBOARD_HTML } from "./dashboard/page.js";
import { LINKS_HOSTS, handleLink } from "./links.js";
import { handleBetaDashboard } from "./links/beta.js";
import { handleReportUpload, handleReportsDashboard, isReportsPath } from "./reports/index.js";

const MAX_EVENTS_PER_REQUEST = 25;

// Swift dictionaries encode in random key order
function sortedParamsJSON(params) {
  const isObject = params !== null && typeof params === "object" && !Array.isArray(params);
  const entries = Object.entries(isObject ? params : {}).sort(([a], [b]) => (a < b ? -1 : a > b ? 1 : 0));
  return JSON.stringify(Object.fromEntries(entries));
}

export default {
  async fetch(request, env, ctx) {
    const url = new URL(request.url);

    if (LINKS_HOSTS.has(url.hostname)) {
      return handleLink(request, url, env);
    }

    const isReports = isReportsPath(url.pathname);
    const isBeta = url.pathname === "/dashboard/beta" || url.pathname === "/dashboard/beta.csv";
    if (url.pathname === "/dashboard" || isBeta || url.pathname === "/dashboard/data" || url.pathname === "/dashboard/recent" || isReports) {
      if (!(await isDashboardAuthorized(request, env))) {
        return new Response("Unauthorized", {
          status: 401,
          headers: { "WWW-Authenticate": 'Basic realm="dashboard"' },
        });
      }
      // Refresh the long-lived login cookie on every authorized request so an
      // active user keeps a rolling 30-day window instead of being logged out.
      const setCookie = await dashboardCookieHeader(env);
      if (isBeta || isReports) {
        const res = isBeta ? await handleBetaDashboard(url, env) : await handleReportsDashboard(request, url, env);
        res.headers.append("Set-Cookie", setCookie);
        return res;
      }
      if (url.pathname === "/dashboard/data" || url.pathname === "/dashboard/recent") {
        // Build channel to report on. Unknown/missing values fall back to the default
        // inside the dashboard module, which validates against a fixed set of filters.
        const channel = url.searchParams.get("channel") ?? "";
        const res = url.pathname === "/dashboard/recent"
          ? await handleRecentData(env, channel)
          : await handleDashboardData(env, channel);
        res.headers.append("Set-Cookie", setCookie);
        return res;
      }
      return new Response(DASHBOARD_HTML, {
        headers: { "Content-Type": "text/html; charset=utf-8", "Set-Cookie": setCookie },
      });
    }

    if (request.method !== "POST") {
      return new Response("Method not allowed", { status: 405 });
    }

    // Per-IP rate limit. The ingest bearer token ships in the app and is extractable, so
    // this caps how much any single source can write regardless of the token. Checked
    // before auth so an unauthenticated flood is throttled too. Dashboard reads are handled
    // above and never reach here.
    const clientIp = request.headers.get("CF-Connecting-IP") ?? "unknown";
    const { success } = await env.INGEST_LIMITER.limit({ key: clientIp });
    if (!success) {
      return new Response("Rate limit exceeded", { status: 429 });
    }

    if (request.headers.get("Authorization") !== `Bearer ${env.API_SECRET}`) {
      return new Response("Unauthorized", { status: 401 });
    }

    if (url.pathname === "/report") {
      const { success: reportAllowed } = await env.REPORT_LIMITER.limit({ key: clientIp });
      if (!reportAllowed) {
        return new Response("Rate limit exceeded", { status: 429 });
      }
      return handleReportUpload(request, env, ctx);
    }

    let body;
    try {
      body = await request.json();
    } catch {
      return new Response("Invalid JSON", { status: 400 });
    }

    const events = body.events;
    if (!Array.isArray(events) || events.length === 0) {
      return new Response("Expected non-empty 'events' array", { status: 400 });
    }
    if (events.length > MAX_EVENTS_PER_REQUEST) {
      return new Response(`Max ${MAX_EVENTS_PER_REQUEST} events per request`, { status: 400 });
    }

    for (const event of events) {
      env.ANALYTICS.writeDataPoint({
        // blobs: string fields, up to 20. params is an arbitrary string dict,
        // stored as JSON since Signal.log() call sites pass varying keys.
        // userId is a random, non-identifying per-install id (see AnalyticsEvent.swift)
        // used to count unique/active users and dedupe per-user settings snapshots.
        // channel is the build that produced the event ("release" / "testflight" /
        // "debug"), so local testing can be filtered out of the dashboard. Every real
        // build sends it — the dataset was cut over to v3 when channels landed, so
        // there are no untagged rows. A missing one therefore means a payload that
        // didn't come from the app, and "unknown" keeps it out of the live numbers.
        blobs: [
          event.name ?? "unknown",
          sortedParamsJSON(event.params),
          event.userId ?? "unknown",
          event.channel ?? "unknown",
          event.appVersion ?? "unknown",
        ],
        // doubles: numeric fields, up to 20. clientTimestamp preserves when the
        // event actually happened, since ingestion time reflects when it was sent.
        doubles: [event.clientTimestamp ?? Date.now()],
        // indexes: used for filtering/grouping in queries, first value only
        indexes: [event.name ?? "unknown"],
      });
    }

    return new Response(null, { status: 204 });
  },
};
