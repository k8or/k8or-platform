// Polyclave look for the cluster console (Headlamp plugin, plain JavaScript, no build step).
// Uses only the plugin library the console provides as window.pluginLib.
(function () {
  "use strict";

  // Sign out through the Gateway (Phase 7.3 step 2). The console's own "Log out" only forgets the
  // console's copy of the sign-in; the Gateway still holds the session and hands it straight back,
  // so the page flickers and the person stays signed in. Every "Log out" in the console goes to
  // /logout instead, where the Gateway ends the session and lands on app.<domain>/signed-out.
  // This runs before anything else in this plugin, so it works even if the look below cannot load.
  if (!window.__pcSignOut) {
    window.__pcSignOut = true;
    var signOut = function (e) {
      if (e.type === "keydown" && e.key !== "Enter" && e.key !== " ") { return; }
      var t = e.target && e.target.closest ? e.target.closest('[role="menuitem"], li, button, a') : null;
      if (!t || !/^\s*(log\s?out|sign\s?out)\s*$/i.test(t.textContent || "")) { return; }
      if (!t.closest('[role="menu"], #primary-user-menu, #primary-menu-mobile')) { return; }
      e.preventDefault();
      e.stopPropagation();
      if (e.stopImmediatePropagation) { e.stopImmediatePropagation(); }
      window.location.assign("/logout");
    };
    document.addEventListener("click", signOut, true);
    document.addEventListener("keydown", signOut, true);
  }

  // Expired sign-in (Phase 7.3 step 3). After 30 minutes without activity, or after signing out in
  // another Polyclave app, the Gateway answers the console's background requests with "go sign in".
  // A browser does not follow that inside a background request, so the request fails and the
  // console says "Unreachable". When a request to this console fails, ask the Gateway (without
  // following redirects) whether the session has ended; if it has, reload the page once, so the
  // Gateway can send the person to sign in and back. If the session is fine, change nothing, so a
  // real outage still shows. At most one reload every 30 seconds, so this can never loop.
  if (!window.__pcSessionCheck && window.fetch) {
    window.__pcSessionCheck = true;
    var realFetch = window.fetch.bind(window);
    var checking = false;
    var sameOrigin = function (input) {
      var url = typeof input === "string" ? input : (input && input.url) || "";
      return !/^[a-z]+:/i.test(url) || url.indexOf(window.location.origin + "/") === 0;
    };
    var checkSession = function () {
      if (checking) { return; }
      checking = true;
      realFetch("/", { redirect: "manual", credentials: "same-origin", cache: "no-store" })
        .then(function (r) {
          if (r.type !== "opaqueredirect") { return; }        // still signed in: a real problem
          var last = 0;
          try { last = Number(window.sessionStorage.getItem("pcReloadAt")) || 0; } catch (e) { /* storage off */ }
          if (Date.now() - last < 30000) { return; }
          try { window.sessionStorage.setItem("pcReloadAt", String(Date.now())); } catch (e) { /* storage off */ }
          window.location.reload();
        })
        .catch(function () { /* the Gateway itself is unreachable: leave the console's message */ })
        .then(function () { checking = false; });
    };
    window.fetch = function (input) {
      var p = realFetch.apply(window, arguments);
      if (!sameOrigin(input)) { return p; }
      return p.then(function (r) {
        if (r.status === 401) { checkSession(); }
        return r;
      }, function (err) {
        checkSession();
        throw err;
      });
    };
  }

  var lib = window.pluginLib;
  if (!lib || !lib.registerAppTheme || !lib.registerAppLogo || !lib.React) { return; }
  var React = lib.React;
  // the shared theme lives at app.<domain>/theme, next to this console at kube.<domain>
  var theme = "https://" + window.location.hostname.replace(/^[^.]+\./, "app.") + "/theme";

  // Geist and Geist Mono from the shared Polyclave theme (fonts only)
  if (!document.getElementById("pc-fonts")) {
    var link = document.createElement("link");
    link.id = "pc-fonts";
    link.rel = "stylesheet";
    link.href = theme + "/fonts.css";
    document.head.appendChild(link);
  }

  lib.registerAppTheme({
    name: "Polyclave",
    base: "light",
    primary: "#1f6fdb",
    secondary: "#eef0f8",
    text: { primary: "#10131c" },
    link: { color: "#1f6fdb" },
    background: { default: "#f6f7fc", surface: "#ffffff", muted: "#eef0f8" },
    sidebar: {
      background: "#0b0e16",
      color: "#9ba3b8",
      selectedBackground: "#161b28",
      selectedColor: "#e8eaf3",
      actionBackground: "#1f6fdb"
    },
    navbar: { background: "#0b0e16", color: "#e8eaf3" },
    radius: 10,
    buttonTextTransform: "none",
    fontFamily: ["Geist", "system-ui", "-apple-system", "Segoe UI", "sans-serif"]
  }, { default: true });

  lib.registerAppLogo(function PolyclaveLogo(props) {
    var small = props && props.logoType === "small";
    return React.createElement(
      "span",
      // the name takes the color of where the logo sits (dark top bar, or the light sign-in screens)
      { style: { display: "inline-flex", alignItems: "center", gap: "10px", color: "inherit", fontWeight: 600, fontSize: "17px", letterSpacing: "-0.01em" } },
      React.createElement("img", { src: theme + "/logo.svg", alt: "", width: 26, height: 26 }),
      small ? null : "Polyclave"
    );
  });
})();
