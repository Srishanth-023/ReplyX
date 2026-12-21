# Audio route probe (read-only)

`probe.sh` changes nothing. It reports how the phone's audio stack routes call audio.

    adb push probe.sh /data/local/tmp/probe.sh
    adb shell sh /data/local/tmp/probe.sh > probe.txt              # no root
    adb shell su -c "sh /data/local/tmp/probe.sh" > probe-root.txt # more detail

## Result on Nothing CMF A142 (mt6886, Android 17), not rooted
- HAL has an in-call uplink path: mix port `incall_music_uplink`
  (`AUDIO_OUTPUT_FLAG_INCALL_MUSIC`) routes to device `Telephony Tx`.
  This is the path that can carry app audio to the caller.
- An `Echo Ref In` port exists, so speaker audio is echo-cancelled in calls.
  That explains why speaker playback is not heard by the caller.
- No `tinymix`/`tinyplay`; `/proc/asound` is root-only.
- Our recordings during calls are reported as `silenced`.

Using the uplink path needs a privileged permission (call audio interception),
which only a system app gets. Root route: a Magisk module that installs
ReplyX as a priv-app with that permission granted. Untested.
