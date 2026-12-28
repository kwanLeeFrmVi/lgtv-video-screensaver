/*
 * Video screen saver. Mounted over com.webos.app.screensaver by
 * photo-screensaver.sh, so it runs as the platform's own screen saver and any
 * key dismisses it, as with LG's.
 *
 * Videos come from usb0..usb3, links the script points at a folder on each USB
 * drive, shuffled together. With none on USB, the ones built in (photos/ beside
 * this folder) play instead. One Video element at a time: most TV chips have a
 * single hardware H.264 decoder, so no crossfade between clips.
 */
import QtQuick 2.4
import QtMultimedia 5.11
import Qt.labs.folderlistmodel 2.1
import Eos.Window 0.1
import Eos.Items 0.1

WebOSWindow {
    id: win

    // The compositor's layout size; Screen can report smaller on some sets.
    width: 1920
    height: 1080

    windowType: "_WEBOS_WINDOW_TYPE_SCREENSAVER"
    appId: "com.webos.app.screensaver"
    title: "Screen Saver"
    visible: true
    color: "black"

    readonly property string appDir: "file:///usr/palm/applications/com.webos.app.screensaver"

    // Screensaver audio off by default; flip to false to hear the clips.
    property bool muteAudio: true
    property string fillMode: "crop" // "crop" (fill, may cut edges) or "fit" (letterbox, no crop)

    property var playlist: []
    property int currentIndex: -1
    property int failures: 0

    function shuffle(list) {
        for (var i = list.length - 1; i > 0; i--) {
            var j = Math.floor(Math.random() * (i + 1));
            var t = list[i]; list[i] = list[j]; list[j] = t;
        }
        return list;
    }

    // Names unticked in the app's video list.
    function excluded() {
        try {
            var x = new XMLHttpRequest();
            x.open("GET", appDir + "/excluded.json", false);
            x.send();
            return JSON.parse(x.responseText);
        } catch (e) {
            return [];
        }
    }

    function videosIn(models, skip) {
        var list = [];
        for (var m = 0; m < models.length; m++) {
            for (var i = 0; i < models[m].count; i++) {
                var name = models[m].get(i, "fileName");
                // macOS leaves "._name.mp4" metadata files on USB drives.
                if (name.indexOf("._") === 0 || skip.indexOf(name) >= 0) continue;
                list.push(models[m].get(i, "fileURL"));
            }
        }
        return list;
    }

    // Rebuilt whenever a folder's contents change, such as a USB drive coming
    // in. Videos on USB replace the built-in ones; those are only the fallback.
    function collect() {
        var list = videosIn([usb0, usb1, usb2, usb3], excluded());
        if (list.length === 0) list = videosIn([embedded], []);
        playlist = shuffle(list);
        currentIndex = -1;
        if (playlist.length > 0) advance();
    }

    function advance() {
        if (playlist.length === 0) return;
        switcher.stop();
        swap.stop();
        // Before the index moves, or the old player would start loading the next clip.
        stage.active = false;
        currentIndex++;
        if (currentIndex >= playlist.length) {
            var last = playlist[playlist.length - 1];
            playlist = shuffle(playlist);
            if (playlist.length > 1 && playlist[0] === last) playlist.push(playlist.shift());
            currentIndex = 0;
        }
        starter.restart();
    }

    // The end of a clip, or a bad one, is reported several times: only the first counts.
    function moveOn(failed) {
        if (switcher.running || swap.running || starter.running) return;
        if (failed) failures++;
        switcher.restart();
    }

    Timer {
        id: switcher
        interval: win.failures < win.playlist.length ? 50 : 10000
        onTriggered: {
            cover.closed = true;
            swap.restart();
        }
    }
    Timer {
        id: swap
        interval: 500
        onTriggered: win.advance()
    }
    Timer {
        id: starter
        interval: 200
        onTriggered: stage.active = true
    }

    // A new player for every clip: a reused one can hang on its old pipeline and stay black.
    Loader {
        id: stage
        anchors.fill: parent
        active: false
        sourceComponent: clip
    }

    // Clips need an audio track, even a silent one: without it playback stalls on the first frames.
    Component {
        id: clip
        Item {
            Video {
                id: player
                property int still: 0
                property int lastPosition: -1

                width: parent.width
                // One pixel short: a full-screen video makes the TV dismiss its screen saver.
                height: parent.height - 1
                fillMode: win.fillMode === "crop" ? VideoOutput.PreserveAspectCrop : VideoOutput.PreserveAspectFit
                source: win.playlist[win.currentIndex]
                autoPlay: true
                muted: win.muteAudio

                // The TV draws video on a plane below the UI, visible only through a hole.
                PunchThrough {
                    anchors.fill: parent
                    z: -1
                    visible: player.playbackState === MediaPlayer.PlayingState
                }

                // The TV pauses at the end of a clip instead of reporting EndOfMedia.
                onPaused: win.moveOn(false)
                onPositionChanged: {
                    if (position > 1000) win.failures = 0;
                    if (position > 500 && !switcher.running && !swap.running) cover.closed = false;
                }
                onStatusChanged: if (status === MediaPlayer.InvalidMedia) win.moveOn(true)
                // Video has an error property but no error signal: "onError" fails to load.
                onErrorChanged: if (error !== MediaPlayer.NoError) win.moveOn(true)
            }
            Timer {
                interval: 200
                repeat: true
                running: true
                onTriggered: {
                    player.still = player.position === player.lastPosition ? player.still + 1 : 0;
                    player.lastPosition = player.position;
                    if (player.duration > 0 && player.position >= player.duration - 1000) win.moveOn(false);
                    else if (player.still === 50) win.moveOn(true);
                }
            }
        }
    }

    // Shut while clips change: the hole for the video shows the Home screen until frames arrive.
    Rectangle {
        id: cover
        property bool closed: true
        anchors.fill: parent
        color: "black"
        opacity: closed ? 1 : 0
        Behavior on opacity { NumberAnimation { duration: 400 } }
    }

    // Matches the clip to the room's light; lux.py works out how dark this has to be.
    Rectangle {
        anchors.fill: parent
        color: "black"
        opacity: dimReader.level
        Behavior on opacity { NumberAnimation { duration: 4000 } }
    }
    Timer {
        id: dimReader
        property real level: 0.15
        interval: 2000
        repeat: true
        running: true
        onTriggered: {
            var x = new XMLHttpRequest();
            x.onreadystatechange = function () {
                var dim = parseFloat(x.responseText);
                if (x.readyState === XMLHttpRequest.DONE && dim >= 0 && dim < 1) dimReader.level = dim;
            };
            x.open("GET", "file:///tmp/photo-screensaver.dim");
            x.send();
        }
    }

    // Folder models fill in asynchronously and one at a time: wait for them to settle.
    Timer {
        id: settle
        interval: 1500
        onTriggered: win.collect()
    }

    FolderListModel {
        id: embedded
        folder: win.appDir + "/photos"
        nameFilters: ["*.mp4", "*.MP4", "*.mov", "*.MOV", "*.m4v", "*.M4V"]
        showDirs: false
        onCountChanged: settle.restart()
    }
    FolderListModel {
        id: usb0
        folder: win.appDir + "/usb0"
        nameFilters: ["*.mp4", "*.MP4", "*.mov", "*.MOV", "*.m4v", "*.M4V"]
        showDirs: false
        onCountChanged: settle.restart()
    }
    FolderListModel {
        id: usb1
        folder: win.appDir + "/usb1"
        nameFilters: ["*.mp4", "*.MP4", "*.mov", "*.MOV", "*.m4v", "*.M4V"]
        showDirs: false
        onCountChanged: settle.restart()
    }
    FolderListModel {
        id: usb2
        folder: win.appDir + "/usb2"
        nameFilters: ["*.mp4", "*.MP4", "*.mov", "*.MOV", "*.m4v", "*.M4V"]
        showDirs: false
        onCountChanged: settle.restart()
    }
    FolderListModel {
        id: usb3
        folder: win.appDir + "/usb3"
        nameFilters: ["*.mp4", "*.MP4", "*.mov", "*.MOV", "*.m4v", "*.M4V"]
        showDirs: false
        onCountChanged: settle.restart()
    }

    Component.onCompleted: settle.start()
}
