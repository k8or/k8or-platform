// Polyclave sign-in theme: while the browser shows its passkey prompt, the sign-in card shows
// that it is waiting (the seven seats turning around a key) with a way back to the password.
// Keycloak's own script does the passkey work; if the prompt is cancelled or fails, Keycloak
// reloads the page with a message, which ends this state too. No data is read or sent here.
(function () {
  "use strict";
  function start(button) {
    var main = document.querySelector(".pf-v5-c-login__main");
    if (!main || document.querySelector(".pc-wait")) { return; }
    var box = document.createElement("div");
    box.className = "pc-wait";
    box.setAttribute("role", "status");
    var ring = document.createElement("div");
    ring.className = "pc-wait-ring";
    ring.setAttribute("aria-hidden", "true");
    var key = document.createElement("span");
    key.className = "pc-wait-key";
    ring.appendChild(key);
    var title = document.createElement("p");
    title.className = "pc-wait-title";
    title.textContent = button.getAttribute("data-pc-wait-title") || "Waiting for your passkey";
    var text = document.createElement("p");
    text.className = "pc-wait-text";
    text.textContent = "Follow the prompt on this device or your phone. Nothing is sent until you confirm.";
    var chip = document.createElement("p");
    chip.className = "pc-wait-chip";
    chip.textContent = "secure request open";
    var back = document.createElement("button");
    back.type = "button";
    back.className = "pc-wait-back";
    back.textContent = "Use a password instead";
    back.addEventListener("click", function () { window.location.reload(); });
    var note = document.createElement("p");
    note.className = "pc-wait-note";
    note.textContent = "Your passkey never leaves your device. If no prompt appears, check that your device has one saved for this site.";
    box.append(ring, title, text, chip, back, note);
    main.appendChild(box);
    document.body.classList.add("pc-waiting");
  }
  document.addEventListener("click", function (event) {
    var button = event.target.closest && event.target.closest("#authenticateWebAuthnButton");
    if (button) { start(button); }
  });
})();
