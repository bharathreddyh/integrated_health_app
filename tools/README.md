# Model upload tool

Re-upload altered 3D models to the exact Firebase Storage paths the app reads,
keeping each file's existing download token so the app's URLs don't break.

## Why your last re-upload didn't show up
- The app reads bucket **`integrated-health-app-285e9.firebasestorage.app`**.
  The Firebase Admin SDK default is usually `<project>.appspot.com` — a different
  bucket the app never reads. Always set the bucket explicitly (this script does).
- A normal re-upload also mints a **new download token**, which breaks the app's
  saved `...?alt=media&token=...` URL. This script re-applies the existing token.

## Use
```bash
pip install firebase-admin
# dry run first — shows exactly what would change, uploads nothing:
python tools/upload_models.py --key serviceAccountKey.json --dir /path/to/your/models --dry-run
# then for real:
python tools/upload_models.py --key serviceAccountKey.json --dir /path/to/your/models
# or just a few files:
python tools/upload_models.py --key serviceAccountKey.json --dir ./models --only breech.glb cephalic.glb
```

Files are matched by name against `model_manifest.json` (filename → storage path →
token). Files on disk whose names aren't in the manifest are listed and skipped,
so you can't upload to a wrong path by accident.

## After uploading
Devices cache each model after the first download and don't re-check the server.
To see the new version on a device, use the in-app **re-download** button (the
circular arrow) on that model, or clear the app's data.

`model_manifest.json` is generated from the app's own URLs; regenerate it if those
URLs ever change.
