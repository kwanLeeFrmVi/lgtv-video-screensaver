# The video picker's back end. Unticked file names are kept, not ticked ones,
# so videos added to a drive later play without having to be chosen.
#   videos.py list STAGE           videos on the USB drives, as JSON
#   videos.py save STAGE BASE64    store the unticked names (base64 of a JSON list)
import base64, json, os, sys

TYPES = (".mp4", ".mov", ".m4v")
stage = sys.argv[2]
excluded = os.path.join(stage, "excluded.json")

if sys.argv[1] == "save":
    names = json.loads(base64.b64decode(sys.argv[3]).decode("utf-8"))
    with open(excluded + ".new", "w") as f:
        json.dump(names, f)
    os.rename(excluded + ".new", excluded)
else:
    try:
        skip = json.load(open(excluded))
    except (IOError, ValueError):
        skip = []
    videos = []
    for i in range(4):
        folder = os.path.join(stage, "usb%d" % i)
        if os.path.isdir(folder):
            for name in sorted(os.listdir(folder)):
                if name.lower().endswith(TYPES) and not name.startswith("._"):
                    videos.append({"name": name.decode("utf-8", "replace"),
                                   "path": os.path.join(os.path.realpath(folder), name).decode("utf-8", "replace")})
    print(json.dumps({"videos": videos, "excluded": skip}))
