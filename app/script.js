// A web app cannot run commands itself: Homebrew Channel's exec service runs
// the script as root, as webosbrew/custom-screensaver does.
var SCRIPT = "/media/developer/apps/usr/palm/applications/" +
  "io.github.kwanleefrmvi.videoscreensaver/assets/photo-screensaver.sh";
var out = document.getElementById("out");
var buttons = [].slice.call(document.querySelectorAll("button"));
var bridge = null; // Held here so it is not garbage-collected before the reply.

function run(verb) {
  if (bridge) return;
  if (typeof PalmServiceBridge === "undefined") {
    out.textContent = "This only works on a TV.";
    return;
  }
  out.textContent = "Working…";
  bridge = new PalmServiceBridge();
  bridge.onservicecallback = function (payload) {
    bridge = null;
    var res = JSON.parse(payload);
    var text = [res.stdoutString, res.stderrString].filter(Boolean).join("\n").trim();
    if (res.returnValue === false) {
      text = "That did not work.\n" + (text || res.errorText) +
        "\n\nCheck that Homebrew Channel is installed and says Root status: ok.";
    }
    out.textContent = text;
  };
  var command = "sh " + SCRIPT + " " + verb;
  if (verb !== "status") command += " && sh " + SCRIPT + " status";
  bridge.call("luna://org.webosbrew.hbchannel.service/exec", JSON.stringify({ command: command }));
}

buttons.forEach(function (button) {
  button.addEventListener("click", function () { run(button.dataset.verb); });
  button.addEventListener("mouseover", function () { button.focus(); });
});

document.addEventListener("keydown", function (e) {
  var step = e.keyCode === 40 ? 1 : e.keyCode === 38 ? -1 : 0;
  if (!step) return;
  e.preventDefault();
  var next = buttons[buttons.indexOf(document.activeElement) + step];
  if (next) next.focus();
});

buttons[0].focus();
run("status");
