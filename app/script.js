// A web app cannot run commands itself: Homebrew Channel's exec service runs
// the script as root, as webosbrew/custom-screensaver does.
var SCRIPT = "/media/developer/apps/usr/palm/applications/" +
  "io.github.kwanleefrmvi.videoscreensaver/assets/photo-screensaver.sh";
var out = document.getElementById("out");
var home = document.getElementById("home");
var picker = document.getElementById("videos");
var list = document.getElementById("list");
var preview = document.getElementById("preview");
var note = document.getElementById("note");
var bridges = []; // Held here so they are not garbage-collected before the reply.

function exec(command, done) {
  if (typeof PalmServiceBridge === "undefined") {
    done({ returnValue: false, errorText: "This only works on a TV." });
    return;
  }
  var bridge = new PalmServiceBridge();
  bridges.push(bridge);
  bridge.onservicecallback = function (payload) {
    bridges.splice(bridges.indexOf(bridge), 1);
    done(JSON.parse(payload));
  };
  bridge.call("luna://org.webosbrew.hbchannel.service/exec", JSON.stringify({ command: command }));
}

var running = false;
function run(verb) {
  if (running) return;
  running = true;
  out.textContent = "Working…";
  var command = "sh " + SCRIPT + " " + verb;
  if (verb !== "status") command += " && sh " + SCRIPT + " status";
  if (verb === "install") command += " && luna-send -n 1 " +
    "luna://com.webos.service.tvpower/power/turnOnScreenSaver '{}' </dev/null >/dev/null";
  exec(command, function (res) {
    running = false;
    var text = [res.stdoutString, res.stderrString].filter(Boolean).join("\n").trim();
    if (res.returnValue === false) {
      text = "That did not work.\n" + (text || res.errorText) +
        "\n\nCheck that Homebrew Channel is installed and says Root status: ok.";
    }
    out.textContent = text;
    var auto = document.getElementById("btn-auto");
    var off = text.indexOf("auto brightness: off") >= 0;
    auto.dataset.verb = off ? "auto-on" : "auto-off";
    auto.querySelector("span").textContent = "Auto brightness: " + (off ? "Off" : "On");
  });
}

// The video picker. Unticked names are stored, so new videos start ticked.
var videos = [];
var excluded = [];
var saving = false, changed = false, timer;

function row(text, onPick, onFocus) {
  var button = document.createElement("button");
  button.textContent = text;
  button.addEventListener("click", onPick);
  button.addEventListener("focus", onFocus || function () {});
  button.addEventListener("mouseover", function () { button.focus(); });
  list.appendChild(button);
  return button;
}

function ticked(video) { return excluded.indexOf(video.name) < 0; }

function summary() {
  var n = videos.filter(ticked).length;
  note.textContent = n
    ? n + " of " + videos.length + " will play. OK ticks or unticks, Back returns."
    : "Nothing ticked: the built-in clip plays instead.";
}

function save() {
  if (saving) { changed = true; return; }
  saving = true;
  var data = btoa(unescape(encodeURIComponent(JSON.stringify(excluded))));
  exec("sh " + SCRIPT + " select " + data, function (res) {
    saving = false;
    if (res.returnValue === false) note.textContent = "Could not save: " + res.errorText;
    else if (changed) { changed = false; save(); }
  });
}

function setTicked(video, on) {
  excluded = excluded.filter(function (name) { return name !== video.name; });
  if (!on) excluded.push(video.name);
  video.button.textContent = (on ? "☑  " : "☐  ") + video.name;
}

function show(video) {
  clearTimeout(timer);
  // Waits out fast scrolling: the TV has one video decoder.
  timer = setTimeout(function () {
    preview.src = "file://" + video.path.split("/").map(encodeURIComponent).join("/");
  }, 300);
}

function openPicker() {
  home.hidden = true;
  picker.hidden = false;
  list.textContent = "";
  note.textContent = "Looking for videos…";
  exec("sh " + SCRIPT + " videos", function (res) {
    if (picker.hidden) return;
    if (res.returnValue === false) { note.textContent = "That did not work. " + res.errorText; return; }
    var found = JSON.parse(res.stdoutString);
    videos = found.videos;
    excluded = found.excluded;
    list.textContent = "";
    if (!videos.length) {
      note.textContent = "No videos found in a Screensaver folder on a USB drive. Press Back.";
      return;
    }
    row("Select all", function () {
      videos.forEach(function (v) { setTicked(v, true); });
      summary();
      save();
    });
    videos.forEach(function (video) {
      video.button = row("", function () {
        setTicked(video, !ticked(video));
        summary();
        save();
      }, function () { show(video); });
      setTicked(video, ticked(video));
    });
    summary();
    list.querySelectorAll("button")[1].focus();
  });
}

function closePicker() {
  clearTimeout(timer);
  preview.removeAttribute("src");
  preview.load();
  picker.hidden = true;
  home.hidden = false;
  document.getElementById("btn-videos").focus();
}

[].forEach.call(document.querySelectorAll("#actions button"), function (button) {
  button.addEventListener("click", function () {
    if (button.id === "btn-videos") openPicker();
    else run(button.dataset.verb);
  });
  button.addEventListener("mouseover", function () { button.focus(); });
});

document.addEventListener("keydown", function (e) {
  if (e.keyCode === 461) { // Back
    if (picker.hidden) window.close();
    else closePicker();
    return;
  }
  var step = e.keyCode === 40 ? 1 : e.keyCode === 38 ? -1 : 0;
  if (!step) return;
  e.preventDefault();
  var buttons = [].slice.call(document.querySelectorAll(picker.hidden ? "#actions button" : "#list button"));
  var next = buttons[buttons.indexOf(document.activeElement) + step] || (document.activeElement.tagName === "BUTTON" ? null : buttons[0]);
  if (next) { next.focus(); next.scrollIntoView({ block: "nearest" }); }
});

document.querySelector("#actions button").focus();
run("status");
