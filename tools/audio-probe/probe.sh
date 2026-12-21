#!/system/bin/sh
# READ-ONLY audio route probe. Changes nothing. Run: adb shell sh /data/local/tmp/probe.sh
# With root: adb shell su -c "sh /data/local/tmp/probe.sh"   (collects more)
echo "== device"; getprop ro.product.model; getprop ro.board.platform; getprop ro.build.version.release
echo "== uid"; id
echo "== alsa cards"; cat /proc/asound/cards 2>&1
echo "== alsa pcm"; cat /proc/asound/pcm 2>&1
echo "== alsa devices"; cat /proc/asound/devices 2>&1
echo "== mixer tools"; for t in tinymix tinyplay tinycap tinypcminfo amixer; do for d in /system/bin /vendor/bin /system/xbin; do [ -x $d/$t ] && echo "found $d/$t"; done; done
echo "== audio HAL libs"; ls /vendor/lib64/hw 2>/dev/null | grep -i audio
echo "== audio policy: voice/telephony routes"
for f in /vendor/etc/audio_policy_configuration.xml /vendor/etc/audio/audio_policy_configuration.xml /system/etc/audio_policy_configuration.xml; do
  [ -r $f ] && { echo "-- $f"; grep -iE "telephony|voice|incall|rx|tx|uplink|downlink" $f | head -40; }
done
echo "== mixer paths"; ls /vendor/etc/mixer_paths* /vendor/etc/audio/* 2>/dev/null | head -20
echo "== dumpsys audio (routing)"; dumpsys audio 2>/dev/null | grep -iE "mode|speakerphone|communication|voice_call|device" | head -30
echo "== media.audio_policy"; dumpsys media.audio_policy 2>/dev/null | grep -iE "telephony|voice|tx|rx|ECHO|AEC" | head -30
echo "== audio effects (AEC/NS in call path)"; ls /vendor/etc/audio_effects* 2>/dev/null; grep -iE "aec|echo|noise" /vendor/etc/audio_effects*.xml 2>/dev/null | head -10
echo "== selinux"; getenforce
echo "== done"
