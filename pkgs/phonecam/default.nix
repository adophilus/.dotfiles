# phonecam — use the Android phone's rear camera as a webcam source.
# Mirrors the camera into a borderless window named "phonecam"; OBS Window
# Capture follows it by title and OBS Virtual Camera exposes it to call apps.
# Handy inside tmux: tmux new-window -n phonecam phonecam
{
  lib,
  writeShellScriptBin,
  scrcpy,
  android-tools,
  gawk,
}:
writeShellScriptBin "phonecam" ''
  SERIAL=45a57ac5 # ponytail: hardcoded USB serial (Redmi 25053RT47C); update when the phone changes
  DEV=$(adb devices | awk -v s="$SERIAL" '$1==s && $2=="device" {print $1}')
  # no USB cable attached — fall back to an established wireless-debugging link
  if [ -z "$DEV" ]; then
    DEV=$(adb devices | awk '$1 ~ /:5555$/ && $2=="device" {print $1; exit}')
  fi
  if [ -z "$DEV" ]; then
    echo "phonecam: no phone attached — plug the USB cable (serial $SERIAL)" \
      "or connect wireless debugging first (adb connect <phone-ip>:5555)" >&2
    exit 1
  fi
  exec scrcpy -s "$DEV" --video-source=camera --no-audio --camera-facing=back \
    --max-size=1280 --max-fps=30 --window-borderless --window-title=phonecam
''
