# Matches the screen saver's brightness to the room while it runs.
# Below the user's own OLED level it writes a black-layer opacity for main.qml to
# apply; above it, it raises the OLED level. photo-screensaver.sh puts that back.
import hashlib, json, os, struct, subprocess, sys, time

BINARY = "/usr/sbin/pqcontroller"
OUT = "/tmp/photo-screensaver.dim"
SAVED = sys.argv[1]
SETTINGS = "luna://com.webos.service.settings/"
# LG has no API for the light sensor, so its value is read (never written) from
# pqcontroller's memory. Addresses of gAverageEyeQLux, gbEyeqAuto and
# gDimmingEyeQLuxIndex in this exact build.
BUILD = "c1b4f309a51fa659950d353196ba3e64"
LUX, SENSOR_ON, SAMPLES = 0xd08aa, 0x1a96e4, 0x1a96b8

# The TV's own dimming by lux, from the table in pqcontroller.
TV_DIM = [(3, .64), (12, .68), (35, .72), (43, .74), (75, .76), (100, .80), (150, 1.0)]


def tv_dim(lux):
    if lux <= TV_DIM[0][0]:
        return TV_DIM[0][1]
    for (x0, y0), (x1, y1) in zip(TV_DIM, TV_DIM[1:]):
        if lux <= x1:
            return y0 + (y1 - y0) * (lux - x0) / float(x1 - x0)
    return 1.0


def oled_nits(level):
    # SDR white with Peak Brightness off; an estimate from published LG OLED measurements.
    return 32 + 1.9 * level


def wanted_nits(lux):
    # Through the user's two choices: 5% of OLED 45 at 1 lux, 50% with the lights on (40 lux).
    return 5.9 * max(lux, 1) ** 0.624


def plan(lux, own):
    """(OLED level, black-layer opacity) for this much light."""
    need = wanted_nits(lux) / tv_dim(lux)
    level = min(100, max(own, int(round((need - 32) / 1.9))))
    signal = min(1.0, need / oled_nits(level)) ** (1 / 2.4)
    return level, round(1 - signal, 3)


def luna(method, payload):
    with open(os.devnull, "r+") as null:
        out = subprocess.Popen(["luna-send", "-n", "1", "-w", "5000", "-a", "com.webos.app.screensaver",
                                SETTINGS + method, json.dumps(payload)],
                               stdin=null, stdout=subprocess.PIPE, stderr=null).communicate()[0]
    return json.loads(out)


def check_build():
    if not os.path.exists(BINARY) or hashlib.md5(open(BINARY, "rb").read()).hexdigest() != BUILD:
        raise SystemExit("unknown pqcontroller build")


def sensor():
    check_build()
    pid = os.popen("pidof pqcontroller").read().split()[0]
    base = int([l for l in open("/proc/%s/maps" % pid) if BINARY in l][0].split("-")[0], 16)
    mem = os.open("/proc/%s/mem" % pid, os.O_RDONLY)

    def short(address):
        os.lseek(mem, base + address, 0)
        return struct.unpack("<H", os.read(mem, 2))[0]

    # Until it has samples the average is a made-up 2000, which a sunny room can also reach.
    return lambda: short(LUX) if short(SENSOR_ON) and short(SAMPLES) else None


def replace(path, text):
    with open(path + ".new", "w") as f:
        f.write(text)
        f.flush()
        os.fsync(f.fileno())
    os.rename(path + ".new", path)


def main(read):
    if os.path.exists(SAVED):
        original = json.load(open(SAVED))
    else:
        got = luna("getSystemSettings", {"category": "picture", "keys": ["backlight"]})
        original = {"category": "picture", "dimension": got["dimension"], "settings": got["settings"]}
    own = int(original["settings"]["backlight"])
    level = goal = own
    shown = None
    while True:
        lux = read()
        if lux is not None:
            want, dim = plan(lux, own)
            # A passing cloud should not rewrite the setting; going home to the user's level always may.
            if abs(want - goal) >= 6 or want == own:
                goal = want
            if level != goal:
                if not os.path.exists(SAVED):
                    replace(SAVED, json.dumps(original))
                level += max(-4, min(4, goal - level))
                luna("setSystemSettings", {"category": "picture", "dimension": original["dimension"],
                                           "settings": {"backlight": level}})
            if dim != shown:
                replace(OUT, str(dim))
                shown = dim
        time.sleep(1.5)


if __name__ == "__main__":
    if SAVED == "--check":
        check_build()
    else:
        main(sensor())
