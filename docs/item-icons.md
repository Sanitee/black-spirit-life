# Item icons

Windows builds and release packaging check item icons automatically.
Missing links, missing files and images left out of the app block the build.
Generated grades and substitutes are included.

After changing artwork, check every image with Flutter:

```sh
flutter test test/tool/item_icon_integrity_test.dart --dart-define=UPDATE_ICON_DECODE_RECEIPT=true
```

Commit the updated decode receipt with the artwork. Never edit it by hand.
The build compares the exact image bytes with this receipt.

Custom uploads and future online images are outside this bundled-data check.
The frozen storage scanner keeps its six documented non-square placeholders.
New placeholders fail the check. Normal item pictures use the shared lookup.
