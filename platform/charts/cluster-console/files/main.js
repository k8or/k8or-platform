// Polyclave look for the cluster console (Headlamp plugin, plain JavaScript, no build step).
// Uses only the plugin library the console provides as window.pluginLib.
(function () {
  "use strict";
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
