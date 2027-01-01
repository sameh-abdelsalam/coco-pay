#!/bin/sh
# Signs the bundle CI built (artifact coco-pay-play-bundle) for Google Play, on the owner's computer:
# the upload key never leaves it. sh sign.sh <app-release.aab> <folder of the key> <signed.aab>
set -eu
. "$2/coco-pay-upload.env"
export KEYSTORE_PASSWORD
jarsigner -keystore "$2/coco-pay-upload.jks" -storepass:env KEYSTORE_PASSWORD -sigalg SHA256withRSA -digestalg SHA-256 -signedjar "$3" "$1" "$KEY_ALIAS" >/dev/null
jarsigner -verify "$3" | grep "jar verified"
